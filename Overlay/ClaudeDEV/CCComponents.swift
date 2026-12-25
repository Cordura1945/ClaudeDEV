import SwiftUI
import UIKit

// MARK: - The mark: the C of the app icon around a code bracket. It moves instead of a spinner.

struct CCMark: View {
    var size: CGFloat = 26
    var animating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(size: CGFloat = 26, animating: Bool = false) { self.size = size; self.animating = animating }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animating || reduceMotion)) { context in
            let t: CGFloat = animating && !reduceMotion ? CGFloat(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8) : 0
            Canvas { ctx, s in
                // The outline is kept in the icon's own coordinates (x 331…1052, y 274…1107).
                let k = min(s.width, s.height) / 850
                ctx.translateBy(x: s.width / 2 - 691.5 * k, y: s.height / 2 - 690.5 * k)
                ctx.scaleBy(x: k, y: k)
                let letter = Gradient(colors: [DEVStyle.markTop, DEVStyle.markBottom])
                let code = Gradient(colors: [DEVStyle.markCodeTop, DEVStyle.markCodeBottom])
                ctx.fill(Self.letter, with: .linearGradient(letter, startPoint: CGPoint(x: 690, y: 274), endPoint: CGPoint(x: 690, y: 1107)))
                // The bracket and the slash open a little and close again; the dot taps along below.
                let open: CGFloat = t == 0 ? 0 : (1 - cos(t * 2 * .pi)) * 16
                let hop: CGFloat = t == 0 ? 0 : abs(sin(t * 2 * .pi)) * 46
                let shade = GraphicsContext.Shading.linearGradient(code, startPoint: CGPoint(x: 760, y: 488), endPoint: CGPoint(x: 760, y: 921))
                ctx.fill(Self.bracket.offsetBy(dx: -open, dy: 0), with: shade)
                ctx.fill(Self.slash.offsetBy(dx: open * 0.5, dy: open * 0.5), with: shade)
                ctx.fill(Path(ellipseIn: CGRect(x: 690, y: 908 - hop, width: 81, height: 81)), with: shade)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static let letter: Path = {
        var p = Path()
        p.move(to: point(1011, 282))
        p.addCurve(to: point(953, 319), control1: point(999, 299), control2: point(987, 320))
        p.addCurve(to: point(747, 274), control1: point(930, 319), control2: point(859, 274))
        p.addCurve(to: point(331, 692), control1: point(497, 274), control2: point(329, 464))
        p.addCurve(to: point(751, 1107), control1: point(331, 925), control2: point(515, 1107))
        p.addCurve(to: point(963, 1062), control1: point(864, 1107), control2: point(920, 1068))
        p.addCurve(to: point(1013, 1094), control1: point(991, 1059), control2: point(1006, 1080))
        p.addLine(to: point(1027, 1094))
        p.addLine(to: point(1052, 900))
        p.addLine(to: point(1035, 900))
        p.addCurve(to: point(783, 1064), control1: point(980, 1003), control2: point(890, 1064))
        p.addCurve(to: point(481, 683), control1: point(614, 1062), control2: point(480, 903))
        p.addCurve(to: point(761, 312), control1: point(481, 468), control2: point(592, 312))
        p.addCurve(to: point(1023, 514), control1: point(883, 312), control2: point(972, 387))
        p.addLine(to: point(1039, 514))
        p.addLine(to: point(1027, 282))
        p.closeSubpath()
        return p
    }()
    private static let bracket: Path = {
        var p = Path()
        p.move(to: point(820, 488))
        p.addLine(to: point(912, 488))
        p.addLine(to: point(706, 693))
        p.addQuadCurve(to: point(706, 711), control: point(698, 702))
        p.addLine(to: point(914, 921))
        p.addLine(to: point(825, 921))
        p.addLine(to: point(628, 724))
        p.addQuadCurve(to: point(628, 680), control: point(610, 702))
        p.closeSubpath()
        return p
    }()
    private static let slash: Path = {
        var p = Path()
        p.move(to: point(903, 615))
        p.addLine(to: point(1040, 750))
        p.addQuadCurve(to: point(1048, 768), control: point(1048, 757))
        p.addLine(to: point(1048, 851))
        p.addLine(to: point(858, 660))
        p.closeSubpath()
        return p
    }()
}

// MARK: - Items

struct CCUserBubble: View {
    let text: String
    let images: [String]
    let files: [String]
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !images.filter({ !$0.isEmpty }).isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(images.filter { !$0.isEmpty }, id: \.self) { CCThumbnail(path: $0, side: 92, radius: 12) }
                    }
                }
                .frame(maxWidth: 280).fixedSize(horizontal: true, vertical: false)
            } else if !images.isEmpty {
                Label("\(images.count) Bild\(images.count == 1 ? "" : "er")", systemImage: "photo").font(.footnote).foregroundStyle(DEVStyle.muted)
            }
            ForEach(files, id: \.self) { f in
                Label((f as NSString).lastPathComponent, systemImage: "doc").font(.footnote).lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(DEVStyle.surface, in: Capsule()).overlay(Capsule().strokeBorder(DEVStyle.line))
            }
            if !text.isEmpty {
                Text(text).font(.system(size: 17)).lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(DEVStyle.bubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contextMenu {
                        Button { UIPasteboard.general.string = text } label: { Label("Kopieren", systemImage: "doc.on.doc") }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 44)
    }
}

