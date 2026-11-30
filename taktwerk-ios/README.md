# Taktwerk für iPad (Swift)

Native iPad-App von Taktwerk in SwiftUI mit eigener Audio-Engine. Die Web-Alpha unter `../taktwerk/` (live unter `/taktwerk/play/`) bleibt unverändert und läuft weiter.

## Starten

1. `Taktwerk.xcodeproj` in Xcode öffnen (Xcode 16 oder neuer, iPadOS 17 oder neuer).
2. Für ein echtes iPad: Target „Taktwerk“ → *Signing & Capabilities* → dein Team wählen. Ist die Bundle-ID vergeben, eine eigene eintragen.
3. iPad per Kabel anschließen (beim ersten Mal den Entwicklermodus auf dem iPad einschalten) und auf Run drücken.

Bauen für den Simulator geht auch ohne Xcode-Oberfläche:

```bash
tools/build.sh
```

## Bereiche

- **Home:** Einstieg mit sechs Karten (Taktwerk, Creative Machine, Pad Machine, Sampler, MIDI Machine, Sounds), dazu die Einstellungen: mit Musik aus anderen Apps spielen, im Hintergrund weiterspielen, Bildschirm bleibt an, Hall passt sich dem Stil an, Zurücksetzen.
- **Taktwerk:** das Instrument. Oben links geht es zurück zu Home, neben dem Tempo liegt TAP fürs Tap-Tempo. Die rechte Spalte hat drei Reiter:
  - **Makros:** die sechs Regler wie bisher.
  - **Mixer:** Master, Lautstärke pro Spur (Doppeltipp setzt auf 0 dB), Stumm und Solo.
  - **FX:** Hall, Raumgröße, Dämpfung und Kompressor.
- **Creative Machine:** eigenen Groove bauen (früher „Eigenen Groove bauen“): alle sechs Teile, eigene Reihen mit Sound. Von Home aus führt Zurück wieder nach Home, Speichern startet den Groove im Taktwerk. Im Taktwerk öffnet „+“ sie ebenfalls.
- **Pad Machine:** 16 Pads, die schon beim Berühren anschlagen, auch mit mehreren Fingern. Das Pattern hat einen Takt mit 16 Steps. Play startet es, Rec nimmt auf und setzt jeden Schlag auf das nächste 16tel. Steps lassen sich auch direkt antippen. Dazu kommen Tempo mit TAP, Swing, Metronom und pro Pad Sound, Name, Lautstärke, Stumm und Leeren. „Pads aus Kit füllen“ belegt alle Pads aus einem Kit. Beim ersten Start füllt sie sich aus dem aktuellen Kit. Gespeichert wird in `Documents/padmachine.json`. Es läuft immer nur eine Maschine, Taktwerk oder Pad Machine.
- **Sampler:** Ein Sound auf 25 Tasten (C3 bis C5). C4 spielt ihn in Originalhöhe, jede Taste daneben einen Halbton höher oder tiefer.
  - **Sound laden:** aus den Quellen wählen oder über „Datei laden“ eine eigene Audiodatei holen (WAV, AIFF, MP3, M4A, höchstens 20 s). Die Datei wird nach `Application Support/Sampler/` kopiert.
  - **Regler:** Tonhöhe (±24 Halbtöne), Fein (±100 Cent), Attack, Release, Lautstärke und Hall.
  - **Spielweise:** „Halten“ oder „Ganz abspielen“.
  - **Tastatur:** Oktave verschieben, Pitch-Rad (±2, ±7 oder ±12 Halbtöne), das beim Loslassen zurückspringt.
  - **Wellenform** des geladenen Sounds.
- **MIDI Machine:** das iPad als MIDI-Controller, live wie ein angestecktes Keyboard, zum Beispiel für Logic Pro.
  - **Pads:** 16 Pads mit den Noten C1 bis D#2 (36–51, wie Drum Machine Designer und General MIDI), unten links Kick. Wahlweise jedes Pad auf eigenem Kanal (Pad 1 → Kanal 1), damit in Logic jedes Instrument eine eigene Spur wird.
  - **Tasten:** 25 Tasten, Oktave verschiebbar (Standard C2 bis C4, Logic-Zählung mit 60 = C3), Sustain.
  - **Dazu:** Pitch-Rad (springt zurück), Mod-Rad (CC 1), vier Regler (CC 74, 71, 73, 72), MIDI-Kanal, Anschlag nach Tippstelle oder fest, „Alle Noten aus“.
  - **Verbinden** (`Taktwerk/Audio/MidiLink.swift`): gesendet wird sofort an alle Empfänger. WLAN über die MIDI-Netzwerksitzung (Macs mit eingeschalteter Sitzung erscheinen in der App zum Verbinden), Bluetooth-MIDI über Apples Anbiete-Fenster, per Kabel alles, was am iPad als MIDI-Ziel auftaucht (IDAM, falls der Mac es anbietet), und eine eigene Quelle „Taktwerk“ für andere Apps auf dem iPad.
  - **Auch am iPad hören** (aus als Standard): Pads spielen das aktuelle Kit, Tasten den Sound aus dem Sampler.
