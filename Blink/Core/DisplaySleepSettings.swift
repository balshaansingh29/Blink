//
//  DisplaySleepSettings.swift
//  Blink
//
//  Reads the "turn display off after" time that macOS is using right now
//  (it differs between battery and power adapter). Uses `pmset -g`, which
//  reports the settings currently in effect.
//

import Foundation

enum DisplaySleepSettings {
    /// Minutes of inactivity before the display sleeps on the current power
    /// source. `0` means "never". `nil` means it couldn't be read.
    static func readMinutes() async -> Int? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runPmset())
            }
        }
    }

    private static func runPmset() -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return parseDisplaySleepMinutes(from: text)
    }

    /// Finds a line like ` displaysleep         10 (display sleep prevented by …)`.
    static func parseDisplaySleepMinutes(from text: String) -> Int? {
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2, parts[0] == "displaysleep", let minutes = Int(parts[1]) else { continue }
            return minutes
        }
        return nil
    }
}
