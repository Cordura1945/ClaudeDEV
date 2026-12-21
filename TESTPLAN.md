# Geräte-Abnahme · 0.3.0

Erst nach erfolgreichem Xcode-Build und Installation durchführen.
Jede Zeile muss mit dem tatsächlich beobachteten Ergebnis dokumentiert werden.

| Bereich | Test | Erwartung |
|---|---|---|
| Oberfläche | Helles und dunkles Design, Seitenmenü, Chat, Tastatur, lange Antwort, Suche | Warme Claudia-Farben; keine untere Tableiste; freie Antworten; keine abgeschnittenen Bedienelemente |
| Navigation | Projekte, Einrichtung, API-Chat, VM und Installation aus Menü öffnen; zurück zum Chat | Aktive Sitzung bleibt erhalten; alle bisherigen Werkzeuge erreichbar |
| Update | Bestehende ClaudeDEV 0.2.0 mit gleicher Signatur und Bundle-ID aktualisieren | Importierte Programme, Toolchain und Projekte bleiben vorhanden |
| Installation | Original Foundry installiert lassen, ClaudeDEV signieren/installieren | Zwei getrennte Apps; Daten von Foundry bleiben unverändert |
| JIT | JIT aktivieren, Log prüfen, wiederholen nach Neustart | Original-Runtime meldet funktionierenden JIT-Selbsttest; keine Crash-Schleife |
| CLI | Eigene kompatible Claude-Code-Datei importieren | Wird als ausführbar erkannt, Start zeigt echte CLI |
| Anmeldung | Im Terminal anmelden und Konto/Modell prüfen | Account funktioniert; kein Ersatz durch API-Anbieter |
| Hooks | Im Chat tippen und zwei kurze Nachrichten nacheinander senden | Echte User-/Assistant-JSONL-Einträge; Stop ändert Status |
| Berechtigungen | Eine absichtlich freigabepflichtige, harmlose Testaktion anfordern | Chat pausiert und zeigt die echte Rückfrage. Auswahl nur mit ausdrücklicher Bestätigung |
| Bilder/Dateien | Test-PNG, Textdatei und Bild aus Fotos auswählen | Pfade sichtbar; erst beim Senden an CLI übergeben |
| Archiv | App schließen, neu öffnen; letzte Sitzung lesen und fortsetzen | Vorherige Texte sichtbar; keine automatisch wiederholten Befehle |
| Editor | Test-Swift-Datei öffnen, ändern, Diff, sichern; andere App schreibt Datei | Konflikt verhindert Überschreiben; eigene Änderungen bleiben zum Kopieren |
| GitHub | Öffentliches kleines Testrepo importieren, vorhandenen Zielordner erneut wählen | Import funktioniert; vorhandener Ordner wird nicht überschrieben |
| Build | Minimalprojekt mit kompatibler Toolchain bauen, absichtlichen Fehler einfügen | Tatsächlicher Erfolg/Fehler; keine veraltete IPA als Erfolg |
| Hintergrund | Einen Antwortdurchlauf starten, zu anderer App wechseln | Solange Prozess aktiv: Abschlussmeldung; kein Versprechen bei iOS-Suspension |
| Prozessende | App während Testlauf komplett beenden | Beim Neustart Unterbrechung sichtbar; kein automatischer erneuter Auftrag |
| Datenschutz | Benachrichtigung ansehen, fremden Transcript-Pfad simulieren | Keine privaten Prompts in Meldungen, keine Lesefreigabe außerhalb des Transcript-Ordners |

## Regressionen der Chatansicht

- Eingabe 463737, sofort danach Hallo. Jede Nachricht genau einmal. Kein Terminalwechsel und kein manuelles Freigeben.
- Sitzungssuche mit /resume öffnen und in den Chat zurückkehren. Die Eingabe muss gesperrt bleiben, bis die Suche geschlossen wird.
- Im Terminal einen Text stehen lassen. Die nächste Nachricht darf sich nicht anhängen.
- Nach dem Einfügen die App wechseln. Keine spätere automatische Wiederholung. Bei unklarer Rückmeldung den Entwurf erhalten.
- Über Modell die tatsächliche Modellauswahl anzeigen. Navigation mit Pfeilen, Auswahl und Abbrechen kontrollieren.
- Neuen Chat starten, über Verlauf eine andere Sitzung fortsetzen und die tatsächliche Sitzungs-ID kontrollieren.
- Bild und mehrzeilige Nachricht testen. Bei fehlender Bestätigung keine Erfolgsmeldung.

## Nächste Ausbaustufe

Echter Remote-Runner ist separat zu entwerfen: dauerhaft laufender Host,
Authentifizierung pro Gerät, verschlüsselte Verbindungen, eng begrenzte
Projektzugriffe, Job-IDs, Abbruch, keine Doppel-Ausführung, APNs-Berechtigung
und Service-Schlüssel. Kein Server und keine Kosten ohne ausdrückliche
Freigabe. Live Activities sollen nur tatsächliche Aufträge anzeigen.
