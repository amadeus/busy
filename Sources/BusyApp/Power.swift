import Foundation
import IOKit.pwr_mgt
import IOKit.ps
import BusyCore

final class SleepPrevention {
    private var assertion: IOPMAssertionID = 0
    func start() throws {
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Busy is keeping this Mac awake" as CFString,
            &assertion
        )
        guard result == kIOReturnSuccess else {
            throw BusyError.message("macOS could not prevent idle sleep (\(result)).")
        }
    }
    func stop() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }
    deinit { stop() }
}

final class BatteryMonitor {
    private var source: CFRunLoopSource?
    private let reader = BatteryReader()
    var onChange: (() -> Void)?

    init() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue().onChange?()
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    func read() -> BatteryState { reader.read() }

    deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    }
}
