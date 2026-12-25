#!/usr/bin/env python3
"""Apply the ClaudeDEV overlay to a clean copy of Foundry 0.4.0."""
from pathlib import Path
import argparse, shutil, subprocess, plistlib, hashlib, json
PIN = "7ab3c5502ed93d11dd6a8534e58d6b7954e82151"
HERE = Path(__file__).resolve().parents[1]
VERSION = (HERE / "VERSION").read_text().strip()
BUILD = "8"  # raise with every release, or iOS may refuse to install over the old one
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
    change(app, '.onChange(of: showDevTab) { on in if !on && tab == .dev { tab = .claude } }', '''.task { ClaudeEngine.shared.configure(); ClaudeEngine.shared.background(scenePhase == .background) }
        .onChange(of: scenePhase) { phase in
            if phase == .active { ClaudeEngine.shared.background(false); DEVBuildStore.shared.background(false) }
            else if phase == .background { ClaudeEngine.shared.background(true); DEVBuildStore.shared.background(true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .devOpenSession)) { _ in tab = .claude }''')
    change(app, 'HengeLog.log("app", "opened with \\(url.absoluteString)")', 'HengeLog.log("app", "opened with scheme \\(url.scheme ?? "unknown")")')
    # The real Claude Code in its headless stream-json mode: the terminal gets a pipe mode (no tty, raw bytes),
    # and the chat writes JSON lines instead of typing into a screen. Interactive terminal use is unchanged.
    term = "ios/Henge/MacTerminal.swift"
    change(term, "    private(set) var started = false\n", """    private(set) var started = false
    /// ClaudeDEV: in pipe mode the program's output goes here as raw bytes, not to the screen. Set before start.
    var rawSink: ((Data) -> Void)?
    /// ClaudeDEV: what is sent before the program has its input (main thread only).
    private var pipeQueue: [String]?
""")
    change(term, "    fileprivate func output(_ bytes: [UInt8]) {\n", """    fileprivate func output(_ bytes: [UInt8]) {
        if let sink = rawSink {
            lock.lock(); lastOutput = ProcessInfo.processInfo.systemUptime; lock.unlock()
            sink(Data(bytes))
            return
        }
""")
    change(term, "    func send(_ s: String) {\n", """    func send(_ s: String) {
        if Thread.isMainThread, pipeQueue != nil { pipeQueue?.append(s); return }
""")
    change(term, "    func start(_ app: MacApp, arguments: String) {\n        guard !started else { return }\n        started = true\n",
           """    func start(_ app: MacApp, arguments: String, argv: [String]? = nil, pipe: Bool = false, extraEnv: [String] = [], cwd: String? = nil) {
        guard !started else { return }
        started = true
        if pipe { pipeQueue = [] }
        henge_tl_term_set_pipe(pipe ? 1 : 0)
""")
    change(term, '        env += ["BUN_JSC_useJIT=0", "BUN_OPTIONS=--preload=\\(pre.path)", "CLAUDE_CODE_TMPDIR=\\(tmp)", "DISABLE_AUTOUPDATER=1"]\n',
           '        env += ["BUN_JSC_useJIT=0", "BUN_OPTIONS=--preload=\\(pre.path)", "CLAUDE_CODE_TMPDIR=\\(tmp)", "DISABLE_AUTOUPDATER=1"]\n        env += extraEnv\n')
    change(term, "        var args = arguments.split(separator: \" \").map(String.init)\n", "        var args = argv ?? arguments.split(separator: \" \").map(String.init)\n")
    # A saved chat can only be resumed in the folder it was held in, and the person may choose the project.
    change(term, '        env.append("PWD=\\((projects.count == 1 ? projects[0] : Self.projects).path)")\n',
           '        let folder = cwd ?? (projects.count == 1 ? projects[0] : Self.projects).path\n        env.append("PWD=" + folder)\n')
    change(term, "dir = (projects.count == 1 ? projects[0] : Self.projects).path, name = app.name", "dir = folder, name = app.name")
    change(term, 'DispatchQueue.main.async { TerminalSession.shared.status = "Ended (\\(code)). Quit Foundry to run it again." }', '''DispatchQueue.main.async {
                    TerminalSession.shared.status = "Ended (\\(code)). Quit ClaudeDEV to run it again."
                    MainActor.assumeIsolated { ClaudeEngine.shared.processEnded(code) }
                }''')
    change(term, '                self.status = rc == 0 ? "" : "Could not start it: \\(why)"', '''                self.status = rc == 0 ? "" : "Could not start it: \\(why)"
                if rc == 0, let queued = self.pipeQueue { self.pipeQueue = nil; queued.forEach { self.send($0) } }
                else if rc != 0 { self.pipeQueue = nil; ClaudeEngine.shared.startFailed(why) }''')
    # In the terminal a working Claude Code draws all the time; as JSON it is silent while it thinks, and the app was let go in the background.
    change(term, "        return recent\n    }\n", "        if rawSink != nil { return MainActor.assumeIsolated { ClaudeEngine.shared.needsToStayAwake } } // asked on the main thread only\n        return recent\n    }\n")
    native = "ios/Henge/Native/henge-tl-term.c"
    change(native, "static int is_term(int fd) { return fd >= 0 && fd <= 2; }", """/* ClaudeDEV: in pipe mode standard input and output are a plain socket, not a terminal (no echo, no line editing):
   Claude Code reads --input-format stream-json only from a non-tty stdin. */
static int pipe_mode;
void henge_tl_term_set_pipe(int on) { pipe_mode = on != 0; }
static int is_term(int fd) { return !pipe_mode && fd >= 0 && fd <= 2; }""")
    change(native, "    cfmakeraw(&tio);\n    tio.c_iflag |= ICRNL;\n    tio.c_oflag |= OPOST | ONLCR;\n    tio.c_lflag |= ECHO | ICANON | ISIG | IEXTEN;\n",
           "    cfmakeraw(&tio);\n    if (!pipe_mode) {\n        tio.c_iflag |= ICRNL;\n        tio.c_oflag |= OPOST | ONLCR;\n        tio.c_lflag |= ECHO | ICANON | ISIG | IEXTEN;\n    }\n")
    change("ios/Henge/Native/henge-tl.h", "void henge_tl_term_write(const char *bytes, size_t len);\n",
           "void henge_tl_term_write(const char *bytes, size_t len);\n/* ClaudeDEV: before henge_tl_term_start, 1 makes standard input/output a plain pipe (no tty), 0 a terminal. */\nvoid henge_tl_term_set_pipe(int on);\n")
    # A Swift program built again must not take its old build's place: the Swift runtime, one for the app and all programs,
    # keeps pointing at what the old build registered. It then finds the new build's bytes there, traps with its locks
    # held, and the app goes down with it. Such a build gets memory of its own, and the old one stays as it is.
    loader, tool = "tl/loader/tl_loader.c", "tl/loader/tl_tool.h"
    change(loader, "static int map_segments(TlImage *im, char *err, size_t errlen) {\n", """static uint8_t *find_section(TlImage *im, const char *seg, const char *name, uint64_t *size);
/* ClaudeDEV: the Swift runtime keeps pointers into this image for good. */
static int image_has_swift(TlImage *im) {
    static const char *const names[] = {"__swift5_types", "__swift5_proto", "__swift5_protos"};
    uint64_t n = 0;
    for (int i = 0; i < 3; i++)
        if (find_section(im, "__TEXT", names[i], &n) && n) return 1;
    return 0;
}

static int map_segments(TlImage *im, char *err, size_t errlen) {
""")
    change(loader, "TlSlot *slot = g_want_slot && g_no_objc[im->ns] && im->fmh->filetype == MH_EXECUTE ?", "TlSlot *slot = g_want_slot && g_no_objc[im->ns] && im->fmh->filetype == MH_EXECUTE && !image_has_swift(im) ?")
    change(tool, "    if (!g_host) { set_err(err, errlen, \"nothing loaded yet\"); return NULL; }\n    if (!replacing) {\n", """    if (!g_host) { set_err(err, errlen, "nothing loaded yet"); return NULL; }
    if (replacing) { /* ClaudeDEV: not over a build with Swift in it (image_has_swift) */
        pthread_mutex_lock(&g_lock);
        int swift = 0;
        for (TlImage *im = g_images; im && !swift; im = im->next)
            if (im->ns == replacing->ns) swift = image_has_swift(im);
        if (swift) own_categories_gone(replacing->ns);
        pthread_mutex_unlock(&g_lock);
        if (swift) replacing = NULL;
    }
    if (!replacing) {
""")
    for name in ("ProjectMaker", "ProjectTools"):
        change(f"ios/Henge/{name}.swift", "There is no toolchain: Files > Foundry > Projects needs", "There is no toolchain: Files > ClaudeDEV > Projects needs")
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
    info.update(CFBundleDisplayName="ClaudeDEV", CFBundleShortVersionString=VERSION, CFBundleVersion=BUILD, LSApplicationCategoryType="public.app-category.developer-tools")
    info["CFBundleURLTypes"][0]["CFBundleURLSchemes"] = ["claudedev"]
    info.pop("LSSupportsGameMode", None); info.pop("GCSupportsGameMode", None)
    if (ios / "ClaudeDEV").exists() or (ios / "ClaudeDEVAssets.xcassets").exists():
        raise SystemExit("Overlay already present; use a fresh checkout.")
    for p, s in changes.items(): p.write_text(s)
    plist.write_bytes(plistlib.dumps(info, sort_keys=False))
    shutil.copytree(HERE / "Overlay/ClaudeDEV", ios / "ClaudeDEV")
    shutil.copytree(HERE / "Overlay/ClaudeDEVAssets.xcassets", ios / "ClaudeDEVAssets.xcassets")
    print(f"ClaudeDEV {VERSION} overlay applied to", root)
if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("checkout", type=Path)
    p.add_argument("--fixture", action="store_true", help=argparse.SUPPRESS)
    args = p.parse_args()
    apply(args.checkout, fixture=args.fixture)
