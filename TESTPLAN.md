# Geräte-Abnahme · 0.6.0

Nach Installation der signierten IPA. Für jede Zeile das tatsächliche Ergebnis notieren.

| Bereich | Test | Erwartung |
|---|---|---|
| Start | App öffnen | Leerer Chat mit Logo und Begrüßung nach Tageszeit, keine Tableiste |
| Einrichtung | Ohne Claude Code / ohne JIT | Karte mit genau einem Knopf („Claude Code hinzufügen“ / „JIT aktivieren“) |
| Erste Nachricht | „Antworte nur mit OK“ | „Claude Code startet …“, danach OK als freier Text, Verbrauchszeile darunter |
| Streaming | Lange Antwort anfordern | Text wächst live, kein doppelter Text am Ende |
| Anmeldung | Ohne Login senden | Karte „Claude Code ist nicht angemeldet“ mit Anleitung |
| Werkzeuge | „Lies README.md im Projekt“ | Karte „README.md lesen“, Haken, aufklappbar mit Inhalt |
| Freigabe | „Lege test.txt mit Hallo an“ | Karte „Darf Claude das?“ mit Diff, nichts passiert vor dem Tippen |
| Ablehnen | Bei einer Freigabe „Ablehnen“ | Claude erhält die Ablehnung, Werkzeugkarte zeigt „abgelehnt“ |
| Immer erlauben | Zweimal dieselbe Aktion | Beim zweiten Mal keine Rückfrage (gilt für die Sitzung) |
| Stopp | Während einer langen Antwort Stopp | „Abgebrochen.“, Eingabe wieder frei, Prozess läuft weiter |
| Modell | Modell auf Haiku, Nachricht senden | Kopfzeile zeigt Haiku, Antwort kommt von Haiku |
| Planen | Plus → Planen-Modus, Aufgabe senden | Plan-Karte mit „Plan umsetzen / Plan ändern“ |
| Bilder | Foto anhängen, „Was siehst du?“ | Vorschau in der Blase, Claude beschreibt das Bild |
| Datei | Textdatei anhängen | Dateichip in der Blase, Claude liest den Pfad |
| Neuer Chat | Stift oben rechts | Leerer Chat; alter Chat steht im Menü unter „Chats“ |
| Verlauf | Alten Chat im Menü antippen | „Nur lesen“, darunter „Diesen Chat fortsetzen“ |
| Fortsetzen | Nach App-Neustart alten Chat fortsetzen, dann senden | Claude kennt den Inhalt |
| Hintergrund | Antwort starten, App verlassen | Mitteilung „Antwort fertig“ (wenn erlaubt und iOS die App laufen lässt) |
| Terminal | Nach Neustart, vor der ersten Nachricht Menü → Terminal | Echtes Claude-Code-Terminal; danach ist der Chat bis zum Neustart gesperrt (mit Hinweis) |
| Prozessende | App während einer Antwort hart beenden, neu öffnen | Hinweis zur letzten Sitzung, sie wird mit der nächsten Nachricht fortgesetzt |
| Hell/Dunkel | Systemdarstellung umschalten | Beide Varianten lesbar, Akzent sparsam |
| Projekt | Vor der ersten Nachricht bei mehreren Projekten einen Ordner wählen | Claude arbeitet in diesem Ordner („Welcher Ordner ist das?“) |
| Fortsetzen nach neuem Projekt | Chat in einem Projekt führen, zweites Projekt anlegen, App neu starten, Chat fortsetzen | Claude kennt den Inhalt |
| Neuer Chat, sofort schreiben | Stift tippen und gleich senden | Stopp-Knopf bleibt, bis die Antwort fertig ist |
| Kosten | Drei kurze Nachrichten senden | Kosten je Antwort, keine wachsende Summe |
| Befehle | „/“ tippen | Liste mit Befehlen; „/context“ zeigt eine Antwort |
| Überschreiben | „Ersetze den Inhalt von test.txt“ | Freigabe zeigt alten Inhalt rot, neuen grün |
| Eigene Antwort | Rückfrage mit eigenem Text beantworten | Claude verwendet den Text |
| HEIC | HEIC-Foto über „Datei hochladen“ | Vorschau, Claude beschreibt das Bild |
| Alles erlauben | „+“ → „Alles erlauben“, dann eine Datei anlegen und einen Befehl ausführen lassen | Keine Freigabekarte; Pläne und Rückfragen erscheinen weiter. Nach dem Ausschalten fragt Claude wieder |
