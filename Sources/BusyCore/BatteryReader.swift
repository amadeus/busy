import Foundation
import IOKit.ps

/// Each process owns its own reader. Remember battery presence, never a level.
public final class BatteryReader {
    private var hasObservedBattery = false
    private let sample: () -> BatteryState?
    private let clock: () -> Double

    public convenience init() {
        self.init(sample: Self.snapshot, clock: { BusyTime.now })
    }

    init(sample: @escaping () -> BatteryState?, clock: @escaping () -> Double) {
        self.sample = sample
        self.clock = clock
    }

    private func readOnce() -> BatteryState {
        guard let state = sample() else { return BatteryState(percent: nil, onBattery: true) }
        if state.hasBattery { hasObservedBattery = true }
        if !state.hasBattery && hasObservedBattery {
            return BatteryState(percent: nil, onBattery: true)
        }
        return state
    }

    public func read() -> BatteryState {
        // Take one fresh IOKit snapshot without sleeping on the main or watchdog queue.
        let deadline = clock() + 0.1
        var first = readOnce()
        guard first.hasBattery, first.percent == nil, clock() < deadline else { return first }
        var second = readOnce()
        second.retries = 1
        if clock() < deadline { return second }
        // Never accept a late high reading or ignore a possible on-battery cutoff.
        first.onBattery = first.onBattery || second.onBattery
        first.retries = 1
        return first
    }

    private static func snapshot() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        var incomplete = false
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                incomplete = true
                continue
            }
            guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            guard let state = description[kIOPSPowerSourceStateKey] as? String,
                  state == kIOPSACPowerValue || state == kIOPSBatteryPowerValue else {
                return BatteryState(percent: nil, onBattery: true)
            }
            let onBattery = state == kIOPSBatteryPowerValue
            guard let current = (description[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue,
                  let maximum = (description[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue,
                  current.isFinite, maximum.isFinite, maximum > 0, current >= 0, current <= maximum else {
                return BatteryState(percent: nil, onBattery: onBattery)
            }
            return BatteryState(percent: Int(floor(current / maximum * 100)), onBattery: onBattery)
        }
        if incomplete { return nil }
        return BatteryState(percent: nil, onBattery: false, hasBattery: false)
    }
}
