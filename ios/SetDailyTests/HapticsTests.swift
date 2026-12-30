import XCTest
@testable import SetDaily

@MainActor
final class HapticsTests: XCTestCase {
    private var tempDir: URL!
    private var appState: AppState!
    private var played: [HapticMoment] = []
    private var savedHaptics = true
    private var savedTwoCard = false

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HapticsTests-\(UUID().uuidString)", isDirectory: true)
        appState = AppState(cache: LocalCacheStore(directoryURL: tempDir), bootstrapAccount: false)
        savedHaptics = appState.hapticsEnabled
        savedTwoCard = appState.twoCardMode
        appState.hapticsEnabled = true
        appState.twoCardMode = false
        played = []
        FeedbackEngine.shared.onHaptic = { [weak self] in self?.played.append($0) }
    }

    override func tearDown() async throws {
        FeedbackEngine.shared.onHaptic = nil
        appState.hapticsEnabled = savedHaptics
        appState.twoCardMode = savedTwoCard
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testEveryMomentHasItsOwnValidPattern() throws {
        var seen: [HapticPattern] = []
        for moment in HapticMoment.allCases {
            let pattern = moment.pattern
            XCTAssertFalse(seen.contains(pattern), "\(moment) repeats another pattern")
            seen.append(pattern)
            XCTAssertNoThrow(try pattern.makeCoreHapticsPattern())
            for tap in pattern.taps {
                XCTAssertTrue((0...1).contains(tap.intensity) && (0...1).contains(tap.sharpness))
            }
        }
        XCTAssertEqual(HapticMoment.setFound.pattern.taps.map(\.time), [0, 0.07, 0.14])
        XCTAssertLessThan(HapticMoment.autoComplete.pattern.duration, 0.22)
        XCTAssertLessThan(HapticMoment.invalidSet.pattern.duration, 0.32)
    }

    func testClassicPuzzlePlaysEachMomentThroughTheFinish() {
        let vm = ClassicPuzzleViewModel(cache: appState.cache)
        vm.startOfflinePractice(hapticsEnabled: appState.hapticsEnabled)
        let sets = SetRules.setsIn(board: vm.cards)

        vm.handleCardTap(sets[0][0], appState: appState)
        vm.handleCardTap(sets[0][0], appState: appState)
        XCTAssertEqual(played, [.gameStart, .selectFirst, .deselect])

        let a = vm.cards[0]
        let b = vm.cards[1]
        let miss = vm.cards.first { $0 != a && $0 != b && !SetRules.isSet(a, b, $0) }!
        played = []
        [a, b, miss].forEach { vm.handleCardTap($0, appState: appState) }
        XCTAssertEqual(played, [.selectFirst, .selectSecond, .invalidSet])

        sets[0].forEach { vm.handleCardTap($0, appState: appState) }
        XCTAssertEqual(played.last, .setFound)
        sets[0].forEach { vm.handleCardTap($0, appState: appState) }
        XCTAssertEqual(played.last, .alreadyFound)

        for set in sets.dropFirst() {
            set.forEach { vm.handleCardTap($0, appState: appState) }
        }
        XCTAssertEqual(vm.phase, .finished)
        XCTAssertEqual(played.last, .gameFinished)
    }

    func testPracticeFinishAndHapticsToggle() {
        let vm = PracticeViewModel(cache: appState.cache)
        vm.startNewGame(appState: appState)
        XCTAssertEqual(played, [.gameStart])

        vm.deal = SoloDeal(board: [1, 2, 3], deck: [], rngState: 1)
        [1, 2, 3].forEach { vm.handleCardTap($0, appState: appState) }
        XCTAssertEqual(vm.phase, .finished)
        XCTAssertEqual(played, [.gameStart, .selectFirst, .selectSecond, .gameFinished])

        appState.hapticsEnabled = false
        played = []
        vm.startNewGame(appState: appState)
        vm.deal = SoloDeal(board: [1, 2, 3], deck: [], rngState: 1)
        [1, 2, 3].forEach { vm.handleCardTap($0, appState: appState) }
        XCTAssertEqual(vm.phase, .finished)
        XCTAssertEqual(played, [])
    }

    func testExtraCardsAreDetectedOnlyWhenTheBoardGrows() {
        let before = SoloDeal(board: [1, 2, 3, 4], deck: [5, 6, 7, 8], rngState: 1)
        let grown = SoloDeal(board: [4, 5, 6, 7, 8], deck: [], rngState: 1)
        let same = SoloDeal(board: [4, 5, 6, 7], deck: [8], rngState: 1)
        XCTAssertTrue(grown.dealtExtraCards(since: before))
        XCTAssertFalse(same.dealtExtraCards(since: before))
    }
}
