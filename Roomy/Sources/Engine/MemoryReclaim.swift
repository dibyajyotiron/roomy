import Foundation
import Darwin

/// Shared state for releasing the macOS file cache from RAM.
enum MemoryReclaim: Equatable {
    case idle, running, demo, cancelled, failed, unmeasured
    case measured(cacheReleased: Int64, freeChange: Int64)

    /// Take both snapshots inside the fixed, authorized operation. Time at the permission
    /// prompt and the Activity screen's polling interval must not affect the measurement.
    private static let script = """
        try
            return do shell script "export LC_ALL=C
        /usr/bin/vm_stat
        /usr/sbin/purge || exit $?
        echo ROOMY_AFTER_PURGE
        /usr/bin/vm_stat || true" with prompt "Roomy wants to release cached RAM." with administrator privileges without altering line endings
        on error number -128
            return "ROOMY_CANCELLED"
        end try
        """

    static func release() async -> Self {
        let result = await Shell.run("/usr/bin/osascript", ["-e", script], timeout: 300)
        return outcome(for: result)
    }

    static func outcome(for result: Shell.Result) -> Self {
        guard result.ok else { return .failed }
        if result.output.trimmed == "ROOMY_CANCELLED" { return .cancelled }
        let readings = result.output.components(separatedBy: "ROOMY_AFTER_PURGE")
        guard readings.count == 2 else { return .failed }
        guard let before = counters(in: readings[0]), let after = counters(in: readings[1]) else { return .unmeasured }
        return .measured(cacheReleased: max(0, before.cached - after.cached), freeChange: after.free - before.free)
    }

    /// Match Activity's Cached files and Free values. vm_stat already excludes speculative pages from Pages free.
    private static func counters(in reading: String) -> (cached: Int64, free: Int64)? {
        let lines = reading.split(whereSeparator: \.isNewline)
        func pages(_ name: String) -> Int64? {
            guard let line = lines.first(where: { $0.hasPrefix(name + ":") }) else { return nil }
            let value = line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
            return UInt32(value.hasSuffix(".") ? String(value.dropLast()) : value).map(Int64.init)
        }
        guard let file = pages("File-backed pages"), let purgeable = pages("Pages purgeable"), let free = pages("Pages free") else { return nil }
        let pageSize = Int64(vm_kernel_page_size)
        return ((file + purgeable) * pageSize, free * pageSize)
    }
}