/// A small picture, read once and off the main thread (not again at every key press).
struct CCThumbnail: View {
    let path: String
    let side: CGFloat
    let radius: CGFloat
    @State private var image: UIImage?
    init(path: String, side: CGFloat, radius: CGFloat) { self.path = path; self.side = side; self.radius = radius }
    var body: some View {
        ZStack {
            DEVStyle.bubble
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(DEVStyle.muted) }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityLabel("Bild")
        .task(id: path) {
            let file = path, pixels = side * 3
            image = await Task.detached(priority: .userInitiated) {
                guard let full = UIImage(contentsOfFile: file) else { return nil }
                let scale = max(pixels / max(full.size.width, 1), pixels / max(full.size.height, 1))
                return full.preparingThumbnail(of: CGSize(width: full.size.width * min(1, scale), height: full.size.height * min(1, scale))) ?? full
            }.value
        }
    }
}

struct CCThinking: View {
    let text: String
    let live: Bool
    @State private var open = false
    init(text: String, live: Bool) { self.text = text; self.live = live }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.22)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle").font(.system(size: 12))
                    Text(live ? "Denkt nach …" : "Gedankengang").font(.system(size: 14, weight: .medium))
                    if !text.isEmpty { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0)) }
                }.foregroundStyle(DEVStyle.muted).frame(minHeight: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(text.isEmpty)
            if open && !text.isEmpty {
                Text(text).font(.system(size: 14)).foregroundStyle(DEVStyle.muted).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(DEVStyle.line).frame(width: 2) }
            }
        }
    }
}

