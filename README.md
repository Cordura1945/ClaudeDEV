# ClaudeDEV · 0.3.0 – Entwicklungsstand

Eigenständige native iPhone-Oberfläche für Claude Code, auf Basis von Foundry 0.4.0.
Nicht offiziell mit Anthropic verbunden. Foundry, Henge und deren Abhängigkeiten
behalten ihre jeweiligen Lizenzen und Urheberhinweise. Die App hat einen eigenen
Namen, ein eigenes Icon und die Bundle-ID `com.claudedev.studio`.

Das IPA-Artefakt entsteht im GitHub-Actions-Build. Der Gerätetest von 0.3.0 steht aus.
Beim Update die bestehende Installation behalten und die gleiche App-ID und Signieridentität verwenden.

## Funktionsstand

- Neue SwiftUI-Oberfläche basierend auf dem eigenen Claudia-Design des
  Auftraggebers: warme Hell-/Dunkelfarben, seitliches Menü mit echtem Verlauf,
  freie Chat-Antworten, kompakter Composer und einklappbare Werkzeugaktivität.
  Die bestehende Runtime, JIT, Toolchain und Terminal-Schnittstelle bleiben unverändert.
- Echter Foundry-Claude-Code-Prozess, unverändert in seiner grundlegenden
  JIT-/Translator-Architektur. Kein API-Ersatz, keine emulierten Antworten.
- Chatansicht aus lokalem Claude-JSONL-Verlauf, Markdown-Text, kopierbare
  syntaxgefärbte Codeblöcke, Werkzeug- und Ergebniszeilen;
  Archiv, Lesen älterer Sitzungen und `--resume`.
- Bei normaler Konfiguration startet Claude Code beim ersten Tippen. So bleibt
  der separate Build-Modus bis zur ersten Chatnutzung verfügbar. Der Sendepfeil
  öffnet nie das Terminal. Erst den leeren Editor prüfen, nach Einfügen die
  Anzeige vergleichen, dann einmal Return. Der Entwurf bleibt bis zur passenden
  Rückmeldung per Hook oder neuem Verlaufseintrag erhalten. Keine Wiederholung.
- Modellwahl und echte CLI-Rückfragen im Dialog der Chatansicht. Die Auswahl
  trifft der Nutzer. Menü für neue Chats, Fortsetzen im Verlauf. Login und nicht
  unterstützte Dialoge bleiben über das Terminal im Menü erreichbar.
- Native Dateiauswahl und Fotoauswahl mit lokal gespeicherten Anhängen;
  Pfade werden erst mit der ausdrücklich gesendeten Nachricht übergeben.
  Bis zu 10 Dateien pro Auswahl, 50 MB pro Datei; 6 Bilder, komprimiert.
- Projektordner, Dateiübersicht, Syntaxhervorhebung, Zeilennummern,
  Auto-Einrückung, Suche/Ersetzen, Programmier-Tastatur, Diff und manuelles
  Speichern. Keine Überschreibung externer Änderungen. Editor und getrennte
  Build-Aufträge sind bei parallelen Aufgaben entsprechend eingeschränkt.
- GitHub-Connector mit Keychain; nativer Repository-Import über die
  vorhandene Foundry-Schnittstelle. Push/PR über CLI-Werkzeuge, nach Freigabe.
- Eigenes Build-Center mit tatsächlichen Tool-Ergebnissen, Testbefehl,
  Status, Ausgabe und Teilen; vorhandene Foundry-VM-, Installations- und
  API-Chat-Funktionen bleiben erreichbar.
- Lokale iOS-Benachrichtigungen anhand realer Hooks (Antwortende,
  Freigabe-/Eingabebedarf und Prozessende) und nativer Build-/Import-Ergebnisse.
  Generische Texte ohne Prompts oder Geheimnisse in den Mitteilungen.
- Sitzungs-Checkpoint, limitierte iOS-Hintergrundzeit, Wiederaufnahmeversuch
  über Claude Code; bestehender optionaler Foundry-KeepAlive bleibt erhalten.

## Wichtig: Grenzen des ersten Stands

- Claude-Code-Binary und kompatible Toolchain inklusive Apple-SDK sind nicht
  enthalten. Es wird kein Claude-Abo, Token oder Zugang mitgeliefert.
- Die native Chatansicht nutzt die von der installierten CLI unterstützten
  HTTP-Hooks und deren JSONL-Dateien; Versionskompatibilität muss auf dem iPhone
  geprüft werden. Keine tokenweise Streaming-Garantie. Wenn die CLI die Hooks
  nicht unterstützt, bleibt das echte Terminal nutzbar.
- Foundry nutzt pro App-Prozess nur ein ausführbares Terminal-Programm.
  Zum Wechseln/Neustarten nach Programmende: ClaudeDEV vollständig schließen
  und neu öffnen. Für ein neues Gespräch im Menü „Neuer Chat“ wählen.
- Startargumente werden wie in Foundry nach Leerzeichen getrennt. Eigene
  `--settings` verhindern die automatische Hook-Konfiguration; gespeicherte
  Claude-Einstellungen werden nicht überschrieben.
- Antwortende bedeutet nicht automatisch erfolgreicher Build. Nur der
  tatsächlich zurückgemeldete native Tool-Status gilt als Build-Ergebnis.
- iOS kann suspendieren oder den Prozess beenden (RAM, Akku, Temperatur).
  Danach kann kein lokaler Hook oder Compiler weiterlaufen. Die App meldet
  Unterbrechungen beim Neustart; sie startet alte Befehle nicht automatisch.
