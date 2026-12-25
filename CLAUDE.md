# ClaudeDEV – notes for Claude

Overlay repo: patches a pinned Foundry (Tomba247/Henge @ 7ab3c55) and adds Overlay/ClaudeDEV/*.swift.

- Chat = real Claude Code in headless stream-json mode (`CCEngine.swift` starts it, `CCProtocol.swift` folds the
  stream into items). No terminal scraping. Foundry gets a pipe mode in henge-tl-term.c (stdin must not be a tty).
- One program per app launch (Foundry): new chat = `/clear`, resume = `--resume` at start only.
- Tests: `sh tests/run.sh <Foundry checkout>` (logic + overlay). `tests/preview`: the real UI against stubs, for the engine
  self test and the README's screenshots (workflow "Preview"). CCProtocol, CCMarkdownParser, DiffEngine, CCCrash: Foundation only.
- `tests/loader`: a Swift program rebuilt and run again in one launch, in Foundry's loader on a Mac (workflow "Loader").
- Version: `VERSION`; raise `BUILD` in `scripts/apply_overlay.py` with every release.
  On the phone: Projects/ClaudeDEV-ProtoTest (tool) and Projects/ClaudeDEV-Check (stubs, compile check; `sh sync.sh` first).
- IPA: GitHub Actions "Build ClaudeDEV IPA" (manual). The full Foundry build cannot run on the phone (kit/ missing).
- Safety: permissions only on an explicit tap, or by "Alles erlauben" (`allowAll`), which is off by default and turned on
  only by the person, after a warning; plans and questions always wait for the person; no secrets in logs (OAuth token only in Keychain + process env).
- UI language German, Du-Form; colors only from DEVStyle (Claudia palette).
