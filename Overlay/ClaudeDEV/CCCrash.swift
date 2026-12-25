import Foundation

/// Why the last launch ended, read from its log. Foundation only: unit tested without UIKit.
struct CCCrash: Equatable {
    enum Kind: Equatable { case memory, program, app, unknown }
    let kind: Kind
    let text: String

    /// `foreground`: the app was on screen when its last sign of life was written. In the background iOS closes apps as a
    /// matter of course, so that alone is not a crash. nil: nothing to report.
    static func find(log: String, foreground: Bool) -> CCCrash? {
        let lines = log.split(separator: "\n").suffix(400)
        if let l = lines.last(where: { $0.contains("uncaught exception:") }) {
            return CCCrash(kind: .app, text: "Fehler in der App: " + l.components(separatedBy: "uncaught exception:").last!.trimmingCharacters(in: .whitespaces).prefix(140))
        }
        if let l = lines.last(where: { $0.contains("*** FATAL SIGNAL") }) {
            let number = l.split(separator: " ").first { Int($0) != nil } ?? "?"
            return CCCrash(kind: .program, text: "Ein Programm ist abgestürzt (Signal \(number)) und hat die App mitgerissen.")
        }
        // A program that hit a trap is ended alone; when the app went right after it, it took the app with it.
        if foreground, let l = lines.suffix(12).last(where: { $0.contains(": terminated: the tool ") }) {
            let name = l.components(separatedBy: ": terminated: the tool ")[0].split(separator: "/").last.map(String.init) ?? "Ein Programm"
            return CCCrash(kind: .program, text: "„\(name.prefix(60))“ ist abgestürzt und hat die App mitgerissen.")
        }
        guard foreground, !lines.contains(where: { $0.contains("(willTerminate)") }) else { return nil }
        let free = lines.reversed().lazy.compactMap { l -> Double? in
            guard let r = l.range(of: "available-before-jetsam=") else { return nil }
            return Double(l[r.upperBound...].prefix { $0.isNumber || $0 == "." })
        }.first
        let warned = lines.suffix(80).contains { $0.contains("iOS sent a memory warning") || $0.contains("memory pressure: critical") }
        if warned || free.map({ $0 < 400 }) == true {
            return CCCrash(kind: .memory, text: "Der Arbeitsspeicher war voll, deshalb hat iOS die App geschlossen.")
        }
        return CCCrash(kind: .unknown, text: "ClaudeDEV wurde unerwartet beendet.")
    }

    /// The end of the log without anything that opens an account, and without the commands themselves.
    static func excerpt(_ log: String, lines: Int = 400) -> String {
        var out = log.split(separator: "\n", omittingEmptySubsequences: false).suffix(lines).joined(separator: "\n")
        for secret in [#"sk-ant-[A-Za-z0-9_\-]+"#, #"gh[pousr]_[A-Za-z0-9]+"#, #"github_pat_[A-Za-z0-9_]+"#, #"(?i)bearer\s+\S+"#, #"\b(0x)?[0-9a-fA-F]{64}\b"#, #"(?<=terminal: run: )[^\n]+"#] {
            out = out.replacingOccurrences(of: secret, with: "[entfernt]", options: .regularExpression)
        }
        return out
    }
}
