import SwiftUI
import PhotosUI

// Stand-ins for the parts of Foundry the overlay uses, just enough to compile and show the UI in the simulator.
// `TerminalSession` plays a script (Script.swift) in place of Claude Code.

struct RootView { enum Tab: Hashable { case macs, claude, chat, dev, install, settings } }

struct MacApp: Identifiable, Hashable {
    let name = "Claude Code", executable = "/x/claude", canRun = true
    var id: String { executable }
}
@MainActor final class MacAppsStore: ObservableObject {
    static let shared = MacAppsStore()
    @Published var apps: [MacApp] = CommandLine.arguments.contains("setup") ? [] : [MacApp()]
    func reload() {}
}
enum JITBootstrap { static let ready = true }
@MainActor final class JITCoordinator: ObservableObject { static let shared = JITCoordinator(); func enable() {} }
func henge_tl_ran_program() -> Int32 { 0 }
enum Entitlements { static let increasedMemory = false; static let memoryLimitAtLaunch = 3_000_000_000 }
enum HengeLog {
    static let logFileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("henge.log")
    static func logFootprint(_ tag: String) {}
    static func log(_ area: String, _ text: String) { print("[\(area)] \(text)") }
}

final class TerminalSession: ObservableObject {
    static let shared = TerminalSession()
    private(set) var started = false
    var rawSink: ((Data) -> Void)?
    /// What the chat was started with and what it wrote, for the self test.
    private(set) var argv: [String] = []
    private(set) var cwd: String?
    private(set) var written: [String] = []
    static let projects = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Projects", isDirectory: true)
    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Terminal Home", isDirectory: true)
    func start(_ app: MacApp, arguments: String, argv: [String]? = nil, pipe: Bool = false, extraEnv: [String] = [], cwd: String? = nil) {
        started = true
        self.argv = argv ?? []
        self.cwd = cwd
    }
    func send(_ s: String) { written.append(s); Script.answer(s) }
    func emit(_ json: String) { rawSink?(Data((json + "\n").utf8)) }
}

enum DevTools { static func call(_ name: String, _ args: [String: Any], done: @escaping (Bool, String) -> Void) { done(true, "OK") } }
enum ProjectTools {
    static func projects(in folder: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path } }
}
enum Attachments {
    static var folder: URL { TerminalSession.projects.appendingPathComponent("Attachments", isDirectory: true) }
    static func safeName(_ name: String) -> String { name }
}
enum Screenshots {
    static func jpeg(from data: Data) -> Data? { UIImage(data: data)?.jpegData(compressionQuality: 0.85) }
    static func save(_ items: [PhotosPickerItem]) async -> (paths: [String], failed: Int) { ([], items.count) }
}
enum Sharing { static var folder: URL { TerminalSession.projects.deletingLastPathComponent().appendingPathComponent("Shared") } }
struct MacAppsView: View { var body: some View { Text("Mac Apps") } }
struct SettingsView: View { var body: some View { Text("Foundry") } }
struct GitHubConnector: View { var body: some View { Text("GitHub") } }
struct MacTerminalView: View { let app: MacApp; let arguments: String; var body: some View { Text("Terminal") } }
