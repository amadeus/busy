import Foundation
import Darwin
import BusyCore

final class SystemPower: HelperPowerControl {
    func sleepDisabled(until deadline: Double?) throws -> Bool {
        try SleepSetting.isDisabled(in: pmset(["-g"], deadline: deadline))
    }
    func setSleepDisabled(_ disabled: Bool) throws {
        _ = try pmset(["disablesleep", disabled ? "1" : "0"])
    }
    private func pmset(_ arguments: [String], deadline: Double? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        let timeout = deadline.map { min(3, max(0, $0 - BusyTime.now)) } ?? 3
        if done.wait(timeout: .now() + timeout) != .success {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            if deadline == nil { _ = done.wait(timeout: .now() + 1) }
            throw BusyError.message("System power command timed out.")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, data.count < 65_536 else {
            throw BusyError.message("System power command failed.")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
