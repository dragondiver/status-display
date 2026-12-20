import CoreGraphics
import XCTest
@testable import StatusCore

/// „Stand 10:36“ im Board-Fenster darf die Spalte „Review“ nicht überlappen (status-display#81):
/// voll, wenn es passt, sonst nur die Uhrzeit, sonst gar nichts.
final class BoardWindowStandTests: XCTestCase {
    private typealias R = BoardWindowRenderer
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    private let headerSize = BoardWindowLayout.FontSize.header

    override func tearDown() {
        L10n.bundle = .main
        L10n.localeOverride = nil
    }

    private func english() {
        let lproj = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/en.lproj")
        L10n.bundle = Bundle(path: lproj.path)!
        L10n.localeOverride = Locale(identifier: "en_DE")
    }

    private func width(_ s: String) -> CGFloat { R.textWidth(s, size: headerSize) }

    private func staleState(rows: Int = 2, withAgent: Bool = true, lastSuccess: Date? = nil) -> BoardState {
        let prRows = (0..<rows).map {
            PRRow(repoKey: "github.com/f/r\($0)", repository: "r\($0)", toReview: 1, mine: 1, ciFailing: false)
        }
        return BoardState(statusName: "Deep Focus", statusColor: RGBColor(hex: "#FF0000")!, statusSince: t0,
                          agents: withAgent ? [AgentActivity(id: "a", source: "x", name: "agent", state: .running,
                                                             since: t0, lastSeen: t0, isStale: false)] : [],
                          prs: PRZone(rows: prRows, ciFailingCount: 0, lastSuccess: lastSuccess ?? t0, isStale: true,
                                      hiddenReviews: []),
                          now: t0.addingTimeInterval(600))
    }

    // MARK: Auswahl

    func testThreeStagesGerman() {
        let full = width("Stand 10:36"), time = width("10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: full), "Stand 10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: full - 0.5), "10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: time), "10:36")
        XCTAssertNil(R.standLabel(clock: "10:36", availableWidth: time - 0.5))
        XCTAssertNil(R.standLabel(clock: "10:36", availableWidth: -3))
    }

    func testThreeStagesEnglish() {
        english()
        let full = width("As of 10:36"), time = width("10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: full), "As of 10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: full - 0.5), "10:36")
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: time), "10:36")
        XCTAssertNil(R.standLabel(clock: "10:36", availableWidth: time - 0.5))
    }

    // MARK: Fenstergrößen

    /// Rechter Rand des Texts muss links von „Review“ liegen (Überschrift rechtsbündig bei `prReviewRight`).
    private func assertNoOverlap(size: CGSize, file: StaticString = #filePath, line: UInt = #line) {
        let s = staleState()
        let l = BoardWindowLayout(state: s, size: size)
        let x = l.prsRect.minX + BoardWindowLayout.padding + width("PRs") + 6
        let available = R.standAvailableWidth(s, l, from: x)
        let reviewLeft = l.prReviewRight - width(L10n.t("Review"))
        if let label = R.standLabel(clock: BoardText.clock(t0), availableWidth: available) {
            XCTAssertLessThanOrEqual(x + width(label), reviewLeft, "Text überlappt „Review“", file: file, line: line)
        }
    }

    func testSmallestWindowDoesNotOverlapReview() {
        assertNoOverlap(size: BoardWindowLayout.minimumSize)
        assertNoOverlap(size: CGSize(width: 400, height: 100))
        english()
        assertNoOverlap(size: CGSize(width: 400, height: 100))
    }

    func testSmallestWindowFullTextDoesNotFit() {
        let s = staleState(), size = CGSize(width: 400, height: 100)
        let l = BoardWindowLayout(state: s, size: size)
        let x = l.prsRect.minX + BoardWindowLayout.padding + width("PRs") + 6
        let label = R.standLabel(clock: BoardText.clock(t0), availableWidth: R.standAvailableWidth(s, l, from: x))
        XCTAssertNotEqual(label, "Stand \(BoardText.clock(t0))", "Der Test braucht ein Fenster, in dem der volle Text nicht passt")
    }

    func testMediumWindowKeepsFullText() {
        for lang in ["de", "en"] {
            if lang == "en" { english() }
            let s = staleState(), size = CGSize(width: 560, height: 130)
            let l = BoardWindowLayout(state: s, size: size)
            let x = l.prsRect.minX + BoardWindowLayout.padding + width("PRs") + 6
            let label = R.standLabel(clock: BoardText.clock(t0), availableWidth: R.standAvailableWidth(s, l, from: x))
            XCTAssertEqual(label, L10n.f("Stand %@", BoardText.clock(t0)), lang)
        }
    }

    func testWithoutHeadersTextMayUseWholeZone() {
        // Keine PRs: „Review“ und „Offen“ werden nicht gezeichnet, die Grenze ist der rechte Zonenrand.
        let s = staleState(rows: 0)
        let l = BoardWindowLayout(state: s, size: CGSize(width: 400, height: 100))
        let x = l.prsRect.minX + BoardWindowLayout.padding + width("PRs") + 6
        let available = R.standAvailableWidth(s, l, from: x)
        XCTAssertEqual(available, l.prsRect.maxX - BoardWindowLayout.padding - x, accuracy: 0.001)
        XCTAssertEqual(R.standLabel(clock: "10:36", availableWidth: available), "Stand 10:36")
    }

    func testRenderingSmallestWindowDoesNotCrash() {
        for size in [CGSize(width: 400, height: 100), CGSize(width: 560, height: 130)] {
            XCTAssertEqual(BoardWindowRenderer.render(staleState(), size: size, scale: 1).width, Int(size.width))
        }
    }
}
