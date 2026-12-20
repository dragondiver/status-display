import Foundation

// Systemschalter wie `-AppleLanguages "(en)"` (nur für diesen Prozess, siehe README) gehören nicht
// zum Unterbefehl: Cocoa liest sie selbst aus `CommandLine.arguments`, hier fallen sie weg.
var arguments: [String] = []
var rest = CommandLine.arguments.dropFirst()[...]
while let argument = rest.popFirst() {
    if argument == "-AppleLanguages" || argument == "-AppleLocale" { _ = rest.popFirst(); continue }
    arguments.append(argument)
}
switch arguments.first {
case "version":
    print("status-display 1.0")
    exit(0)
case "display-test":
    exit(CLI.displayTest())
case "preview":
    exit(CLI.preview(arguments.dropFirst().first))
case "preview-window":
    exit(CLI.previewWindow(Array(arguments.dropFirst())))
case "hook":
    exit(CLI.hook(arguments.dropFirst().first))
default:
    // Nur beim eigentlichen App-Start prüfen (status-display#27), nicht bei den Unterbefehlen
    // oben – die sollen parallel zu einer laufenden App funktionieren.
    CLI.enforceSingleInstance()
    StatusDisplayApp.main()
}
