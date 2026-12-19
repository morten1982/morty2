# Morty 2.5

**Mortens Terminaleditor mit UTF-8-Unterstützung** · 19. Dezember 2026

Diese Fassung baut auf dem GitHub-Stand `803f1e9` und der zuvor korrigierten
Version auf. Sie enthält den vollständigen Quellcode des Editors, eine
mitgelieferte Lua-Laufzeit und automatisierte Tests.

## Start unter Linux x86-64

Das ZIP vollständig entpacken und im entpackten Ordner `morty-2.5`
ein Terminal öffnen.

```bash
./start-morty
```

Eine Datei öffnen:

```bash
./start-morty "./Grüße.txt"
```

Falls ein Entpacker die Ausführungsrechte entfernt hat:

```bash
chmod +x start-morty bin/lua
```

Voraussetzungen sind ein UTF-8-fähiges Terminal, eine geeignete Schrift,
GNU coreutils, glibc ab 2.38 und die Systembibliothek `libunistring.so.5`.
Falls die Bibliothek fehlt, kann sie auf Debian und Ubuntu über
`sudo apt install libunistring5` installiert werden.
Die Tests dieser Version liefen auf Debian 13 x86-64.

## Weiterhin enthalten: die Funktionen der Version 2.0

- **UTF-8-Eingabe und -Darstellung:** ä, ö, ü, ß, é, kyrillische Schrift,
  CJK-Zeichen und Emoji können geschrieben, geöffnet und gespeichert werden.
- **Grapheme:** Der Cursor und die Löschfunktionen berücksichtigen sichtbare
  Zeichengruppen. Ein zusammengesetztes é oder 👩‍💻 wird als Einheit behandelt.
  Breite Zeichen wie 世 belegen zwei Terminalspalten.
- **Unicode-Dateinamen:** Speicherdialog, Dateibrowser, Titelleiste und Tabs
  schneiden keine UTF-8-Zeichen auseinander.
- **Syntaxhervorhebung:** Die bestehenden Sprachen bleiben erhalten.
  ANSI-Farbsequenzen bleiben außerhalb der UTF-8-Zeichen.
- **Einfügen aus der Terminal-Zwischenablage:** Unterstützt das Terminal
  Bracketed Paste, wird mehrzeiliger Text als ein Bearbeitungsschritt
  eingefügt und kann gemeinsam rückgängig gemacht werden.
- **Dateisicherheit:** Die bisherigen Korrekturen für atomisches Speichern,
  Tabwechsel, Rückgängig/Wiederholen, Fenstergrößenänderungen und
  symbolische Links sind weiterhin enthalten.

## Tastenkürzel

| Taste | Funktion |
| --- | --- |
| Strg+F | Text suchen |
| F3 / Umschalt+F3 | Nächster / vorheriger Treffer |
| Strg+R | Suchen und Ersetzen |
| Strg+O | Datei öffnen |
| Strg+N | Neuer Tab |
| Strg+S | Speichern |
| Strg+Q | Tab schließen; bei Änderungen Rückfrage |
| Strg+Z / Strg+Y | Rückgängig / Wiederholen |
| Strg+C / Strg+X / Strg+V | Markierte Zeilen kopieren / ausschneiden / einfügen |
| Strg+H | Hilfe |
| F5 / F8 | Vertrauenswürdige Programme und Compilerbefehle starten |
| F7 | Sprache für Syntaxhervorhebung wählen |


## Neu in Version 2.5: Suchen und Ersetzen

| Taste | Funktion |
| --- | --- |
| Strg+F | Suchbegriff eingeben, mit Enter bestätigen |
| F3 | Zum nächsten Treffer springen |
| Umschalt+F3 | Zum vorherigen Treffer springen |
| Strg+R | Suchbegriff und Ersatztext eingeben, jeweils Enter |
| Enter (Ersetzen) | Aktuellen Treffer ersetzen und zum nächsten springen |
| Strg+A (Ersetzen) | Alle ursprünglichen, nicht überlappenden Treffer ersetzen |
| Strg+C | Suchdialog abbrechen oder Ersetzen beenden |
| Strg+U (Eingabe) | Eingabefeld leeren |

Gelbe Markierung = Treffer; türkise Markierung = aktueller Treffer.
Die Statuszeile zeigt die Nummer und Gesamtzahl, z. B. „Find 2/5“,
oder „No matches“. Steht der Cursor nicht genau am Trefferanfang,
erscheint ein Strich anstelle der Nummer. Am Dokumentende wird
die Suche am anderen Ende fortgesetzt. Jeder Tab merkt sich seinen
Suchbegriff. Strg+F und sofort Enter löschen den Suchbegriff und
die Markierungen.

Ein leerer Ersatztext löscht die Treffer. Alle Ersetzungen in einem
Durchgang lassen sich gemeinsam mit Strg+Z rückgängig machen und mit
Strg+Y wiederholen. Die Datei wird erst mit Strg+S gespeichert.
Die reine Suche verändert die Datei nicht. Tabulatoren, nicht ersetzte
Originalbytes und Zeilenenden bleiben erhalten.

Die Suche unterscheidet Groß- und Kleinschreibung und arbeitet
mit wörtlichem Text innerhalb einzelner Zeilen (keine regulären
Ausdrücke, keine zeilenübergreifenden Suchbegriffe).
In der Unicode-Fassung werden nur vollständige Grapheme gefunden;
auch Emoji und kombinierte Zeichen können nicht versehentlich geteilt werden.
Unterschiedlich kodierte, gleich aussehende Zeichen werden nicht gleichgesetzt.

## Grenzen

Morty ist ein Terminaleditor. Die Position und Darstellung von Emoji,
kombinierenden Zeichen und Schriftligaturen hängen teilweise von der
Terminalimplementierung und den installierten Schriften ab.
Morty verwendet die übliche schmale Darstellung mehrdeutiger Unicode-Zeichen
und zwei Spalten für Emoji. Bidirektionales Layout, beispielsweise für
arabische und hebräische Schrift, wird nicht vom Editor selbst berechnet.
Die optionale GTK2-Oberfläche wurde nicht getestet.

Ungültige UTF-8-Bytes und Terminalsteuerzeichen werden zur sicheren Anzeige
durch Ersatzzeichen dargestellt. Die zugrunde liegenden Bytes bleiben
erhalten, wenn der Inhalt nicht bearbeitet wird. Tabulatoren werden als
Leerraum dargestellt und nur bei einer Bearbeitung innerhalb eines
Tabulators durch Leerzeichen ersetzt.

## Tests

```bash
PATH="$PWD/bin:$PATH" LUA="$PWD/bin/lua" python3 tests/terminal.py
./bin/lua tests/unicode.lua
```

Die Tests laufen mit temporären Dateien und benötigen Python ab 3.11.
Der C-Compiler-Test benötigt GCC. Alle 78 Terminaltests und 445 Unicode-
und Rendering-Prüfungen bestanden auf dem Testsystem.

## Quellcode und Abhängigkeiten

`morty.lua` bildet den Editor. `modules/unicode.lua` und
`c_src/unicode_native.c` trennen UTF-8-Bytes, Grapheme und Terminalspalten.
Die Unicode-Bibliothek GNU libunistring wird dynamisch vom System geladen.
Ein Quellcode-Build ist in der README beschrieben.

Die MIT-Lizenz von Morten steht in `LICENSE`. Die Lizenztexte für die
mitgelieferte Lua-Laufzeit und LuaFileSystem stehen unter `docs/licenses/`.
