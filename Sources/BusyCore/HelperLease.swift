import Foundation

public protocol HelperPowerControl: AnyObject {
    func sleepDisabled(until deadline: Double?) throws -> Bool
    func setSleepDisabled(_ disabled: Bool) throws
}

public protocol HelperRecoveryJournal: AnyObject {
    func isPending() throws -> Bool
    func prepare() throws
    func clear() throws
}

/// Owns only a transition from enabled sleep to disabled sleep. An existing
/// disabled setting belongs to someone else and cannot safely be borrowed.
public final class HelperLease {
    private let power: HelperPowerControl
    private let journal: HelperRecoveryJournal
    private let clock: (() -> Double)?
    private var log = SessionLog(component: "helper")
    private var lastObservation = BusyTime.now
    private var currentTime: Double { clock?() ?? lastObservation }
    private var token: String?
    private var deadline: Double = 0
    private var cutoff: Int = 20
    public static let lifetime: Double = 12

    public init(power: HelperPowerControl, journal: HelperRecoveryJournal, clock: (() -> Double)? = nil) {
        self.power = power
        self.journal = journal
        self.clock = clock
    }

    public func recover() throws {
        if token != nil {
            log.record("helperShutdown", operation: "recover", cutoff: cutoff, lastRenewal: deadline - Self.lifetime, now: currentTime)
        }
        token = nil
        try restore()
    }

    private func restore() throws {
        do {
            guard try journal.isPending() else { return }
            if try power.sleepDisabled(until: nil) { try power.setSleepDisabled(false) }
            guard try !power.sleepDisabled(until: nil) else { throw BusyError.message("Could not restore normal sleep.") }
            try journal.clear()
            log.record("restored", operation: "restore", now: currentTime)
        } catch {
            log.record("restoreFailed", operation: "restore", now: currentTime, error: error)
            throw error
        }
    }

    public func acquire(token newToken: String, cutoff: Int, battery: BatteryState, now: Double, sessionID: UUID? = nil) throws {
        try validate(token: newToken, cutoff: cutoff)
        guard token == nil else { throw BusyError.message("Closed-lid protection already has an active session.") }
        try restore()
        lastObservation = now
        let publicID = sessionID == UUID(uuidString: newToken) ? nil : sessionID
        log = SessionLog(component: "helper", id: publicID ?? UUID(), started: now)
        if let error = batteryError(battery, cutoff: cutoff) { throw error }
        guard try !power.sleepDisabled(until: nil) else {
            throw BusyError.message("System sleep is already disabled outside Busy. Restore normal sleep before starting closed-lid protection.")
        }
        try journal.prepare()
        do {
            try power.setSleepDisabled(true)
            guard try power.sleepDisabled(until: nil) else { throw BusyError.message("macOS did not enable closed-lid protection.") }
        } catch {
            log.record("acquireFailed", operation: "acquire", battery: battery, cutoff: cutoff, now: currentTime, error: error)
            try? restore()
            throw error
        }
        token = newToken
        self.cutoff = cutoff
        deadline = currentTime + Self.lifetime
    }

    public func renew(token requestToken: String, cutoff: Int, battery: BatteryState, now: Double) throws {
        try validate(token: requestToken, cutoff: cutoff)
        guard token == requestToken else { throw BusyError.message("Closed-lid protection ended. Start a new Busy session.") }
        try check(battery: battery, now: now, renewalCutoff: cutoff)
        guard token != nil else { throw BusyError.message("Closed-lid protection ended. Start a new Busy session.") }
    }

    public func release(token requestToken: String) throws {
        guard token == requestToken else {
            if token == nil { try restore(); return }
            throw BusyError.message("The closed-lid session does not match.")
        }
        log.record("released", operation: "release", cutoff: cutoff, lastRenewal: deadline - Self.lifetime, now: currentTime)
        token = nil
        try restore()
    }

    public func tick(battery: BatteryState, now: Double) throws {
        guard token != nil else { try restore(); return }
        try check(battery: battery, now: now, renewalCutoff: nil)
    }

    private func check(battery: BatteryState, now: Double, renewalCutoff: Int?) throws {
        let operation = renewalCutoff == nil ? "tick" : "renew"
        let effectiveCutoff = max(cutoff, renewalCutoff ?? cutoff)
        var firstFailure: Error?
        lastObservation = now
        func end(_ reason: String, error: Error? = nil) throws {
            log.record(reason, operation: operation, battery: battery, cutoff: effectiveCutoff,
                       lastRenewal: deadline - Self.lifetime, now: currentTime,
                       retries: firstFailure == nil ? 0 : 1, error: error ?? firstFailure)
            token = nil
            if let error {
                try? restore() // Restoration logs its own failure. Preserve the original cause.
                throw error
            }
            try restore()
        }

        if let error = batteryError(battery, cutoff: effectiveCutoff) {
            let valid = battery.percent.map { (0...100).contains($0) } ?? false
            return try end(valid ? "batteryCutoff" : "batteryUnavailable", error: error)
        }
        guard currentTime < deadline else { return try end("heartbeatExpired") }

        // Share a four-second budget across both attempts, including the initial
        // three-second pmset timeout. Never retry writes or extend the lease to retry.
        let limit = min(deadline, now + 4)
        let disabled: Bool
        do {
            disabled = try power.sleepDisabled(until: limit)
        } catch let first {
            guard currentTime < limit else { return try end("readFailed", error: first) }
            firstFailure = first
            do { disabled = try power.sleepDisabled(until: limit) }
            catch { return try end("readFailed", error: first) }
        }
        let finished = currentTime
        guard disabled else { return try end("sleepEnabledExternally") }
        guard finished < deadline else { return try end("heartbeatExpired") }
        guard finished < limit else {
            return try end("readFailed", error: firstFailure ?? BusyError.message("System power query exceeded its deadline."))
        }
        if let renewalCutoff {
            cutoff = renewalCutoff
            deadline = finished + Self.lifetime
        }
    }

    private func validate(token: String, cutoff: Int) throws {
        guard UUID(uuidString: token) != nil, (1...100).contains(cutoff) else {
            throw BusyError.message("Invalid closed-lid session request.")
        }
    }

    private func batteryError(_ battery: BatteryState, cutoff: Int) -> BusyError? {
        if battery.hasBattery {
            guard let percent = battery.percent, (0...100).contains(percent) else {
                return BusyError.message("Battery level is unavailable; closed-lid protection stopped.")
            }
            if battery.onBattery && percent <= cutoff {
                return BusyError.message("Battery cutoff reached; closed-lid protection stopped.")
            }
        }
        return nil
    }
}
