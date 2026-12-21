import SwiftUI

/// The CLI owns its choices. Render the live question, then forward only an explicit
/// user gesture against the same snapshot. No synthesized yes/no or stored approvals.
@MainActor
struct DEVDialog: View {
    let title: String
    let openTerminal: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session = DEVSession.shared
    @State private var displayed: DEVPrompt?
    @State private var changed = false
    @State private var actionTime = Date.distantPast
    @State private var observedChoice = false
    private let cli = TerminalSession.shared
    private func read() -> DEVPrompt { cli.read { DEVPrompt($0) } }
    private var choosing: Bool {
        guard let displayed else { return false }
        return displayed.mode == .picker || displayed.mode == .question ||
            (displayed.mode == .unknown && displayed.lines.contains { $0.contains("❯") || $0.contains("›") })
    }
    private func key(_ value: String) {
        let current = read()
        guard displayed == current, !session.processExited, Date().timeIntervalSince(actionTime) > 0.3 else {
            displayed = current
            changed = true
            return
        }
        guard value == "\u{1b}" || choosing else { return }
        actionTime = Date()
        changed = false
        if value == "A" || value == "B" {
            cli.send(cli.read { $0.appCursor } ? "\u{1b}O" + value : "\u{1b}[" + value)
        } else { cli.send(value) }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            let lines = displayed?.lines ?? []
                            ForEach(lines.indices, id: \.self) { i in
                                let line = lines[i]
                                if !line.isEmpty {
                                    let selected = line.trimmingCharacters(in: .whitespaces).hasPrefix("❯")
                                    Text(verbatim: line)
                                        .font(.system(.footnote, design: .monospaced))
                                        .foregroundStyle(selected ? DEVStyle.accent : DEVStyle.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.vertical, selected ? 6 : 0)
                                        .background(selected ? DEVStyle.bubble : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                        .textSelection(.enabled)
                                }
                            }
                            Color.clear.frame(height: 1).id("end")
                        }.padding(16)
                    }.background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                     .onChange(of: displayed == nil) { _, empty in
                         if !empty { DispatchQueue.main.async { proxy.scrollTo("end", anchor: .bottom) } }
                     }
                }
                if changed { Text("Die Anzeige hat sich geändert. Prüfe bitte die Auswahl.").font(.footnote).foregroundStyle(DEVStyle.amber) }
                if choosing {
                    HStack(spacing: 12) {
                        Button { key("A") } label: { Image(systemName: "arrow.up").frame(width: 32, height: 32) }.accessibilityLabel("Vorherige Option")
                        Button { key("B") } label: { Image(systemName: "arrow.down").frame(width: 32, height: 32) }.accessibilityLabel("Nächste Option")
                        Button("Auswahl bestätigen") { key("\r") }.buttonStyle(.borderedProminent)
                    }.buttonStyle(.bordered)
                }
                HStack {
                    if displayed?.mode != .editor && displayed?.mode != .busy {
                        Button("Zurück (Esc)") { key("\u{1b}") }
                    }
                    Spacer()
                    Button("Terminal öffnen") { openTerminal() }
                }.font(.subheadline)
            }.padding(.horizontal, 16).padding(.bottom, 12)
             .background(DEVStyle.canvas)
             .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
             .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.tint(DEVStyle.accent)
        .task {
            while !Task.isCancelled {
                let current = read()
                if current != displayed { displayed = current }
                if choosing { observedChoice = true }
                if observedChoice && (current.idle || current.mode == .busy) { dismiss(); return }
                do { try await Task.sleep(nanoseconds: 240_000_000) } catch { return }
            }
        }
    }
}
