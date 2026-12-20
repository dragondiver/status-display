import XCTest
@testable import StatusCore

/// Prüft die Übersetzung der Oberfläche (status-display#79): Jeder Text im Code braucht einen Eintrag in
/// `Resources/en.lproj/Localizable.strings` mit denselben Platzhaltern, und die Datei darf keine
/// Einträge ohne Text im Code haben. Die Schlüssel kommen aus den Quelltexten, ohne Xcode.
final class LocalizationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: Extraktion

    private static let literal = #""((?:[^"\\\n]|\\.)*)""#
    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }
    private static let helperCall = regex(#"\bL10n\.(?:t|f)\(\s*"# + literal)
    private static let swiftUICall = regex(
        #"(?<![A-Za-z0-9_])(?:Text|Button|Section|Toggle|Label|Picker|TextField|SecureField|Link|Menu)\(\s*"# + literal)
    private static let modifierCall = regex(#"\.(?:help|accessibilityLabel|navigationTitle)\(\s*"# + literal)
    private static let labelHelperCall = regex(#"(?<![A-Za-z0-9_.])(?:label|row|jiraLabel)\(\s*"# + literal)

    struct Found: Equatable { var file: String; var line: Int; var text: String }

    /// Texte, die die Oberfläche nachschlägt: Argumente von `L10n.t/f` überall, dazu in `StatusDisplay`
    /// Literale in SwiftUI-Aufrufen. Ein Literal mit `\(…)` ist ein Fehler (`interpolated`): es
    /// würde als Schlüssel mit Platzhalter nachgeschlagen, den niemand pflegt – dafür gibt es
    /// `L10n.f` bzw. `Text(verbatim:)`.
    static func extract(from source: String, file: String, isUI: Bool)
        -> (keys: [Found], interpolated: [Found]) {
        var keys: [Found] = [], interpolated: [Found] = []
        let patterns = isUI ? [helperCall, swiftUICall, modifierCall, labelHelperCall] : [helperCall]
        for (index, line) in source.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
            let range = NSRange(line.startIndex..., in: line)
            for pattern in patterns {
                for match in pattern.matches(in: line, range: range) {
                    guard let r = Range(match.range(at: 1), in: line) else { continue }
                    let text = String(line[r])
                    let found = Found(file: file, line: index + 1, text: text)
                    if text.contains("\\(") { interpolated.append(found); continue }
                    guard text.rangeOfCharacter(from: .letters) != nil else { continue }
                    keys.append(found)
                }
            }
        }
        return (keys, interpolated)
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
        let pattern = regex(#"%(?:\d+\$)?[-+ 0#]*\d*(?:\.\d+)?(?:lld|ld|d|@|f|%)"#)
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
        var interpolated: [Found] = []
        for source in try Self.sources() {
            let result = Self.extract(from: source.text, file: source.file, isUI: source.isUI)
            for found in result.keys { keys[Self.unescape(found.text)] = keys[Self.unescape(found.text)] ?? found }
            interpolated += result.interpolated
        }
        XCTAssertGreaterThan(keys.count, 150, "Die Extraktion findet zu wenig Texte, die Regeln greifen nicht mehr.")
        XCTAssertTrue(interpolated.isEmpty,
                      "Literal mit Interpolation wird als Schlüssel nachgeschlagen; L10n.f(\"… %@ …\", wert) oder Text(verbatim:) nehmen:\n"
                      + interpolated.map { "\($0.file):\($0.line)  \($0.text)" }.joined(separator: "\n"))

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

    func testExtractionFindsAnUntranslatedTextAndAnInterpolation() {
        let source = """
        Text("Neuer Text")
        // Text("Kommentar")
        Button("Speichern") { }.help("Hilfe")
        Text(verbatim: "nicht übersetzen")
        Text("Wert \\(count)")
        let s = L10n.f("%lld Dinge", n)
        label("Zeile")
        """
        let r = Self.extract(from: source, file: "X.swift", isUI: true)
        XCTAssertEqual(Set(r.keys.map(\.text)), ["%lld Dinge", "Neuer Text", "Speichern", "Hilfe", "Zeile"])
        XCTAssertEqual(r.interpolated.map(\.text), ["Wert \\(count)"])
        XCTAssertTrue(Self.extract(from: source, file: "X.swift", isUI: false).keys.map(\.text) == ["%lld Dinge"])
    }

    func testPlaceholderComparison() {
        XCTAssertEqual(Self.placeholders("%lld von %lld grün · 100 %%"), ["%lld", "%lld", "%%"])
        XCTAssertNotEqual(Self.placeholders("%lld rot"), Self.placeholders("%@ red"))
    }
}
