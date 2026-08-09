import Foundation

#if canImport(Darwin)
import Darwin

enum DarwinProcessEnumerator {
    struct Record: Equatable, Sendable {
        let pid: Int32
        let ppid: Int32
        let startedAt: Date
        let executablePath: String
        let cwd: String?
    }

    static func all(maxCount: Int = 64) -> [Record] {
        let requiredCount = proc_listallpids(nil, 0)
        guard requiredCount > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(requiredCount) + 32)
        let actualCount = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard actualCount > 0 else { return [] }

        var records: [Record] = []
        records.reserveCapacity(min(maxCount, Int(actualCount)))
        for pid in pids.prefix(Int(actualCount)) where pid > 0 {
            guard let executablePath = executablePath(pid: pid),
                  Self.isAgentExecutable(executablePath),
                  let process = bsdInfo(pid: pid)
            else { continue }
            records.append(Record(
                pid: pid,
                ppid: process.ppid,
                startedAt: process.startedAt,
                executablePath: executablePath,
                cwd: currentWorkingDirectory(pid: pid)
            ))
            if records.count >= max(0, maxCount) { break }
        }
        return records
    }

    static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let byteCount = buffer.withUnsafeMutableBytes { rawBuffer in
            proc_pidpath(pid, rawBuffer.baseAddress, UInt32(rawBuffer.count))
        }
        guard byteCount > 0 else { return nil }
        return buffer.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return nil }
            let bytes = UnsafeRawBufferPointer(start: base, count: Int(byteCount)).prefix { $0 != 0 }
            return bytes.isEmpty ? nil : String(bytes: bytes, encoding: .utf8)
        }
    }

    static func bsdInfo(pid: Int32) -> (ppid: Int32, startedAt: Date)? {
        var info = proc_bsdinfo()
        let byteCount = proc_pidinfo(
            pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)
        )
        guard byteCount == MemoryLayout<proc_bsdinfo>.size else { return nil }
        let interval = TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000
        return (Int32(bitPattern: info.pbi_ppid), Date(timeIntervalSince1970: interval))
    }

    static func currentWorkingDirectory(pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let byteCount = proc_pidinfo(
            pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout<proc_vnodepathinfo>.size)
        )
        guard byteCount == MemoryLayout<proc_vnodepathinfo>.size else { return nil }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { rawBuffer in
            let bytes = rawBuffer.prefix { $0 != 0 }
            return bytes.isEmpty ? nil : String(bytes: bytes, encoding: .utf8)
        }
    }

    private static func isAgentExecutable(_ executablePath: String) -> Bool {
        let basename = URL(fileURLWithPath: executablePath).lastPathComponent
        guard basename == "claude" || basename == "codex" else { return false }
        let lowercased = executablePath.lowercased()
        // The desktop Codex app owns helper/app-server processes; this slice is intentionally the
        // process-backed CLI surface and does not inflate it with app helpers.
        return !lowercased.contains("/applications/codex.app/")
            && !lowercased.contains("/application support/claude/")
    }
}
#endif
