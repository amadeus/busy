import Foundation

public enum SleepSetting {
    public static func isDisabled(in output: String) throws -> Bool {
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let header = lines.firstIndex(of: "System-wide power settings:") else {
            throw BusyError.message("Cannot read system sleep settings.")
        }
        var disabled: Bool?
        var current = false
        var hasSleepTimer = false
        for line in lines.dropFirst(header + 1) {
            if line == "Currently in use:" { current = true }
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            if fields.first == "SleepDisabled" {
                guard disabled == nil, fields.count == 2, fields[1] == "0" || fields[1] == "1" else {
                    throw BusyError.message("Unexpected system sleep setting.")
                }
                disabled = fields[1] == "1"
            }
            if current, fields.first == "sleep", fields.count >= 2, Int(fields[1]) != nil {
                hasSleepTimer = true
            }
        }
        // pmset can exit successfully with only the header. Absence means zero
        // only when we actually received the active power settings.
        if let disabled { return disabled }
        guard hasSleepTimer else { throw BusyError.message("Incomplete system sleep settings.") }
        return false
    }
}