struct CCToolCard: View {
    let tool: CCToolCall
    @State private var open = false
    init(tool: CCToolCall) { self.tool = tool }
    private var icon: String {
        switch tool.name {
        case "Bash", "BashOutput": return "terminal"
        case "Read": return "doc.text"
        case "Write": return "doc.badge.plus"
        case "Edit", "MultiEdit", "NotebookEdit": return "pencil"
        case "Glob", "Grep", "LS": return "magnifyingglass"
        case "WebFetch", "WebSearch": return "globe"
        case "Task", "Agent": return "person.2"
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet": return "checklist"
        case "Skill": return "sparkles"
        default: return tool.name.hasPrefix("mcp__") ? "puzzlepiece.extension" : "wrench.and.screwdriver"
        }
    }
    private var title: String { tool.summary.isEmpty ? CCReducer.describe(tool: tool.name, input: [:]).title : tool.summary }
    private var diff: DiffResult? {
        guard !(tool.oldText.isEmpty && tool.newText.isEmpty) else { return nil }
        return DiffEngine.cached(old: tool.oldText, new: tool.newText)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.22)) { open.toggle() } } label: {
                HStack(spacing: 9) {
                    statusIcon
                    Image(systemName: icon).font(.system(size: 13)).foregroundStyle(DEVStyle.muted).frame(width: 18)
                    Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if let d = diff, !d.isUnchanged {
                        Text("+\(d.added)").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(DEVStyle.added)
                        if d.removed > 0 { Text("−\(d.removed)").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(DEVStyle.danger) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(DEVStyle.muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 12).frame(minHeight: 42).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open {
                Rectangle().fill(DEVStyle.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 10) {
                    if !tool.command.isEmpty {
                        mono("$ " + tool.command)
                    } else if !tool.path.isEmpty {
                        Text(tool.path).font(.system(size: 12, design: .monospaced)).foregroundStyle(DEVStyle.muted).textSelection(.enabled)
                    } else if tool.name == "TodoWrite", let input = CCJSON.object(tool.inputJSON) {
                        Text(CCReducer.todos(input)).font(.system(size: 13)).textSelection(.enabled)
                    } else if !tool.inputJSON.isEmpty, tool.inputJSON != "{}" {
                        mono(String(CCJSON.pretty(tool.inputJSON).prefix(4000)))
                    }
                    if let d = diff { CCDiffView(diff: d) }
                    if !tool.output.isEmpty && tool.name != "Edit" && tool.name != "Write" && tool.name != "TodoWrite" {
                        mono(String(tool.output.prefix(6000)) + (tool.output.count > 6000 ? "\n…" : ""), muted: true)
                    } else if tool.status == .failed || tool.status == .denied, !tool.output.isEmpty {
                        Text(String(tool.output.prefix(1000))).font(.system(size: 12)).foregroundStyle(DEVStyle.danger)
                    }
                }.padding(12)
            }
        }
        .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DEVStyle.line, lineWidth: 1))
    }
    @ViewBuilder private var statusIcon: some View {
        switch tool.status {
        case .running: CCMark(size: 18, animating: true)
        case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(DEVStyle.added)
        case .failed: Image(systemName: "exclamationmark.circle.fill").font(.system(size: 15)).foregroundStyle(DEVStyle.danger)
        case .denied: Image(systemName: "nosign").font(.system(size: 15)).foregroundStyle(DEVStyle.muted)
        }
    }
    private func mono(_ s: String, muted: Bool = false) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(s).font(.system(size: 12, design: .monospaced)).foregroundStyle(muted ? DEVStyle.muted : DEVStyle.ink)
                .textSelection(.enabled).fixedSize(horizontal: true, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct CCDiffView: View {
    let diff: DiffResult
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(diff.lines.prefix(400).enumerated()), id: \.offset) { _, line in
                    switch line {
                    case .same(let s): row(" ", s, nil)
                    case .added(let s): row("+", s, DEVStyle.added)
                    case .removed(let s): row("−", s, DEVStyle.danger)
                    }
                }
                if diff.lines.count > 400 { Text("… \(diff.lines.count - 400) weitere Zeilen").font(.caption).foregroundStyle(DEVStyle.muted).padding(6) }
            }.padding(.vertical, 6).fixedSize(horizontal: true, vertical: true) // every row as wide as the longest
        }
        .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
    private func row(_ mark: String, _ text: String, _ color: Color?) -> some View {
        HStack(spacing: 6) {
            Text(mark).foregroundStyle(color ?? DEVStyle.muted).frame(width: 12)
            Text(text.isEmpty ? " " : text).foregroundStyle(color == nil ? DEVStyle.muted : DEVStyle.ink)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.horizontal, 8).padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.map { $0.opacity(0.12) } ?? Color.clear)
    }
}

