import Foundation
import OSLog

public struct SessionLog {
    public let id: UUID
    private let logger: Logger
    private let component: String
    private let started: Double

    public init(component: String, id: UUID = UUID(), started: Double = BusyTime.now) {
        self.component = component
        self.id = id
        self.started = started
        logger = Logger(subsystem: "com.amadeus.Busy", category: component)
    }

    public func record(_ reason: String, operation: String, battery: BatteryState? = nil,
                       cutoff: Int? = nil, lastRenewal: Double? = nil, now: Double = BusyTime.now,
                       retries: Int = 0, error: Error? = nil) {
        var message = "component=\(component) session=\(id) operation=\(operation) reason=\(reason) elapsed=\(now - started) retries=\(retries)"
        if let lastRenewal { message += " renewalAge=\(now - lastRenewal)" }
        if let battery {
            let source = battery.onBattery ? "battery" : "AC"
            let level = battery.percent.map(String.init) ?? (battery.hasBattery ? "unavailable" : "absent")
            message += " source=\(source) level=\(level) batteryRetries=\(battery.retries)"
        }
        if let cutoff { message += " cutoff=\(cutoff)" }
        if let error {
            logger.error("\(message, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
    }
}
