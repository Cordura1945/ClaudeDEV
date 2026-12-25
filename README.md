<p align="center">
  <img src="docs/images/hero.png" alt="ClaudeDEV: Chat mit Code, Freigabe und Startbildschirm auf dem iPhone" width="100%">
</p>

<h1 align="center">ClaudeDEV</h1>

<p align="center">
  <b>Claude Code als richtige iPhone-App.</b><br>
  Chatten, Code ändern, Befehle freigeben und Apps bauen, direkt auf dem Gerät.
</p>

<p align="center">
  <a href="https://github.com/Cordura1945/ClaudeDEV/actions/workflows/check-source.yml"><img src="https://github.com/Cordura1945/ClaudeDEV/actions/workflows/check-source.yml/badge.svg?branch=main" alt="Tests"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-1F1E1D" alt="iOS 17 oder neuer">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-C96442" alt="SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/badge/Lizenz-GPL--2.0--or--later-6F6D66" alt="Lizenz"></a>
</p>

<p align="center"><b>Deutsch</b> · <a href="README.en.md">English</a></p>

ClaudeDEV ist eine native Oberfläche für [Claude Code](https://code.claude.com/docs/en/overview). Das echte Programm läuft auf dem iPhone, mit deinem eigenen Claude-Konto. Die technische Grundlage ist [Foundry](https://github.com/Tomba247/Henge); ClaudeDEV ersetzt dessen Terminal durch einen Chat.

> [!NOTE]
> Inoffizielles Hobbyprojekt, nicht mit Anthropic verbunden. Es braucht Sideloading und JIT, gehört also in erfahrene Hände. Claude Code selbst ist nicht enthalten.

## So sieht es aus

| Chat | Freigabe | Plan |
|:---:|:---:|:---:|
| <img src="docs/images/chat-light.png" width="250" alt="Antwort mit Werkzeugkarten und Code"> | <img src="docs/images/permission-dark.png" width="250" alt="Freigabekarte mit Änderungen in Rot und Grün"> | <img src="docs/images/plan-light.png" width="250" alt="Plan mit Knöpfen zum Umsetzen"> |
| Antworten erscheinen live, Werkzeuge als Karten | Du entscheidest, was Claude darf | Erst planen, dann umsetzen |

| Rückfrage | Verlauf | Projekte |
|:---:|:---:|:---:|
| <img src="docs/images/question-dark.png" width="250" alt="Rückfrage mit Auswahl und eigenem Text"> | <img src="docs/images/drawer-dark.png" width="250" alt="Seitenmenü mit gespeicherten Chats"> | <img src="docs/images/workspace-dark.png" width="250" alt="Arbeitsbereich mit Projekten"> |
| Auswählen oder selbst antworten | Alte Chats lesen und fortsetzen | Dateien, Editor, Build & Tests |

<sub>Aufgenommen im Simulator mit der echten Oberfläche und erfundenen Beispieldaten.</sub>

## Was es kann

- **Live-Chat** mit Markdown, Tabellen, farbigem Code und einklappbarem Gedankengang
- **Änderungen sehen:** jede Dateiänderung in Rot und Grün, auch bevor eine vorhandene Datei überschrieben wird
- **Freigaben:** Erlauben, Immer erlauben (für die Sitzung) oder Ablehnen. Wer nicht gefragt werden will, schaltet „Alles erlauben“ ein.
- **Planen-Modus** und **Rückfragen** mit Auswahl oder eigener Antwort
- **Slash-Befehle:** `/` tippen zeigt, was Claude Code gerade anbietet
- **Bilder und Dateien** anhängen, auch HEIC-Fotos
- **Verlauf:** Chats durchsuchen, fortsetzen, als Markdown teilen, löschen
- **Verbrauch:** Tokens, ungefähre Kosten und Kontextfüllung je Antwort, Hinweis vor dem Nutzungslimit
- **Projekte:** Ordner für Claude wählen, Dateien bearbeiten, IPAs bauen, GitHub-Repos importieren
- **Mitteilungen**, wenn eine Antwort fertig ist oder eine Freigabe fehlt

## Was du brauchst

| | |
|---|---|
| **Gerät** | iPhone oder iPad mit A14, M1 oder neuer, ab iOS 17 |
| **Sideloader** | zum Beispiel SideStore, AltStore oder Feather |
| **JIT** | StikDebug, TrollStore oder Foundrys eigener Helfer (ab iOS 26) |
| **Claude-Konto** | Pro, Max, Ultra, Team, Enterprise oder Console. Das kostenlose Konto enthält kein Claude Code. |
| **Claude Code** | die Programmdatei für macOS arm64, siehe Schritt 3 |
| **Toolchain** | nur wenn du auf dem iPhone Apps bauen willst: [Anleitung von Foundry](https://github.com/Tomba247/Henge/blob/7ab3c5502ed93d11dd6a8534e58d6b7954e82151/docs/BUILD-YOUR-TOOLCHAIN.md) |

## Einrichten

### 1. IPA bauen

Dafür reicht der Browser, ein Mac ist nicht nötig.

1. Oben rechts auf **Fork** tippen.
2. Im Fork **Actions** öffnen und Workflows erlauben.
3. **Build ClaudeDEV IPA → Run workflow** starten. Das dauert ungefähr zehn Minuten.
4. Im fertigen Lauf unter **Artifacts** die Datei `ClaudeDEV-…-unsigned` laden und entpacken.

### 2. Installieren

1. Die IPA mit deinem Sideloader signieren und installieren.
2. Wenn dein Zertifikat es erlaubt, **Increased Memory Limit** einschalten.
3. Bei einem Update dieselbe Bundle-ID (`com.claudedev.studio`) verwenden, dann bleiben Chats und Projekte erhalten.

### 3. Claude Code holen

Die Datei kommt direkt von Anthropic:

- **Mit Mac:** Claude Code [installieren](https://code.claude.com/docs/en/setup). Das Programm liegt danach in `~/.local/share/claude/versions/`; benutze die Datei mit der neuesten Nummer und benenne sie in `claude` um.
- **Ohne Mac:** Das npm-Paket [`@anthropic-ai/claude-code-darwin-arm64`](https://www.npmjs.com/package/@anthropic-ai/claude-code-darwin-arm64) laden und entpacken. Darin steckt dieselbe Programmdatei.

Lege sie in der Dateien-App unter **ClaudeDEV → Mac Apps** ab oder importiere sie über **Claude Code hinzufügen** auf dem Startbildschirm.

### 4. JIT einschalten und anmelden

1. ClaudeDEV öffnen und auf **JIT aktivieren** tippen. Das ist nach jedem Neustart der App nötig.
2. Eine Nachricht schicken. Fehlt die Anmeldung, zeigt die App beide Wege:
   - **Im Terminal:** App neu starten, Menü → Terminal, `/login`, App wieder neu starten.
   - **Mit Schlüssel:** am Computer `claude setup-token` ausführen und den Schlüssel in ClaudeDEV einfügen.

Fertig. Probier zum Beispiel: *„Lege einen Ordner Hallo an und schreib eine kleine SwiftUI-App hinein.“*

## Wenn etwas klemmt

| Problem | Lösung |
|---|---|
| Der Build endet nach 15 Minuten ohne Protokoll | GitHub hatte keinen freien Mac. Im Lauf auf **Re-run jobs** tippen. |
| „JIT ist aus“ | JIT nach jedem App-Start neu aktivieren |
| „In diesem App-Start lief schon ein anderes Programm“ | App ganz schließen und neu öffnen. Chat und Terminal gehen nicht im selben Start. |
| Die erste Antwort dauert lange | Claude Code startet auf dem iPhone langsamer als am Computer. Danach geht es schneller. |
| Alter Chat geht erst „beim nächsten Start“ weiter | Claude Code kann eine Sitzung nur beim Programmstart öffnen. App neu starten, dann schreiben. |
| Im Hintergrund passiert nichts mehr | iOS hält Apps an. Bei langen Aufgaben ClaudeDEV offen lassen. |
| Werkzeug endet mit Code 127 | Foundrys Codespeicher ist voll. App neu öffnen und JIT wieder einschalten. |

Etwas anderes? [Issue öffnen](https://github.com/Cordura1945/ClaudeDEV/issues), bitte mit iOS-Version, Gerät und Version von Claude Code. Keine Schlüssel oder privaten Chats mitschicken.

## Wie es funktioniert

```mermaid
flowchart LR
    UI["Chat (SwiftUI)"] <-->|Aktionen, Zustand| E["CCEngine<br>Prozess und Sitzung"]
    E <-->|JSON-Zeilen| T["Foundry<br>Pipe-Modus"]
    T <--> C["Claude Code"]
    C <-->|HTTPS| A["Anthropic"]
    E --> P["CCProtocol<br>JSON → Chat"]
    P --> UI
```

Die App liest keinen Terminalbildschirm ab. Sie startet Claude Code im Headless-Modus, über den auch das offizielle Agent SDK läuft:

```sh
claude -p --input-format stream-json --output-format stream-json --verbose \
       --include-partial-messages --permission-prompt-tool stdio
```

Dieses Repo enthält nur das, was ClaudeDEV zu Foundry hinzufügt. `scripts/apply_overlay.py` spielt es auf einen festgelegten Foundry-Stand auf und bricht ab, wenn dort etwas nicht passt.

| Ordner | Inhalt |
|---|---|
| `Overlay/ClaudeDEV` | die Oberfläche: Chat, Protokoll, Editor, Build-Center |
| `scripts` | Overlay auf Foundry anwenden |
| `tests` | Logiktests, Overlay-Test, Vorschau-App für den Simulator |
| `docs` | Bilder |

## Datenschutz

- Chats, Projekte und Anmeldung liegen auf deinem Gerät, ein eingefügter Schlüssel im iOS-Schlüsselbund.
- ClaudeDEV hat keinen eigenen Server und sammelt nichts. Was du schreibst und was Claude liest, geht über Claude Code an Anthropic, nach deren Bedingungen.

## Mitentwickeln

```sh
git clone https://github.com/Cordura1945/ClaudeDEV && cd ClaudeDEV
git clone https://github.com/Tomba247/Henge.git ../Foundry
git -C ../Foundry checkout 7ab3c5502ed93d11dd6a8534e58d6b7954e82151

sh tests/run.sh ../Foundry              # Logik und Overlay, macOS oder Linux mit Swift
bash tests/preview/run.sh shots         # Oberfläche im Simulator, Selbsttest, Screenshots (macOS)
python3 scripts/apply_overlay.py ../Foundry
```

Geräteabnahme: [TESTPLAN.md](TESTPLAN.md) · Änderungen: [CHANGELOG.md](CHANGELOG.md)

## Lizenz und Dank

GPL-2.0-or-later, siehe [LICENSE](LICENSE) und [NOTICE.md](NOTICE.md). ClaudeDEV steht auf [Foundry](https://github.com/Tomba247/Henge) von Tomba247 und [Henge](https://github.com/Leviidev/Henge) von Leviidev. Claude und Claude Code sind Marken von Anthropic.