- APNs-Fern-Push, Live Activity, Remote-Runner mit dauerhaft laufender
  Shell, App-Intents, vollständige Git-Review-Oberfläche und die genaue
  iPhone-Performance sind **noch nicht implementiert bzw. getestet**.
  Die vorhandenen VM-/JIT-/API-Einstellungen sind bewusst als Runtime-Fallback
  erhalten und noch nicht vollständig neu gestaltet.
- Eigene Bundle-ID und URL-Scheme sollen Foundry daneben erhalten. Ob das mit
  deinem Sideloading-Zertifikat, deiner iOS-Version, StikDebug und LocalDevVPN
  funktioniert, muss die Geräteprüfung zeigen.

## Repository und IPA-Build – auch nur mit iPhone

Dieses Paket ist ein eigenständiges, kleines Overlay-Repository. Es pinnt
Foundry auf Commit `7ab3c5502ed93d11dd6a8534e58d6b7954e82151` und prüft
die Hashes aller direkt geänderten Upstream-Dateien. Der Build-Workflow holt
den vollständigen GPL-Upstream beim Build aus GitHub; er enthält keinen
riesigen, unvollständigen Engine-Ordner.

1. Private, neue GitHub-Repo namens **ClaudeDEV** anlegen. Nicht die bestehende
   Foundry-Repo oder Claudia überschreiben. GitHub App-Zugriff erlauben.
2. Alle Dateien dieses Pakets einschließlich **.github** hochladen/committen.
3. Unter **Actions → Check source overlay** wird der leichte Integrationscheck
   auf Ubuntu ausgeführt.
4. **Actions → Build ClaudeDEV IPA → Run workflow** manuell starten, nachdem
   der Actions-Minutenverbrauch geklärt ist. Der Workflow ist bewusst manuell:
   private macOS-Minuten können das Freikontingent aufbrauchen oder Kosten
   verursachen. Die Runner-Bezeichnung `xcode-27` ist aus dem gepinnten
   Foundry-Rezept übernommen; bei Nichtverfügbarkeit entsprechend anpassen.
5. Der Workflow läuft Swift-Tests, kompiliert Foundry + Overlay und stellt bei
   Erfolg das Artefakt **ClaudeDEV-0.3.0-unsigned.ipa** im ZIP bereit.
   Bei einem Fehler gibt es keinen scheinbar erfolgreichen alten Build;
   die Build-Protokolle werden separat als Artefakt abgelegt.
6. Erst bei wirklich erfolgreichem Build: IPA in Dateien entpacken und mit
   dem eigenen, passenden Sideloader signieren. Foundry installiert lassen.

## Lokal mit macOS (optional)

    git clone https://github.com/Tomba247/Henge.git Foundry
    git -C Foundry checkout 7ab3c5502ed93d11dd6a8534e58d6b7954e82151
    python3 tests/test_overlay.py Foundry
    python3 scripts/apply_overlay.py Foundry

Danach den Build-Schritten aus .github/workflows/build-ipa.yml folgen.
Das Skript verweigert geänderte Checkouts und eine zweite Anwendung.
Es ändert ausschließlich den ausdrücklich angegebenen, frischen Checkout.

## Erstes Setup auf iPhone (nach erfolgreichem Build)

1. ClaudeDEV öffnen. JIT mit deiner vorhandenen kompatiblen Methode aktivieren.
2. Die eigene, **kompatible macOS-arm64 Claude-Code-Programmdatei** in
   Dateien → ClaudeDEV → Mac Apps kopieren oder unter Einrichtung importieren.
   Keine fremde ausführbare Datei aus unbekannten Quellen verwenden.
3. Die kompatible Toolchain in Dateien → ClaudeDEV → Projects → Toolchain
   bereitstellen. Die Shell-Prüfung in Einrichtung bestätigt nur bin/sh.
4. In das Chatfeld tippen. Bei Bedarf über das Menü das Terminal zur
   Anmeldung öffnen. Die rote Taste blendet es wieder aus.
5. „Antworte nur mit OK“ senden. Bei offenen Menüs, fehlenden Rückmeldungen
   oder unbekanntem CLI-Layout die Sitzung prüfen. Die Anzeigeerkennung wertet
   die lokalen Terminalzeilen aus und kann je nach CLI-Version abweichen.
6. Optional Mitteilungen in Einrichtung erlauben. Einen kleinen Testauftrag
   senden und App wechseln, um reale Hintergrundereignisse zu prüfen.

## Tests

- Lokal bestanden: Python-Integrationstest (2 Fälle) auf den exakt
  geprüften Upstream-Dateien; Patch-Anker, Bundle-Metadaten, Session-Route,
  Authentifizierungsreihenfolge, URL-Schema, Icon, Refusal bei verändertem
  Upstream und Quelle unverändert.
- CI enthält Swift-Tests für JSONL-Parsing, Filterung interner Inhalte,
  Duplikate, Pfad-/Symlink-Einschränkung und Diff sowie Prompt- und Bestätigungstests.
- Am Gerät zu prüfen: Signatur/IPA-Installation, JIT,
  Login, lokale Hook-Zustellung, Bild-/Dateiimport, Build, Resume und
  iPhone-Hintergrund/Lifetime.

Siehe [TESTPLAN.md](TESTPLAN.md) für die konkrete Geräte-Abnahme.