/// Claude Code asks before a tool runs. Nothing is decided without a tap.
struct CCPermissionCard: View {
    let permission: CCPermission
    @ObservedObject private var engine = ClaudeEngine.shared
    @State private var answers: [String: Set<String>] = [:]
    @State private var own: [String: String] = [:]
    @State private var askAllowAll = false
    init(permission: CCPermission) { self.permission = permission }
    var body: some View {
        if permission.kind == .tool && !pending { decidedTool } else { card }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch permission.kind {
            case .tool: toolBody
            case .plan(let plan): planBody(plan)
            case .questions(let qs): questionBody(qs)
            }
        }
        .padding(14)
        .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(permission.state == .pending ? DEVStyle.accent.opacity(0.55) : DEVStyle.line, lineWidth: permission.state == .pending ? 1.5 : 1))
    }
    private var pending: Bool { permission.state == .pending }
    @ViewBuilder private var stateLine: some View {
        switch permission.state {
        case .pending: EmptyView()
        case .allowed: Label("Erlaubt", systemImage: "checkmark").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.added)
        case .allowedAuto: Label("Automatisch erlaubt", systemImage: "checkmark").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.added)
        case .allowedAlways: Label("Immer erlaubt", systemImage: "checkmark.seal").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.added)
        case .denied: Label("Abgelehnt", systemImage: "xmark").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.muted)
        case .cancelled: Label("Nicht mehr nötig", systemImage: "minus.circle").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.muted)
        }
    }
    private var toolBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(DEVStyle.accent)
                Text("Darf Claude das?").font(.system(size: 15, weight: .semibold))
            }
            Text(permission.title).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            if !permission.detail.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(String(permission.detail.prefix(3000))).font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 8))
            }
            if ["Edit", "Write", "MultiEdit"].contains(permission.toolName), let input = CCJSON.object(permission.inputJSON) {
                let change = CCReducer.change(tool: permission.toolName, input: input)
                let before = engine.overwritten[permission.requestID]
                if before != nil {
                    Label("Überschreibt eine vorhandene Datei", systemImage: "exclamationmark.triangle").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.amber)
                }
                if !(change.old.isEmpty && change.new.isEmpty) {
                    ScrollView { CCDiffView(diff: DiffEngine.cached(old: before ?? change.old, new: change.new)) }.frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
                }
            }
            CCFlow(spacing: 8) {
                Button { engine.answer(permission, allow: true) } label: { pill("Erlauben", prominent: true) }
                if permission.canAlwaysAllow {
                    Button { engine.answer(permission, allow: true, always: true) } label: { pill("Immer erlauben") }
                }
                Button { engine.answer(permission, allow: false) } label: { pill("Ablehnen") }
                if !engine.allowAll && engine.permissionMode != "plan" {
                    Button { askAllowAll = true } label: { pill("Nie mehr fragen") }
                }
            }.buttonStyle(.plain)
            .modifier(CCAllowAllConfirm(shown: $askAllowAll))
        }
    }
    /// Once decided, one line is enough: the tool's own card shows the rest.
    private var decidedTool: some View {
        HStack(spacing: 8) {
            stateLine.fixedSize()
            Text(permission.title).font(.footnote).foregroundStyle(DEVStyle.muted).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }
    private func planBody(_ plan: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.clipboard").foregroundStyle(DEVStyle.accent)
                Text("Plan").font(.system(size: 15, weight: .semibold))
            }
            CCMarkdownView(text: plan)
            if pending {
                CCFlow(spacing: 8) {
                    Button { engine.answer(permission, allow: true, mode: "default") } label: { pill("Plan umsetzen", prominent: true) }
                    if !engine.allowAll { Button { engine.answer(permission, allow: true, mode: "acceptEdits") } label: { pill("Umsetzen ohne Rückfrage bei Dateien") } }
                    Button { engine.answer(permission, allow: false) } label: { pill("Plan ändern") }
                }.buttonStyle(.plain)
                Text("„Plan ändern“: Claude wartet, dann schreibst du, was anders sein soll." + (engine.allowAll ? "" : " Befehle fragt Claude in jedem Fall einzeln.")).font(.caption).foregroundStyle(DEVStyle.muted)
            } else { stateLine }
        }
    }
    private func questionBody(_ qs: [CCQuestion]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.bubble.fill").foregroundStyle(DEVStyle.accent)
                Text("Rückfrage").font(.system(size: 15, weight: .semibold))
            }
            ForEach(qs) { q in
                VStack(alignment: .leading, spacing: 8) {
                    Text(q.question).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                        let chosen = answers[q.question, default: []].contains(option)
                        Button {
                            var set = answers[q.question, default: []]
                            if q.multiSelect { if chosen { set.remove(option) } else { set.insert(option) } } else { set = [option] }
                            answers[q.question] = set
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: chosen ? (q.multiSelect ? "checkmark.square.fill" : "largecircle.fill.circle") : (q.multiSelect ? "square" : "circle"))
                                    .foregroundStyle(chosen ? DEVStyle.accent : DEVStyle.muted)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option).font(.system(size: 15))
                                    if i < q.details.count, !q.details[i].isEmpty { Text(q.details[i]).font(.caption).foregroundStyle(DEVStyle.muted) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10).contentShape(Rectangle())
                            .background(chosen ? DEVStyle.accent.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain).disabled(!pending)
                    }
                    if pending {
                        TextField("Eigene Antwort …", text: Binding(get: { own[q.question] ?? "" }, set: { own[q.question] = $0 }), axis: .vertical)
                            .font(.system(size: 15)).lineLimit(1...4).padding(10)
                            .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            if pending {
                let complete = qs.allSatisfy { !answer(to: $0).isEmpty }
                HStack(spacing: 8) {
                    Button {
                        var out: [String: String] = [:]
                        for q in qs { out[q.question] = answer(to: q) }
                        engine.answer(permission, questions: out)
                    } label: { pill("Antworten", prominent: true) }.disabled(!complete).opacity(complete ? 1 : 0.5)
                    Button { engine.answer(permission, allow: false, message: "Der Nutzer möchte die Frage selbst im Chat beantworten.") } label: { pill("Selbst schreiben") }
                }.buttonStyle(.plain)
            } else { stateLine }
        }
    }
    /// The person's own words count instead of a single choice, and beside several.
    private func answer(to q: CCQuestion) -> String {
        let typed = (own[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = q.options.filter { answers[q.question, default: []].contains($0) }
        if typed.isEmpty { return chosen.joined(separator: ", ") }
        return q.multiSelect ? (chosen + [typed]).joined(separator: ", ") : typed
    }
    private func pill(_ title: String, prominent: Bool = false) -> some View {
        Text(title).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : DEVStyle.ink)
            .padding(.horizontal, 12).frame(minHeight: 38)
            .background(prominent ? DEVStyle.accent : DEVStyle.bubble, in: Capsule())
    }
}

