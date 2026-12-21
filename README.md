# ClaudeDEV 0.4.0

Native iPhone-Oberfläche für das echte Claude Code, auf Basis von Foundry 0.4.0.
Nicht offiziell mit Anthropic verbunden. Bundle-ID `com.claudedev.studio`.

## Was sich gegenüber 0.3.0 geändert hat

0.3.0 hat Claude Code im Terminal gesteuert: Text einfügen, Bildschirm auslesen, Return schicken.
Das war unzuverlässig (Doppelsendungen, hängende Entwürfe, Antworten erst nach dem Speichern in die JSONL-Datei).

0.4.0 nutzt den eingebauten Headless-Modus von Claude Code, über den auch das offizielle Agent SDK läuft:

    claude -p --input-format stream-json --output-format stream-json --verbose
           --include-partial-messages --permission-prompt-tool stdio

Pro Richtung ein JSON-Objekt pro Zeile. Damit gibt es:

- **Live-Text:** Antworten erscheinen Wort für Wort, ebenso der Gedankengang (einklappbar).
- **Werkzeuge als Karten:** Befehl, Datei, Ausgabe; Edit/Write mit Rot/Grün-Diff (+/− Zeilen).
- **Freigaben im Chat:** echte `can_use_tool`-Anfragen mit „Erlauben / Immer erlauben / Ablehnen“.
  Ohne Antippen wird nichts erlaubt.
- **Planen-Modus:** Plan als Karte mit „Plan umsetzen / Plan ändern“. Rückfragen
  (AskUserQuestion) mit Auswahlknöpfen.
- **Stopp:** bricht über `interrupt` ab, ohne den Prozess zu beenden.
- **Modell live wechseln** (`set_model`); Standard, Opus, Sonnet, Haiku, Opus-plant-Sonnet-setzt-um,
  dazu was Claude Code selbst meldet.
- **Bilder** gehen als echte Bildinhalte an Claude, andere Dateien als Pfad.
- **Neuer Chat** über Claude Codes eigenes `/clear`; der alte Chat bleibt im Verlauf.
- **Verlauf:** gespeicherte Chats lesen, fortsetzen (`--resume`).
- **Verbrauch** pro Antwort: Tokens, ungefähre Kosten, Dauer.
- **Mitteilungen**, wenn die App im Hintergrund ist und eine Antwort fertig ist oder eine Freigabe fehlt.

Oberfläche im Claudia-Stil: warme Hell/Dunkel-Farben, Serifen-Überschriften, Antworten ohne Blase,
Nutzer-Blase rechts, Eingabefeld mit 24-pt-Ecken, Plus-Menü, Modell-Kapsel, bewegtes Logo statt Drehrad,
Seitenmenü mit Chats, Projekten und Werkzeugen.

### Änderungen an Foundry (Overlay)

- `henge-tl-term.c` / `henge-tl.h`: neuer **Pipe-Modus** (`henge_tl_term_set_pipe`). Standardeingabe und
  -ausgabe sind dann ein normaler Socket statt eines simulierten Terminals. Nötig, weil Claude Code
  `--input-format stream-json` nur liest, wenn stdin kein TTY ist. Das interaktive Terminal bleibt unverändert.
- `MacTerminal.swift`: `start(..., argv:, pipe:, extraEnv:)`, rohe Ausgabe an den Chat (`rawSink`),
  Eingaben werden gepuffert, bis das Programm läuft.
- `HengeApp.swift`: Chat als Startansicht, übrige Foundry-Bereiche über das Menü.
- Wie bisher: Name, Icon, URL-Schema `claudedev`, Bundle-ID.

## Grenzen

- **Ein Programm pro App-Start** (Foundry). Chat und Terminal schließen sich innerhalb eines Starts aus.
  Für die Anmeldung im Terminal: App neu starten, Terminal öffnen, `/login`, App neu starten.
  Alternativ Schlüssel aus `claude setup-token` in den Einstellungen hinterlegen.
- **Älteren Chat fortsetzen:** vor der ersten Nachricht sofort, danach erst beim nächsten App-Start
  (`--resume` geht nur beim Programmstart).
- Claude-Code-Programmdatei, Toolchain und Claude-Konto sind nicht enthalten.
- iOS kann die App im Hintergrund anhalten. Dann pausiert auch Claude Code.

## Bauen

GitHub Actions: **Actions → Build ClaudeDEV IPA → Run workflow** (manuell, macOS-Runner).
Ergebnis: `ClaudeDEV-0.4.0-unsigned.ipa`. Mit dem eigenen Sideloader signieren,
gleiche Bundle-ID wie 0.3.0, damit Daten erhalten bleiben.

Lokal (macOS):

    git clone https://github.com/Tomba247/Henge.git Foundry
    git -C Foundry checkout 7ab3c5502ed93d11dd6a8534e58d6b7954e82151
    python3 tests/test_overlay.py Foundry
    python3 scripts/apply_overlay.py Foundry

## Tests

- `python3 tests/test_overlay.py <Foundry>` – Overlay gegen den gepinnten Stand, Patch-Anker, Pipe-Modus.
- `swiftc Overlay/ClaudeDEV/CCProtocol.swift tests/main.swift -o t && ./t` – Protokoll: Zeilen,
  Streaming ohne Doppeltext, Werkzeuge, Freigaben, Abbruch, Fehler, Verlauf, Pfadschutz.

Geräteabnahme: [TESTPLAN.md](TESTPLAN.md).
