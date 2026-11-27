//
//  BootLogger.swift
//  BreakDumper
//
//  Crash forensics that survives a jetsam kill or a hard signal.
//
//  Two sinks:
//   - a plain text file in Documents/boot.log, flushed on every stage
//   - stderr, for Console.app when the device is attached
//
//  Signal handlers use only async-signal-safe calls (write(2)).
//  The uncaught-exception handler is a top-level C function so it can be
//  installed as a function pointer (closures with context are not allowed).
//

import Foundation
import Darwin

// MARK: - Global state (no captures allowed in C function pointers)

private var gLogFD: Int32 = -1
private var gLogPath = [CChar](repeating: 0, count: 1024)
private let gLineLock = NSLock()

// MARK: - Core writer (callable from C-function-pointer handlers)

private func bdWriteLine(_ message: String) {
    let stamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(stamp)] \(message)\n"

    gLineLock.lock()
    defer { gLineLock.unlock() }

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

// MARK: - Async-signal-safe writer

private func bdSignalWrite(_ text: StaticString) {
    let fd = gLogFD
    guard fd >= 0 else { return }
    text.withUTF8Buffer { buf in
        _ = buf.baseAddress.map { write(fd, $0, buf.count) }
    }
}

private func bd_signal_segv(_: Int32) { bdSignalWrite("SIGNAL SIGSEGV\n") }
private func bd_signal_bus(_: Int32)  { bdSignalWrite("SIGNAL SIGBUS\n") }
private func bd_signal_abrt(_: Int32) { bdSignalWrite("SIGNAL SIGABRT\n") }
private func bd_signal_ill(_: Int32)  { bdSignalWrite("SIGNAL SIGILL\n") }
private func bd_signal_fpe(_: Int32)  { bdSignalWrite("SIGNAL SIGFPE\n") }
private func bd_signal_pipe(_: Int32) { bdSignalWrite("SIGNAL SIGPIPE\n") }

// MARK: - Uncaught exception handler (top-level, no context)

private func bdExceptionHandler(_ ex: NSException) {
    let reason = ex.reason ?? "(no reason)"
    let symbols = ex.callStackSymbols.prefix(12).joined(separator: "\n  ")
    bdWriteLine("EXCEPTION \(ex.name) | \(reason)\n  \(symbols)")
    bdSignalWrite("UNCAUGHT EXCEPTION\n")
}

// MARK: - Logger

enum BootLogger {

    private static let installedLock = NSLock()
    private static var installed = false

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

        NSSetUncaughtExceptionHandler(bdExceptionHandler)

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
        bdWriteLine(message)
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