/// Says once, before it is turned on, what "Alles erlauben" means.
struct CCAllowAllConfirm: ViewModifier {
    @Binding var shown: Bool
    @ObservedObject private var engine = ClaudeEngine.shared
    init(shown: Binding<Bool>) { _shown = shown }
    func body(content: Content) -> some View {
        content.alert("Alles erlauben?", isPresented: $shown) {
            Button("Alles erlauben") { engine.setAllowAll(true) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Claude ändert und löscht dann Dateien in ClaudeDEV, führt Befehle aus und nutzt verbundene Dienste wie GitHub, ohne dich zu fragen. Das gilt auch für neue Chats, bis du es ausschaltest.")
        }
    }
}

/// Buttons side by side, on the next line when there is no room (long words, large type).
struct CCFlow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = place(subviews, width: proposal.width ?? .infinity)
        let given = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        return CGSize(width: given ?? rows.map { $0.frame.maxX }.max() ?? 0, height: rows.map { $0.frame.maxY }.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for r in place(subviews, width: bounds.width) {
            subviews[r.index].place(at: CGPoint(x: bounds.minX + r.frame.minX, y: bounds.minY + r.frame.minY), proposal: ProposedViewSize(r.frame.size))
        }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> [(index: Int, frame: CGRect)] {
        var out: [(index: Int, frame: CGRect)] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let ideal = v.sizeThatFits(.unspecified)
            let size = ideal.width > width ? v.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            out.append((i, CGRect(origin: CGPoint(x: x, y: y), size: size)))
            x += size.width + spacing
            line = max(line, size.height)
        }
        return out
    }
}

