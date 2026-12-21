#!/usr/bin/env python3
"""Apply a versioned ClaudeDEV overlay to a clean copy of Foundry 0.4.0."""
from pathlib import Path
import argparse, shutil, subprocess, plistlib, hashlib, json
PIN = "7ab3c5502ed93d11dd6a8534e58d6b7954e82151"
HERE = Path(__file__).resolve().parents[1]
def apply(root: Path, fixture=False):
    root = root.resolve()
    ios = root / "ios/Henge"
    if not fixture:
        git = lambda *a: subprocess.check_output(["git", "-C", str(root), *a], text=True).strip()
        if git("rev-parse","HEAD") != PIN:
            raise SystemExit(f"Wrong upstream commit; expected {PIN}")
        if git("status","--porcelain"):
            raise SystemExit("Use a fresh, clean Foundry checkout. Existing changes will not be overwritten.")
    manifest = json.loads((HERE / "scripts/upstream-files.json").read_text())
    for name, digest in manifest.items():
        f = root / name
        if not f.is_file() or hashlib.sha256(f.read_bytes()).hexdigest() != digest:
            raise SystemExit("Upstream file differs: " + name)
    changes = {}
    def change(path, old, new):
        p = root / path
        s = changes.get(p, p.read_text())
        if s.count(old) != 1:
            raise SystemExit(f"Expected exactly one patch anchor: {path} / {old[:80]}")
        changes[p] = s.replace(old, new, 1)
    app = "ios/Henge/HengeApp.swift"
    change(app, '        Desk.applyBars() // before the first tab bar is made', '''        Desk.applyBars() // before the first tab bar is made
        UserDefaults.standard.register(defaults: [MacAppsFeature.key: true])''')
    change(app, '''            TabView(selection: $tab) {
                ClaudeTabView()
                    .tabItem { Label("Claude", systemImage: "terminal") }
                    .tag(Tab.claude)
                ChatTabView()
                    .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                    .tag(Tab.chat)
                if showDevTab {
                    DevModeView()
                        .tabItem { Label("Dev", systemImage: "hammer") }
                        .tag(Tab.dev)
                }
                HomeView(running: $running, tab: $tab)
                    .tabItem { Label("Macs", systemImage: "macwindow") }
                    .tag(Tab.macs)
                InstallView()
                    .tabItem { Label("Install", systemImage: "arrow.down.circle") }
                    .tag(Tab.install)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(Tab.settings)
            }
            .tint(Desk.accentLight)
''', '''            DEVChatView(openDestination: { tab = $0 })
                .opacity(tab == .claude ? 1 : 0)
                .allowsHitTesting(tab == .claude)
                .accessibilityHidden(tab != .claude)
            if tab != .claude {
                VStack(spacing: 0) {
                    HStack {
                        Button { tab = .claude } label: {
                            Label("Chat", systemImage: "chevron.left")
                                .font(.subheadline.weight(.medium))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 19).padding(.vertical, 9)
                    .background(DEVStyle.canvas)
                    switch tab {
                    case .dev: DEVWorkspaceView()
                    case .settings: NavigationStack { DEVSetupView() }
                    case .chat: ChatTabView()
                    case .macs: HomeView(running: $running, tab: $tab)
                    case .install: InstallView()
                    case .claude: EmptyView()
                    }
                }
                .background(DEVStyle.canvas.ignoresSafeArea())
                .tint(DEVStyle.accent)
            }
''')
    change(app, '.onChange(of: showDevTab) { on in if !on && tab == .dev { tab = .claude } }', '''.task { DEVSession.shared.configure(); DEVSession.shared.background(scenePhase == .background) }
        .onChange(of: scenePhase) { phase in
            if phase == .active { DEVSession.shared.background(false); DEVBuildStore.shared.background(false) }
            else if phase == .background { DEVSession.shared.background(true); DEVBuildStore.shared.background(true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .devOpenSession)) { _ in tab = .claude }''')
    change(app, 'HengeLog.log("app", "opened with \\(url.absoluteString)")', 'HengeLog.log("app", "opened with scheme \\(url.scheme ?? "unknown")")')
    # Retain JIT and the actual terminal; only instrument authenticated local events.
    term = "ios/Henge/MacTerminal.swift"
    change(term, '                args += ["--mcp-config", config.path]', '''                args += ["--mcp-config", config.path]
                if !args.contains(where: { $0 == "--settings" || $0.hasPrefix("--settings=") }),
                   let settings = DEVHooks.settings(port: s.port, secret: s.secret, home: Self.home) {
                    args += ["--settings", settings.path]
                }''')
    change(term, 'DispatchQueue.main.async { TerminalSession.shared.status = "Ended (\\(code)). Quit Foundry to run it again." }', '''DispatchQueue.main.async {
                    TerminalSession.shared.status = "Ended (\\(code)). Quit ClaudeDEV to run it again."
                    DEVSession.shared.ended("Prozess beendet (\\(code)).")
                }''')
    change(term, '                self.status = rc == 0 ? "" : "Could not start it: \\(why)"', '''                self.status = rc == 0 ? "" : "Could not start it: \\(why)"
                if rc != 0 { DEVSession.shared.ended("Start fehlgeschlagen (\\(rc)).") }''')
    change("ios/Henge/ToolServer.swift", '''                if let r = answer(m) { out = r } else { code = 202 }''', '''                if lines[0].hasPrefix("POST /claudedev/events ") {
                    if body.count <= 262144 && DEVHooks.receive(m) { out = Data("{}".utf8) }
                    else { code = 400; out = Data("{}".utf8) }
                } else if let r = answer(m) { out = r } else { code = 202 }''')
    change("ios/Henge/MacApps.swift", "private struct GitHubConnector: View {", "struct GitHubConnector: View {")
    change("ios/Henge/ChatTab.swift", 'guard link.scheme == "henge", link.host == "chat",', 'guard link.scheme == "claudedev", link.host == "chat",')
    change("ios/Henge/JIT/JITSetup.swift", "localdevvpn://enable?scheme=henge", "localdevvpn://enable?scheme=claudedev")
    change("ios/project.yml", "HENGE_BUNDLE_IDENTIFIER: com.henge.app", "HENGE_BUNDLE_IDENTIFIER: com.claudedev.studio")
    change("ios/project.yml", '''      - path: Henge/AppIcon.icon
        type: file
        buildPhase: resources''', '''      - path: Henge/ClaudeDEVAssets.xcassets
        buildPhase: resources''')
    change("ios/project.yml", '          - "AppIcon.icon"','          - "AppIcon.icon"\n          - "ClaudeDEVAssets.xcassets"')
    plist = ios / "Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info.update(CFBundleDisplayName="ClaudeDEV", CFBundleShortVersionString="0.2.0", CFBundleVersion="2", LSApplicationCategoryType="public.app-category.developer-tools")
    info["CFBundleURLTypes"][0]["CFBundleURLSchemes"] = ["claudedev"]
    info.pop("LSSupportsGameMode", None); info.pop("GCSupportsGameMode", None)
    if (ios / "ClaudeDEV").exists() or (ios / "ClaudeDEVAssets.xcassets").exists():
        raise SystemExit("Overlay already present; use a fresh checkout.")
    for p, s in changes.items(): p.write_text(s)
    plist.write_bytes(plistlib.dumps(info, sort_keys=False))
    shutil.copytree(HERE / "Overlay/ClaudeDEV", ios / "ClaudeDEV")
    shutil.copytree(HERE / "Overlay/ClaudeDEVAssets.xcassets", ios / "ClaudeDEVAssets.xcassets")
    print("ClaudeDEV 0.2.0 overlay applied to", root)
if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("checkout", type=Path)
    p.add_argument("--fixture", action="store_true", help=argparse.SUPPRESS)
    args = p.parse_args()
    apply(args.checkout, fixture=args.fixture)
