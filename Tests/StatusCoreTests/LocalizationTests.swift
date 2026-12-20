import XCTest
@testable import StatusCore

/// Prüft die Übersetzung der Oberfläche (status-display#79): Jeder Text im Code braucht einen Eintrag in
/// `Resources/en.lproj/Localizable.strings` mit denselben Platzhaltern, und die Datei darf keine
/// Einträge ohne Text im Code haben. Die Schlüssel kommen aus den Quelltexten, ohne Xcode.
final class LocalizationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: Extraktion

    struct Found: Equatable { var file: String; var line: Int; var text: String }
    struct Problem: Equatable { var file: String; var line: Int; var message: String }

    /// SwiftUI-Aufrufe, deren erstes Argument ein Schlüssel ist, wenn es ein einzelnes Literal ist.
    static let swiftUINames = ["Text", "Button", "Section", "Toggle", "Label", "Picker", "TextField", "SecureField",
                               "Link", "Menu", "LabeledContent", "DisclosureGroup", "GroupBox", "Stepper",
                               "ContentUnavailableView", ".help", ".accessibilityLabel", ".accessibilityHint",
                               ".accessibilityValue", ".navigationTitle", ".confirmationDialog", ".alert", ".badge",
                               "label", "row", "jiraLabel"]
    /// AppKit schlägt nichts nach: jedes Literal darin muss durch `L10n.t` laufen.
    static let appKitAssignments = [".title", ".messageText", ".informativeText", ".toolTip", ".stringValue",
                                    ".placeholderString"]
    static let appKitCalls = ["NSMenuItem", "addButton"]

    private static let hint = "Literal wird nicht nachgeschlagen (Ternary, Verkettung oder AppKit): L10n.t(\"…\") bzw. L10n.f nehmen"

    /// Liest `source` ganz (nicht zeilenweise) und liefert die Schlüssel, die die Oberfläche nachschlägt,
    /// und alles, was nie nachgeschlagen würde. Kommentare fallen weg. `isUI` schaltet die SwiftUI- und
    /// AppKit-Regeln ein; `L10n.t/f` zählt überall.
    static func extract(from source: String, file: String, isUI: Bool) -> (keys: [Found], problems: [Problem]) {
        let chars = Array(maskComments(source))
        var keys: [Found] = [], problems: [Problem] = []
        func line(_ index: Int) -> Int { chars[..<index].reduce(1) { $1 == "\n" ? $0 + 1 : $0 } }

        func record(_ literal: String, at index: Int) {
            if literal.contains("\\(") {
                problems.append(Problem(file: file, line: line(index), message:
                    "Literal mit Interpolation „\(literal)“ wird als Schlüssel nachgeschlagen: L10n.f(\"… %@ …\", wert) oder Text(verbatim:) nehmen"))
            } else if literal.rangeOfCharacter(from: .letters) != nil {
                keys.append(Found(file: file, line: line(index), text: literal))
            }
        }
        /// Bare Literale auf oberster Ebene des Ausdrucks, ohne `L10n.t/f(…)` und ohne verschachtelte Aufrufe.
        func topLevelLiterals(_ range: Range<Int>) -> [(String, Int)] {
            var result: [(String, Int)] = []
            var i = range.lowerBound
            while i < range.upperBound {
                let c = chars[i]
                if c == "\"" {
                    let end = stringEnd(chars, i)
                    result.append((String(chars[(i + 1)..<(end - 1)]), i)); i = end; continue
                }
                if c == "(" || c == "[" || c == "{" { i = closing(chars, i) + 1; continue }
                if hasPrefix(chars, i, "L10n.") && !isIdentifier(chars, i - 1) { i += 5; continue }
                i += 1
            }
            return result
        }
        func checkFirstArgument(openParen: Int, isKeyCall: Bool, stripLabel: String?) {
            let close = closing(chars, openParen)
            var start = openParen + 1
            var end = firstArgumentEnd(chars, start, close)
            while start < end, chars[start].isWhitespace { start += 1 }
            if let label = stripLabel, hasPrefix(chars, start, label) {
                start += label.count
                while start < end, chars[start].isWhitespace { start += 1 }
            }
            if hasPrefix(chars, start, "verbatim:") { return }
            while end > start, chars[end - 1].isWhitespace { end -= 1 }
            guard start < end else { return }
            let literals = topLevelLiterals(start..<end)
            // Symbole wie „–“ oder „…“ und reine Platzhalter („\\(x) #\\(y)“) brauchen keine Übersetzung.
            guard literals.contains(where: { hasLetters($0.0) }) else { return }
            if isKeyCall, literals.count == 1, chars[start] == "\"", stringEnd(chars, start) == end {
                record(literals[0].0, at: literals[0].1)
            } else {
                problems.append(Problem(file: file, line: line(start), message: hint))
            }
        }

        func checkAppKit(open: Int) {
            let close = closing(chars, open)
            let end = firstArgumentEnd(chars, open + 1, close)
            var start = open + 1
            if hasPrefix(chars, start, "title:") { start += 6 } else if hasPrefix(chars, start, "withTitle:") { start += 10 }
            if topLevelLiterals(start..<end).contains(where: { hasLetters($0.0) }) {
                problems.append(Problem(file: file, line: line(open), message: hint))
            }
        }

        var i = 0
        while i < chars.count {
            // L10n.t( / L10n.f(
            if hasPrefix(chars, i, "L10n."), !isIdentifier(chars, i - 1),
               i + 6 < chars.count, chars[i + 6] == "(", chars[i + 5] == "t" || chars[i + 5] == "f" {
                var j = i + 7
                while j < chars.count, chars[j].isWhitespace { j += 1 }
                if j < chars.count, chars[j] == "\"" {
                    let end = stringEnd(chars, j)
                    record(String(chars[(j + 1)..<(end - 1)]), at: j)
                } else {
                    // `L10n.t(flag ? "A" : "B")` oder Variable: Literale darin sind kein Schlüssel.
                    checkFirstArgument(openParen: i + 6, isKeyCall: false, stripLabel: nil)
                }
                i += 7; continue
            }
            if isUI {
                var matched = false
                for name in swiftUINames where hasPrefix(chars, i, name) {
                    let open = i + name.count
                    let leadOK = name.hasPrefix(".") || !(isIdentifier(chars, i - 1) || (i > 0 && chars[i - 1] == "."))
                    guard open < chars.count, chars[open] == "(", leadOK else { continue }
                    checkFirstArgument(openParen: open, isKeyCall: true, stripLabel: nil)
                    matched = true; break
                }
                if !matched {
                    if hasPrefix(chars, i, "NSMenuItem(") || hasPrefix(chars, i, ".addButton(") {
                        let open = chars[i...].firstIndex(of: "(")!
                        checkAppKit(open: open)
                    }
                    for name in appKitAssignments where hasPrefix(chars, i, name) {
                        var j = i + name.count
                        while j < chars.count, chars[j] == " " { j += 1 }
                        guard j < chars.count, chars[j] == "=", j + 1 < chars.count, chars[j + 1] != "=" else { continue }
                        var end = j + 1
                        while end < chars.count, chars[end] != "\n" { end += 1 }
                        if topLevelLiterals((j + 1)..<end).contains(where: { hasLetters($0.0) }) {
                            problems.append(Problem(file: file, line: line(j), message: hint))
                        }
                    }
                }
            }
            i += 1
        }
        return (keys, problems)
    }

    // MARK: Kleine Lesehilfen

    /// Buchstaben im festen Text eines Literals, ohne die Ausdrücke in `\\(…)`.
    private static func hasLetters(_ literal: String) -> Bool {
        var chars = Array(literal), out = [Character](), i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "(" { i = closing(chars, i + 1) + 1; continue }
            out.append(chars[i]); i += 1
        }
        chars = out
        return chars.contains { $0.isLetter }
    }
    private static func isIdentifier(_ c: [Character], _ i: Int) -> Bool {
        i >= 0 && i < c.count && (c[i].isLetter || c[i].isNumber || c[i] == "_")
    }
    private static func hasPrefix(_ c: [Character], _ i: Int, _ s: String) -> Bool {
        guard i >= 0, i + s.utf8.count <= c.count else { return false }
        var k = i
        for ch in s { if c[k] != ch { return false }; k += 1 }
        return true
    }
    /// Index hinter dem schließenden `"` eines Literals, das bei `start` beginnt (mit `\(…)`-Verschachtelung).
    private static func stringEnd(_ c: [Character], _ start: Int) -> Int {
        var i = start + 1
        while i < c.count {
            if c[i] == "\\" {
                if i + 1 < c.count, c[i + 1] == "(" { i = closing(c, i + 1) + 1 } else { i += 2 }
                continue
            }
            if c[i] == "\"" { return i + 1 }
            i += 1
        }
        return c.count
    }
    /// Index der passenden schließenden Klammer zur öffnenden bei `open`.
    private static func closing(_ c: [Character], _ open: Int) -> Int {
        var depth = 0, i = open
        while i < c.count {
            switch c[i] {
            case "\"": i = stringEnd(c, i); continue
            case "(", "[", "{": depth += 1
            case ")", "]", "}":
                depth -= 1
                if depth == 0 { return i }
            default: break
            }
            i += 1
        }
        return c.count - 1
    }
    /// Ende des ersten Arguments: erstes Komma auf oberster Ebene oder die schließende Klammer.
    private static func firstArgumentEnd(_ c: [Character], _ start: Int, _ close: Int) -> Int {
        var i = start
        while i < close {
            switch c[i] {
            case "\"": i = stringEnd(c, i); continue
            case "(", "[", "{": i = closing(c, i) + 1; continue
            case ",": return i
            default: i += 1
            }
        }
        return close
    }
    /// Ersetzt Kommentare durch Leerzeichen (Zeilenumbrüche bleiben), Literale bleiben unberührt.
    private static func maskComments(_ source: String) -> String {
        var c = Array(source), i = 0
        while i < c.count {
            if c[i] == "\"" { i = stringEnd(c, i); continue }
            if hasPrefix(c, i, "//") {
                while i < c.count, c[i] != "\n" { c[i] = " "; i += 1 }
                continue
            }
            if hasPrefix(c, i, "/*") {
                while i < c.count, !hasPrefix(c, i, "*/") { if c[i] != "\n" { c[i] = " " }; i += 1 }
                if i < c.count { c[i] = " "; c[i + 1] = " "; i += 2 }
                continue
            }
            i += 1
        }
        return String(c)
    }

    private static func sources() throws -> [(file: String, isUI: Bool, text: String)] {
        let dir = root.appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        return try files.sorted { $0.path < $1.path }.map {
            ($0.lastPathComponent, $0.path.contains("/StatusDisplay/"), try String(contentsOf: $0, encoding: .utf8))
        }
    }

    /// Unescapte Fassung eines Swift-Literals, wie sie im Schlüssel steht.
    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    static func placeholders(_ s: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: #"%(?:\d+\$)?[-+ 0#]*\d*(?:\.\d+)?(?:lld|ld|d|@|f|%)"#)
        return pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)).map {
            String(s[Range($0.range, in: s)!])
        }
    }

    private func stringsFile(_ name: String, file: String = "Localizable.strings") throws -> [String: String] {
        let url = Self.root.appendingPathComponent("Resources/\(name).lproj/\(file)")
        let dict = NSDictionary(contentsOf: url) as? [String: String]
        return try XCTUnwrap(dict, "\(url.path) lässt sich nicht lesen")
    }

    // MARK: Tests

    func testEveryTextInCodeHasAnEnglishTranslationAndNoneIsLeftOver() throws {
        var keys: [String: Found] = [:]
        var problems: [Problem] = []
        for source in try Self.sources() {
            let result = Self.extract(from: source.text, file: source.file, isUI: source.isUI)
            for found in result.keys { keys[Self.unescape(found.text)] = keys[Self.unescape(found.text)] ?? found }
            problems += result.problems
        }
        XCTAssertGreaterThan(keys.count, 150, "Die Extraktion findet zu wenig Texte, die Regeln greifen nicht mehr.")
        XCTAssertTrue(problems.isEmpty, "Texte, die nie nachgeschlagen würden:\n"
                      + problems.map { "\($0.file):\($0.line)  \($0.message)" }.joined(separator: "\n"))

        let english = try stringsFile("en")
        let missing = keys.keys.filter { english[$0] == nil }.sorted()
        XCTAssertTrue(missing.isEmpty, "Keine englische Übersetzung in en.lproj/Localizable.strings für:\n"
                      + missing.map { "\"\($0)\"  (\(keys[$0]!.file):\(keys[$0]!.line))" }.joined(separator: "\n"))
        let orphans = english.keys.filter { keys[$0] == nil }.sorted()
        XCTAssertTrue(orphans.isEmpty, "Einträge in en.lproj ohne Text im Code:\n" + orphans.joined(separator: "\n"))

        for (key, value) in english where keys[key] != nil {
            XCTAssertEqual(Self.placeholders(key), Self.placeholders(value),
                           "Platzhalter von „\(key)“ und „\(value)“ stimmen nicht überein")
            XCTAssertFalse(value.isEmpty, "Leere Übersetzung für „\(key)“")
        }
    }

    func testGermanTableOnlyHasKeysFromTheCodeAndEveryTableFileIsParsable() throws {
        var keys = Set<String>()
        for source in try Self.sources() {
            keys.formUnion(Self.extract(from: source.text, file: source.file, isUI: source.isUI).keys
                .map { Self.unescape($0.text) })
        }
        let german = try stringsFile("de")
        XCTAssertTrue(Set(german.keys).isSubset(of: keys), "de.lproj enthält Schlüssel ohne Text im Code")
        for (key, value) in german { XCTAssertEqual(Self.placeholders(key), Self.placeholders(value)) }
        for lang in ["en", "de"] {
            let info = try stringsFile(lang, file: "InfoPlist.strings")
            XCTAssertNotNil(info["NSCalendarsUsageDescription"], "\(lang): Kalender-Text fehlt")
        }
    }

    func testNoKeyAppearsTwiceInTheEnglishFile() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("Resources/en.lproj/Localizable.strings"),
                              encoding: .utf8)
        let keys = text.components(separatedBy: "\n").compactMap { line -> String? in
            guard line.hasPrefix("\"") else { return nil }
            return line.components(separatedBy: "\" = \"").first
        }
        XCTAssertEqual(keys.count, Set(keys).count, "doppelter Schlüssel in en.lproj")
    }

    func testInfoPlistDeclaresEnglishAndGerman() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Resources/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["CFBundleDevelopmentRegion"] as? String, "en")
        XCTAssertEqual(plist["CFBundleLocalizations"] as? [String], ["en", "de"])
    }

    // MARK: Der Test schlägt an

    private func keys(_ source: String, ui: Bool = true) -> [String] {
        Self.extract(from: source, file: "X.swift", isUI: ui).keys.map(\.text)
    }
    private func problems(_ source: String, ui: Bool = true) -> [Problem] {
        Self.extract(from: source, file: "X.swift", isUI: ui).problems
    }

    /// Je Muster ein Schnipsel: Es muss als Schlüssel erkannt werden (`found`) oder als Fehler (`failing`).
    func testEachSwiftUIPatternIsFoundAsKey() {
        let snippets: [(String, String)] = [
            ("Text", #"Text("Alpha")"#),
            ("Button", #"Button("Alpha") { }"#),
            ("Literal in der nächsten Zeile", "Text(\n    \"Alpha\"\n)"),
            ("Section", #"Section("Alpha") { }"#),
            ("Toggle", #"Toggle("Alpha", isOn: $x)"#),
            ("Label", #"Label("Alpha", systemImage: "arrow.clockwise")"#),
            ("Picker", #"Picker("Alpha", selection: $x) { }"#),
            ("TextField", #"TextField("Alpha", text: $x, prompt: Text("Beta"))"#),
            ("LabeledContent", #"LabeledContent("Alpha") { }"#),
            ("DisclosureGroup", #"DisclosureGroup("Alpha") { }"#),
            ("GroupBox", #"GroupBox("Alpha") { }"#),
            ("Stepper", #"Stepper("Alpha", value: $x)"#),
            ("ContentUnavailableView", #"ContentUnavailableView("Alpha", systemImage: "tray")"#),
            (".help", #"x.help("Alpha")"#),
            (".accessibilityLabel", #"x.accessibilityLabel("Alpha")"#),
            (".accessibilityHint", #"x.accessibilityHint("Alpha")"#),
            (".accessibilityValue", #"x.accessibilityValue("Alpha")"#),
            (".confirmationDialog", #"x.confirmationDialog("Alpha", isPresented: $y) { }"#),
            (".alert", #"x.alert("Alpha", isPresented: $y) { }"#),
            (".badge", #"x.badge("Alpha")"#),
            ("label-Helfer", #"label("Alpha")"#),
            ("L10n.t", #"let s = L10n.t("Alpha")"#),
            ("L10n.f", #"let s = L10n.f("Alpha %lld", 1)"#),
        ]
        for (name, code) in snippets {
            let found = keys(code)
            XCTAssertTrue(found.contains("Alpha") || found.contains("Alpha %lld"), "\(name): nicht erkannt in \(code)")
            XCTAssertTrue(problems(code).isEmpty, "\(name): falscher Alarm in \(code)")
        }
        XCTAssertEqual(keys(#"TextField("Alpha", text: $x, prompt: Text("Beta"))"#), ["Alpha", "Beta"],
                       "auch das verschachtelte Text-Literal in `prompt:` ist ein Schlüssel")
    }

    func testEachUnlookableLiteralPatternFails() {
        let snippets: [(String, String)] = [
            ("Ternary in Text", #"Text(flag ? "A" : "B")"#),
            ("Ternary in .help", #"x.help(flag ? "A" : "B")"#),
            ("Ternary über Zeilen", "Text(flag\n    ? \"A\"\n    : \"B\")"),
            ("Verkettung", #"Text("a " + "b")"#),
            ("?? mit Literal", #"Section(name ?? "Kein Sprint")"#),
            ("Interpolation", #"Text("Wert \(count)")"#),
            ("NSMenuItem", #"NSMenuItem(title: "Alpha", action: nil, keyEquivalent: "")"#),
            ("NSMenuItem Ternary", #"NSMenuItem(title: f ? "A" : "B", action: nil, keyEquivalent: "")"#),
            ("NSAlert messageText", #"alert.messageText = "Alpha""#),
            ("NSAlert informativeText", #"alert.informativeText = "Alpha""#),
            ("NSAlert addButton", #"alert.addButton(withTitle: "Alpha")"#),
            (".toolTip", #"view.toolTip = "Alpha""#),
            ("Fenstertitel", #"win.title = "Alpha""#),
            ("Fenstertitel Ternary", #"win.title = f ? "A" : "B""#),
            ("L10n.t mit Ternary", #"L10n.t(f ? "A" : "B")"#),
        ]
        for (name, code) in snippets {
            let found = problems(code)
            XCTAssertEqual(found.count, 1, "\(name): kein Fehler gemeldet für \(code)")
            if name != "Interpolation" {
                XCTAssertTrue(found.first?.message.contains("L10n") == true, "\(name): Meldung nennt L10n nicht")
            }
            XCTAssertTrue(keys(code).isEmpty, "\(name): darf kein Schlüssel werden")
        }
    }

    func testAllowedFormsRaiseNoAlarm() {
        let code = """
        Text(verbatim: "nicht übersetzen")
        Text(flag ? L10n.t("A") : L10n.t("B"))
        win.title = L10n.t("Dashboard")
        NSMenuItem(title: entry.presetName, action: nil, keyEquivalent: "")
        Image(systemName: "gear")
        Label("Alpha", systemImage: "arrow.clockwise.circle")
        Text("")
        Text("•")
        TextField("47615", text: $port)
        Button(String("#\\(n) \\(t)")) { }
        // Text(flag ? "A" : "B")
        let url = "Alpha Beta"
        """
        XCTAssertTrue(problems(code).isEmpty, "\(problems(code))")
        XCTAssertEqual(Set(keys(code)), ["Alpha", "A", "B", "Dashboard"])
        XCTAssertFalse(keys(code).contains("gear"))
        XCTAssertFalse(keys(code).contains("arrow.clockwise.circle"))
        XCTAssertTrue(keys(#"Text(flag ? "A" : "B")"#, ui: false).isEmpty && problems(#"Text(flag ? "A" : "B")"#, ui: false).isEmpty,
                      "außerhalb von StatusDisplay gelten nur die L10n-Aufrufe")
    }

    func testPlaceholderComparison() {
        XCTAssertEqual(Self.placeholders("%lld von %lld grün · 100 %%"), ["%lld", "%lld", "%%"])
        XCTAssertNotEqual(Self.placeholders("%lld rot"), Self.placeholders("%@ red"))
    }
}
