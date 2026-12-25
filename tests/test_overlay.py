"""Non-destructive overlay integration and security invariants, no Xcode needed."""
import tempfile, pathlib, shutil, subprocess, sys, json, plistlib, hashlib, unittest
P = pathlib.Path(__file__).resolve().parents[1]
UPSTREAM = pathlib.Path(sys.argv.pop(1)).resolve()
FILES = json.loads((P/"scripts/upstream-files.json").read_text())
class Overlay(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name)
        for file in FILES:
            dst = self.root/file
            dst.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(UPSTREAM/file, dst)
    def tearDown(self):
        self.temp.cleanup()
    def apply(self):
        return subprocess.run([sys.executable,str(P/"scripts/apply_overlay.py"),str(self.root),"--fixture"],capture_output=True,text=True)
    def test_patch(self):
        result=self.apply()
        self.assertEqual(result.returncode,0,result.stderr)
        ios=self.root/"ios/Henge"
        info=plistlib.loads((ios/"Info.plist").read_bytes())
        self.assertEqual(info["CFBundleDisplayName"],"ClaudeDEV")
        self.assertEqual(info["CFBundleURLTypes"][0]["CFBundleURLSchemes"],["claudedev"])
        self.assertIn("com.claudedev.studio",(self.root/"ios/project.yml").read_text())
        self.assertIn("DEVChatView(openDestination:", (ios/"HengeApp.swift").read_text())
        self.assertNotIn("TabView(selection: $tab)", (ios/"HengeApp.swift").read_text())
        self.assertIn("DEVWorkspaceView()", (ios/"HengeApp.swift").read_text())
        term=(ios/"MacTerminal.swift").read_text()
        self.assertIn("henge_tl_term_set_pipe(pipe ? 1 : 0)", term)
        self.assertIn("var args = argv ?? arguments.split", term)
        self.assertIn("ClaudeEngine.shared.processEnded(code)", term)
        native=(ios/"Native/henge-tl-term.c").read_text()
        self.assertIn("static int is_term(int fd) { return !pipe_mode && fd >= 0 && fd <= 2; }", native)
        # The interactive terminal keeps its line discipline.
        self.assertIn("    if (!pipe_mode) {\n        tio.c_iflag |= ICRNL;", native)
        self.assertIn("void henge_tl_term_set_pipe(int on);", (ios/"Native/henge-tl.h").read_text())
        self.assertIn("ClaudeEngine.shared.configure()", (ios/"HengeApp.swift").read_text())
        self.assertEqual(info["CFBundleShortVersionString"],(P/"VERSION").read_text().strip())
        self.assertIn("dir = folder, name = app.name", term)
        self.assertIn("ClaudeEngine.shared.needsToStayAwake", term)
        self.assertIn('env.append("PWD=" + folder)', term)
        self.assertIn("scheme=claudedev", (ios/"JIT/JITSetup.swift").read_text())
        self.assertTrue((ios/"ClaudeDEVAssets.xcassets/AppIcon.appiconset/AppIcon.png").is_file())
        self.assertNotEqual(self.apply().returncode,0)
        for file,digest in FILES.items():
            self.assertEqual(hashlib.sha256((UPSTREAM/file).read_bytes()).hexdigest(),digest)
    def test_modified_input_refused_before_changes(self):
        file=self.root/"ios/Henge/HengeApp.swift"
        file.write_text(file.read_text()+"\n// Changed")
        original=(self.root/"ios/project.yml").read_bytes()
        self.assertNotEqual(self.apply().returncode,0)
        self.assertEqual((self.root/"ios/project.yml").read_bytes(),original)
        self.assertFalse((self.root/"ios/Henge/ClaudeDEV").exists())
if __name__=="__main__": unittest.main(verbosity=2)
