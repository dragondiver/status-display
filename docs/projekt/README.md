# Projektseite

Statische Seite (`index.html`, `stil.css`, `sprache.js`), zweisprachig DE/EN. Schriften liegen in
`schriften/` (OFL), Bilder in `bilder/`. `docs/.nojekyll` verhindert, dass Jekyll `docs/superpowers`
verarbeitet.

## Ansehen

    cd docs && python3 -m http.server 8000

Dann `http://localhost:8000/projekt/` öffnen. `?lang=en` wählt Englisch.

## Bilder neu erzeugen

Aus dem Repo-Wurzelverzeichnis, mit einem temporären Ausgabeordner:

    swift build -c release
    BIN=$(swift build -c release --show-bin-path)
    OUT=$(mktemp -d)
    $BIN/StatusDisplay preview $OUT/panel.png
    $BIN/StatusDisplay preview-window $OUT/fenster.png 480 110
    $BIN/StatusDisplay preview-window $OUT/fenster-ohne-agenten.png 480 110 --ohne-agenten
    for f in panel fenster fenster-ohne-agenten; do cwebp -lossless -z 9 -metadata none $OUT/$f.png -o docs/projekt/bilder/$f.webp; done

Die Beispieldaten stehen in `sampleState` in `Sources/StatusDisplay/CLI.swift`. Die Bilder zeigen
die deutsche Oberfläche. `akp02-schreibtisch-800.webp` und `-1600.webp` sind das Foto des Geräts,
zugeschnitten, ohne Metadaten. `bilder/dashboard.webp` ist ein Bildschirmfoto von Florian
(06.12.2026), ohne Metadaten, kein CLI-Ergebnis, und lässt sich nicht mit dem Skript neu erzeugen. `akp02-betrieb-800.webp` und `-1600.webp` sind ein Foto des Displays im Betrieb, zugeschnitten, ohne Metadaten. `favicon.svg` ist von Hand gezeichnet.
`bilder/einstellungen-*.webp` (fünf Reiter des Einstellungsfensters) sind Bildschirmfotos (06.12.2026), ohne Metadaten, Token-Anfang abgedeckt, Repo-Liste auf „display“ gefiltert. Sie lassen sich nicht mit dem Skript neu erzeugen.
