//
//  BootLogger.swift
//  BreakDumper
//
//  Crash forensics that survives a jetsam kill or a hard signal.
//
//  Two sinks:
//   - a plain text file in Documents/boot.log, flushed on every stage
//   - stderr / os_log, for Console.app when the device is attached
//
//  Signal handlers use only async-signal-safe calls (open/write/close).
//  No Foundation, no allocation, no locks inside a signal handler.
//

import Foundation
import Darwin

// MARK: - Async-signal-safe core

private var gLogFD: Int32 = -1
private var gLogPath = [CChar](repeating: 0, count: 1024)

/// Called from C signal handlers. write(2) is async-signal-safe; Foundation
/// and Swift string formatting are not, so the message is a StaticString.
private func bd_signal_write(_ text: StaticString) {
    let fd = gLogFD
    guard fd >= 0 else { return }
    text.withUTF8Buffer { buf in
        _ = buf.baseAddress.map { write(fd, $0, buf.count) }
    }
}

private func bd_signal_segv(_: Int32) { bd_signal_write("SIGNAL SIGSEGV\n") }
private func bd_signal_bus(_: Int32)  { bd_signal_write("SIGNAL SIGBUS\n") }
private func bd_signal_abrt(_: Int32) { bd_signal_write("SIGNAL SIGABRT\n") }
private func bd_signal_ill(_: Int32)  { bd_signal_write("SIGNAL SIGILL\n") }
private func bd_signal_fpe(_: Int32)  { bd_signal_write("SIGNAL SIGFPE\n") }
private func bd_signal_pipe(_: Int32) { bd_signal_write("SIGNAL SIGPIPE\n") }

// MARK: - Logger

enum BootLogger {

    private static let installedLock = NSLock()
    private static var installed = false
    private static let lineLock = NSLock()

    static var logURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("boot.log")
    }

    /// Install the exception handler, signal handlers and open the log file.
    /// Safe to call more than once; only the first call has an effect.
    static func install() {
        installedLock.lock()
        defer { installedLock.unlock() }
        guard !installed else { return }
        installed = true

        let url = logURL
        FileManager.default.createFile(atPath: url.path, contents: nil)
        gLogFD = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        if gLogFD >= 0 {
            url.path.withCString { src in
                for i in 0..<gLogPath.count {
                    gLogPath[i] = src[i]
                    if src[i] == 0 { break }
                }
            }
            _ = fcntl(gLogFD, F_SETFD, FD_CLOEXEC)
        }

        NSSetUncaughtExceptionHandler { ex in
            let reason = ex.reason ?? "(no reason)"
            let symbols = ex.callStackSymbols.prefix(12).joined(separator: "\n  ")
            log("EXCEPTION \(ex.name) | \(reason)\n  \(symbols)")
            bd_signal_write("UNCAUGHT EXCEPTION\n")
        }

        signal(SIGSEGV, bd_signal_segv)
        signal(SIGBUS,  bd_signal_bus)
        signal(SIGABRT, bd_signal_abrt)
        signal(SIGILL,  bd_signal_ill)
        signal(SIGFPE,  bd_signal_fpe)
        signal(SIGPIPE, bd_signal_pipe)

        log("BOOT logger installed | iOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    /// Append one line to the log and mirror it to stderr.
    static func log(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)\n"
        lineLock.lock()
        defer { lineLock.unlock() }

        if gLogFD >= 0, let data = line.data(using: .utf8) {
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var written = 0
                while written < raw.count {
                    let n = write(gLogFD, base.advanced(by: written), raw.count - written)
                    if n <= 0 { break }
                    written += n
                }
            }
        }
        fputs(line, stderr)
        fflush(stderr)
    }

    /// Current log text, for the in-app diagnostics screen.
    static func read() -> String {
        (try? String(contentsOf: logURL, encoding: .utf8)) ?? "(no log yet)"
    }

    /// Wipe the log. Called from the diagnostics screen.
    static func clear() {
        try? Data().write(to: logURL)
        log("LOG cleared")
    }
}