- **16 oder 32 Steps:** Taktwerk, Creative Machine und Pad Machine haben die Auswahl „Steps“:
  - **16 · 1 Takt:** wie bisher, der Standard.
  - **32 · 2 Takte:** 16tel über zwei Takte.
  - **32 · 32tel:** ein Takt in 32teln, für schnelle Hat-Wirbel.
  - Die Stile erzeugen in jedem Modus passende Muster. Bei 2 Takten antwortet der zweite Takt auf den ersten, bei 32teln kommen Wirbel und Vorschläge dazu. Beim Umschalten wird umgerechnet, nichts geht verloren.
  - Eigene Grooves merken sich ihren Modus im Feld `steps`. Grooves mit 32 Steps liest die Web-Alpha nur bis Step 16.
- **Sounds:** Quellen verwalten und jeden Sound anhören, nach Instrument, Kit oder Name gefiltert.

## Samples

- Liegen die Higher-Place-Sprites lokal unter `../taktwerk/samples/` (erzeugt mit `../taktwerk/tools/build_sprites.py`), kopiert der Build-Schritt „Samples kopieren“ sie ins App-Bundle. Im Repo liegen sie nicht.
- Ohne sie startet die App mit Synth-Klängen.
- **Eigene Libraries:** Im Bereich Sounds „Quelle hinzufügen“ antippen und einen Ordner mit „Drums“ und „One Shots“ aus der Dateien-App wählen (iPad, iCloud Drive oder USB-Stick). Jede Library wird eine eigene Quelle neben den vorhandenen. Quellen lassen sich an- und abschalten oder entfernen. Steckt derselbe Sound in mehreren Quellen, zählt er nur einmal. Die Zuordnung zu den Instrumenten ist dieselbe wie im Web.
- Gespeichert wird unter `Application Support/Libraries/<id>/`, die Liste der Quellen in `sources.json`. Ein Import aus der ersten Fassung wird beim Start automatisch zur ersten Quelle.

## Aufbau

| Datei | Inhalt |
| --- | --- |
| `Taktwerk/Model/Data.swift` | Stile, Teile, Übergangstabelle, Makros (1:1 aus der Web-Fassung) |
| `Taktwerk/Model/Generator.swift` | Teile erzeugen, euklidische Rhythmen, Format eigener Grooves |
| `Taktwerk/Model/Taktwerk.swift` | Zustand, Arrangement-Kette, Sequencer, alle Aktionen, Groove-Editor |
| `Taktwerk/Audio/AudioCore.swift` | AVAudioEngine mit eigenem Render-Callback, sample-genaues Einplanen, Choke-Gruppen, Hall-Bus, Master, Kompressor (Stereo) |
| `Taktwerk/Audio/DSP.swift` | Hüllkurven nach Web-Audio-Art, Biquad, Oszillatoren, Sample-Stimme, Hall (Freeverb) |
| `Taktwerk/Audio/Voices.swift` | Die zwölf Synth-Klänge |
| `Taktwerk/Audio/Library.swift` | Sprites laden, Sound-Quellen, Import aus Ordner, Zuordnung, Gerätespeicher |
| `Taktwerk/Model/PadMachine.swift` | Pad Machine: Pads, Pattern, eigener Sequencer, Aufnahme, Speicher |
| `Taktwerk/UI/PadMachineView.swift` | Pad-Machine-Bildschirm |
| `Taktwerk/Model/Sampler.swift`, `Taktwerk/UI/SamplerView.swift` | Sampler: Sound laden, Tonhöhe, Tastatur, Pitch-Rad |
| `Taktwerk/Model/MidiMachine.swift`, `Taktwerk/UI/MidiMachineView.swift`, `Taktwerk/Audio/MidiLink.swift` | MIDI Machine: Controller-Oberfläche, CoreMIDI-Ausgang, WLAN- und Bluetooth-Verbindung |
| `Taktwerk/UI/HomeView.swift` | Startbildschirm und Einstellungen |
| `Taktwerk/UI/MainView.swift` | Navigation, Taktwerk-Bildschirm, Mixer, FX |
| `Taktwerk/UI/SoundsView.swift` | Quellen und Sound-Browser |
| `Taktwerk/UI/EditorView.swift`, `Theme.swift` | Creative Machine (Groove-Editor), gemeinsame Bausteine |

## Unterschiede zur Web-Fassung

- Spielt auch bei stummgeschaltetem iPad und im Hintergrund weiter, auch zusammen mit Musik aus anderen Apps.
- Der Import liest einen Ordner direkt, eine Zip-Datei ist nicht nötig.
- Eigene Grooves liegen in `Documents/grooves.json`, im selben Format wie im Web.
- Die Pegelanzeige ist eine kleine Spektralanzeige wie der Analyser im Web.

## Zum Testen (nur Debug-Builds)

Start-Argumente: `-play`, `-pads`, `-sampler`, `-midi` oder `-sounds` (Bereich öffnen), `-midiKeys` (MIDI Machine mit Tasten), `-samplerDemo` (Sampler mit Akkord und gedrückten Tasten, ohne Ton), `-autoplay` (Taktwerk spielt), `-padplay` (Pad Machine spielt), `-editor` (Editor mit neuer Reihe), `-creative` (Creative Machine wie von Home), `-steps s16|bars2|fine` (Step-Modus für Taktwerk und Pad Machine), `-mixer` oder `-fx` (Reiter rechts), `-importPath <Ordner>` (fügt eine Quelle hinzu, im Simulator auch von einem Mac-Pfad).