struct CCNoticeRow: View {
    let notice: CCNotice
    var onLogin: () -> Void = {}
    var body: some View {
        switch notice.level {
        case .info:
            Text(notice.text).font(.footnote).foregroundStyle(DEVStyle.muted)
                .frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center)
        case .warning, .error, .login:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: notice.level == .warning ? "exclamationmark.triangle.fill" : "exclamationmark.octagon.fill")
                        .foregroundStyle(notice.level == .warning ? DEVStyle.amber : DEVStyle.danger)
                    Text(notice.level == .login ? "Claude Code ist nicht angemeldet." : notice.text)
                        .font(.system(size: 15)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                if notice.level == .login {
                    Text(notice.text).font(.caption).foregroundStyle(DEVStyle.muted).textSelection(.enabled)
                    Button(action: onLogin) {
                        Text("So meldest du dich an").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(minHeight: 38).background(DEVStyle.accent, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background((notice.level == .warning ? DEVStyle.amber : DEVStyle.danger).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct CCUsageRow: View {
    let usage: CCUsage
    var body: some View {
        Text(Self.line(usage)).font(.system(size: 12)).foregroundStyle(DEVStyle.muted)
    }
    static func tokens(_ n: Int) -> String {
        n >= 1000 ? String(format: "%.1fk", Double(n) / 1000).replacingOccurrences(of: ".", with: ",") : "\(n)"
    }
    static func line(_ u: CCUsage) -> String {
        var parts = ["\(tokens(u.inputTokens)) ein", "\(tokens(u.outputTokens)) aus"]
        if u.costUSD > 0 { parts.append(String(format: "≈ %.3f $", u.costUSD).replacingOccurrences(of: ".", with: ",")) }
        if u.durationMs > 0 { parts.append(u.durationMs >= 60_000 ? "\(u.durationMs / 60_000) min \(u.durationMs / 1000 % 60) s" : "\(max(1, u.durationMs / 1000)) s") }
        if u.contextPercent > 0 { parts.append("Kontext \(u.contextPercent) %") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Models

enum CCModels {
    struct Choice: Identifiable, Hashable { let id: String; let title: String; let detail: String }
    static let builtIn: [Choice] = [
        Choice(id: "claude-opus-5-6", title: "Opus 5.6", detail: "Voreinstellung, am stärksten für schwierige Aufgaben"),
        Choice(id: "", title: "Standard", detail: "Was Claude Code für dein Konto vorsieht"),
        Choice(id: "opus", title: "Opus", detail: "Immer das Opus, das Claude Code gerade verwendet"),
        Choice(id: "sonnet", title: "Sonnet", detail: "Schnell und sehr gut beim Programmieren"),
        Choice(id: "haiku", title: "Haiku", detail: "Am schnellsten, für kleine Dinge"),
        Choice(id: "opusplan", title: "Opus plant, Sonnet setzt um", detail: "Planen mit Opus, Umsetzen mit Sonnet"),
    ]
    static func choices(_ reported: [String: String]) -> [Choice] {
        var list = builtIn
        for (value, name) in reported.sorted(by: { $0.key < $1.key }) where !list.contains(where: { $0.id == value }) {
            list.append(Choice(id: value, title: name, detail: value))
        }
        return list
    }
    /// "claude-opus-4-5-20251101" → "Opus 4.5"
    static func pretty(_ id: String) -> String {
        if let c = builtIn.first(where: { $0.id == id }), !id.isEmpty { return c.title }
        guard id.hasPrefix("claude-") else { return id.isEmpty ? "Standard" : id }
        var parts = id.dropFirst(7).split(separator: "-").map(String.init)
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }
        guard let family = parts.first(where: { Int($0) == nil }) else { return id }
        let numbers = parts.filter { Int($0) != nil && $0.count <= 2 }
        return family.capitalized + (numbers.isEmpty ? "" : " " + numbers.joined(separator: "."))
    }
}

// MARK: - Greeting

enum CCGreeting {
    static func text(name: String, date: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let base: String
        switch hour {
        case 5..<11: base = "Guten Morgen"
        case 11..<18: base = "Hallo"
        case 18..<23: base = "Guten Abend"
        default: base = "Noch wach"
        }
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? base : "\(base), \(n)"
    }
}
