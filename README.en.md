<p align="center">
  <img src="docs/images/hero.png" alt="ClaudeDEV: chat with code, a permission request and the start screen on iPhone" width="100%">
</p>

<h1 align="center">ClaudeDEV</h1>

<p align="center">
  <b>Claude Code as a real iPhone app.</b><br>
  Chat, change code, approve commands and build apps, right on the device.
</p>

<p align="center"><a href="README.md">Deutsch</a> · <b>English</b></p>

ClaudeDEV is a native interface for [Claude Code](https://code.claude.com/docs/en/overview). The real program runs on your iPhone with your own Claude account. It is built on [Foundry](https://github.com/Tomba247/Henge) and replaces its terminal with a chat. The app's interface is in German.

> [!NOTE]
> Unofficial hobby project, not affiliated with Anthropic. It needs sideloading and JIT, so some experience helps. Claude Code itself is not included.

| Chat | Permission | Plan |
|:---:|:---:|:---:|
| <img src="docs/images/chat-light.png" width="250" alt="Answer with tool cards and code"> | <img src="docs/images/permission-dark.png" width="250" alt="Permission card with a red and green diff"> | <img src="docs/images/plan-light.png" width="250" alt="Plan with buttons to carry it out"> |

<sub>Taken in the simulator: the real interface with made-up sample data.</sub>

## Features

- Live chat with Markdown, tables, highlighted code and collapsible thinking
- Every file change as a diff, also before an existing file is overwritten
- Allow, always allow (for the session) or deny, or switch to "allow everything" and never be asked; plan mode; questions with choices or your own answer
- Slash commands: type `/` to see what Claude Code offers
- Pictures (HEIC too) and files as attachments
- Saved chats: search, resume, share as Markdown, delete
- Tokens, estimated cost and context use per answer; a notice before you reach your usage limit
- Projects: choose Claude's folder, edit files, build IPAs, import GitHub repositories

## Requirements

- iPhone or iPad with A14, M1 or newer, iOS 17 or later
- A sideloader (SideStore, AltStore, Feather…) and a way to turn on JIT (StikDebug, TrollStore, or Foundry's helper on iOS 26 and later)
- A Claude Pro, Max, Ultra, Team, Enterprise or Console account
- To build apps on the phone: a [toolchain](https://github.com/Tomba247/Henge/blob/7ab3c5502ed93d11dd6a8534e58d6b7954e82151/docs/BUILD-YOUR-TOOLCHAIN.md)

## Setup

1. **Build the IPA.** Fork this repository, open **Actions**, allow workflows, then run **Build ClaudeDEV IPA**. After about ten minutes the IPA is under **Artifacts**.
2. **Install it** with your sideloader. Add the *increased memory limit* entitlement if your certificate allows it. For updates keep the bundle ID `com.claudedev.studio`, so your chats and projects stay.
3. **Get Claude Code** (macOS arm64) from Anthropic. On a Mac, [install it](https://code.claude.com/docs/en/setup) and take the newest file in `~/.local/share/claude/versions/`, renamed to `claude`. Without a Mac, unpack the npm package [`@anthropic-ai/claude-code-darwin-arm64`](https://www.npmjs.com/package/@anthropic-ai/claude-code-darwin-arm64). Put the file in Files → ClaudeDEV → Mac Apps.
4. **Turn on JIT** with *JIT aktivieren*, after every launch of the app.
5. **Sign in.** Either relaunch the app, open Terminal from the menu, run `/login` and relaunch again; or run `claude setup-token` on a computer and paste the token into ClaudeDEV.

## Good to know

- One program per app launch: chat and terminal cannot run in the same launch, and an older chat can only be resumed before the first message.
- If the build ends after 15 minutes without a log, GitHub had no free Mac. Choose *Re-run jobs*.
- iOS pauses apps in the background. Keep ClaudeDEV open for long tasks.
- Chats, projects and sign-in stay on your device. ClaudeDEV has no server. What you write and what Claude reads goes to Anthropic through Claude Code.

## Development

```sh
sh tests/run.sh ../Foundry        # logic and overlay (macOS, or Linux with Swift)
bash tests/preview/run.sh shots   # UI in the simulator, self test, screenshots (macOS)
```

`Overlay/ClaudeDEV` holds the app's code. `scripts/apply_overlay.py` applies it to a pinned Foundry commit. The app talks to Claude Code through its headless `stream-json` mode, the channel the Agent SDK uses as well.

## License

GPL-2.0-or-later, see [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). Built on [Foundry](https://github.com/Tomba247/Henge) by Tomba247 and [Henge](https://github.com/Leviidev/Henge) by Leviidev. Claude and Claude Code are trademarks of Anthropic.
