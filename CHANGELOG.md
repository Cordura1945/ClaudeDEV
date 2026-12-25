# Änderungen

## 0.6.1

- Behoben: Wurde ein Swift-Programm neu gebaut und im selben App-Start noch einmal ausgeführt, konnte es die ganze App abstürzen lassen
- Der Absturzbericht nennt das Programm, das die App mitgerissen hat, und enthält keine ausgeführten Befehle mehr

## 0.6.0

- Opus 5.6 ist das voreingestellte Modell
- Behoben: Dachte Claude länger als 45 Sekunden nach, konnte iOS die App im Hintergrund mitten in der Arbeit schließen
- Schließt iOS die wartende App im Hintergrund, ist der letzte Chat beim nächsten Öffnen wieder da
- Nach einem Absturz sagt die App, woran es lag, und bietet einen Bericht zum Teilen an (ohne Schlüssel)
- „Alles erlauben“: Claude arbeitet ohne Freigaben durch, auch in neuen Chats. Einschalten über „+“, die Einstellungen oder „Nie mehr fragen“ auf einer Freigabekarte. Anfangs ausgeschaltet.

## 0.5.1

- Behoben: In Tabellen mit längerem Text überlappten die Zeilen
- Freigabezeile „Immer erlaubt“ passt in eine Zeile
- Die Meldung zur fehlenden Toolchain nennt den richtigen Ordner

## 0.5.0

**Neu**
- Neues App-Icon; dasselbe Zeichen bewegt sich in der App statt eines Ladekreises
- Ruhigerer Startbildschirm, dort lässt sich der Projektordner für Claude wählen
- Slash-Befehle: `/` zeigt, was Claude Code anbietet, auch eigene Skills
- Plan mit einem Tipp umsetzen, ohne Rückfrage bei jeder Dateiänderung
- Rückfragen mit eigenem Text beantworten
- Chats als Markdown teilen und löschen
- Kontextfüllung je Antwort, Hinweis vor dem Nutzungslimit
- Freigaben zeigen, was beim Überschreiben einer Datei verloren geht
- Der Entwurf bleibt erhalten, wenn die App geschlossen wird

**Behoben**
- Kosten je Antwort zeigten die Summe der ganzen Sitzung
- Eine Nachricht direkt nach „Neuer Chat“ galt zu früh als fertig, der Stopp-Knopf verschwand
- Anfragen, die die App nicht kennt, ließen Claude Code endlos warten
- Alte Chats ließen sich nicht fortsetzen, wenn inzwischen ein Projekt dazugekommen war
- Ein nicht mehr vorhandener Chat ließ jeden weiteren Start scheitern
- Beendet iOS die App während einer Antwort, geht der Chat jetzt beim nächsten Start weiter
- Stopp beantwortete nur eine von mehreren offenen Freigaben
- Chats, die mit einem Bild begannen, fehlten im Verlauf; Projektnamen mit Bindestrich waren abgeschnitten
- Bilder über 3,75 MB und HEIC-Dateien wurden abgelehnt oder nicht als Bild gesendet
- Neue Dateien zeigten eine gelöschte Zeile („−1“)
- „Permission denied“ in einer Befehlsausgabe sah aus wie eine Ablehnung durch dich
- Zusammenfassungen und Skill-Texte erschienen als eigene Nachricht
- Code: Links in Zeichenketten waren als Kommentar gefärbt; verschachtelte Codeblöcke endeten zu früh
- Nach dem Modellwechsel stand oben noch das alte Modell

**Entwicklung**
- Mehr Logiktests, Selbsttest der App im Simulator, Screenshots aus GitHub Actions

## 0.4.0

- Chat über den `stream-json`-Modus von Claude Code statt über ein ausgelesenes Terminal
- Live-Text, Werkzeugkarten, Freigaben, Planen-Modus, Verlauf, Mitteilungen
