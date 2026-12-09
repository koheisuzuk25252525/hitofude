import XCTest
import JavaScriptCore
import AVFoundation
import SwiftUI
@testable import Hitofude

final class HitofudeTests: XCTestCase {
    func testAlphabetNotationKeepsPositionsAndMapsEveryEasyCell() {
        let letters = (1...25).map { PuzzleNotation.alphabet.symbol($0) }
        XCTAssertEqual(letters.joined(), "ABCDEFGHIJKLMNOPQRSTUVWXY")
        XCTAssertEqual(Set(letters).count, 25)
        XCTAssertEqual(PuzzleNotation.alphabet.accessibleClue(7), "文字G、7番目に通るマス")
        XCTAssertEqual(PuzzleNotation.alphabet.message("「1」から、目印の2マス目へ進んでね"), "「A」から、目印の2マス目へ進んでね")
        XCTAssertEqual(PuzzleNotation.alphabet.message("1のマスからはじめてね"), "Aのマスからはじめてね")
        XCTAssertEqual(PuzzleNotation.alphabet.message("そのマスは7番目に通ってね"), "そのマスは7番目に通ってね")
        XCTAssertEqual(PuzzleNotation.numbers.symbol(7), "7")
        XCTAssertEqual(PuzzleNotation.numbers.message("「1」からなぞってスタート"), "「1」からなぞってスタート")
        XCTAssertEqual(PuzzleNotation.alphabet.symbol(0), "0")
        XCTAssertEqual(PuzzleNotation.alphabet.symbol(27), "27")
    }

    func testProductionAdsRequireVerifiedProductionAndNonDebugBuild() {
        XCTAssertEqual(AdPlacement.unitID(isDebug: true, verifiedProduction: true), AdPlacement.test)
        XCTAssertEqual(AdPlacement.unitID(isDebug: true, verifiedProduction: false), AdPlacement.test)
        XCTAssertEqual(AdPlacement.unitID(isDebug: false, verifiedProduction: false), AdPlacement.test)
        XCTAssertEqual(AdPlacement.unitID(isDebug: false, verifiedProduction: true), AdPlacement.production)
    }

    @MainActor
    func testConsentFailureAndDeniedRequestNeverGrantReward() async {
        for refreshSucceeds in [false, true] {
            let consent = TestAdConsent()
            consent.refreshSucceeds = refreshSucceeds
            let hints = RewardedHints(consent: consent, isActive: { true })
            let finished = expectation(description: "Blocked request completes")
            hints.show(reward: { XCTFail("No reward without an ad") }, completion: { finished.fulfill() })
            await fulfillment(of: [finished], timeout: 2)
            XCTAssertFalse(hints.isBusy)
            XCTAssertNotNil(hints.error)
            XCTAssertEqual(consent.formCount, refreshSucceeds ? 1 : 0)
        }
    }

    @MainActor
    func testConsentFormErrorBlocksAdsEvenWhenPreviousConsentAllowedThem() async {
        let consent = TestAdConsent()
        consent.canRequestAds = true
        consent.failForm = true
        let hints = RewardedHints(consent: consent, isActive: { true })
        let finished = expectation(description: "Form error completes")
        hints.show(reward: { XCTFail("Form error cannot earn") }, completion: { finished.fulfill() })
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(consent.formCount, 1)
        XCTAssertFalse(hints.isBusy)
        XCTAssertNotNil(hints.error)
    }

    @MainActor
    func testCancelledPrivacyRefreshDoesNotOpenLateForm() async {
        let consent = TestAdConsent()
        consent.suspendRefresh = true
        let hints = RewardedHints(consent: consent, isActive: { true })
        hints.showPrivacyOptions()
        while consent.resumeRefresh == nil { await Task.yield() }
        hints.cancelLoading()
        consent.resumeRefresh?.resume(returning: true)
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(consent.formCount, 0)
        XCTAssertFalse(hints.isBusy)
    }

    @MainActor
    func testCancelledConsentRefreshCannotPresentFormOrGrantReward() async {
        let consent = TestAdConsent()
        consent.suspendRefresh = true
        let hints = RewardedHints(consent: consent, isActive: { true })
        var completions = 0
        hints.show(reward: { XCTFail("Cancelled request cannot earn") }, completion: { completions += 1 })
        while consent.resumeRefresh == nil { await Task.yield() }
        hints.cancelLoading()
        consent.resumeRefresh?.resume(returning: true)
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(completions, 1)
        XCTAssertEqual(consent.formCount, 0)
        XCTAssertFalse(hints.isBusy)
    }

    func testCoalescedTouchHistoryPreservesFastCornersAndBacktracking() {
        var trace = BoardTrace()
        let corner = trace.cells(samples: [CGPoint(x: 5, y: 5), CGPoint(x: 35, y: 5), CGPoint(x: 35, y: 35)], width: 40, size: 4)
        XCTAssertEqual(corner, [Cell(row: 0, column: 0), Cell(row: 0, column: 1), Cell(row: 0, column: 2),
                                Cell(row: 0, column: 3), Cell(row: 1, column: 3), Cell(row: 2, column: 3), Cell(row: 3, column: 3)])
        let reverse = trace.cells(samples: [CGPoint(x: 35, y: 25), CGPoint(x: 35, y: 5), CGPoint(x: 15, y: 5)], width: 40, size: 4)
        XCTAssertEqual(reverse, [Cell(row: 3, column: 3), Cell(row: 2, column: 3), Cell(row: 1, column: 3),
                                 Cell(row: 0, column: 3), Cell(row: 0, column: 2), Cell(row: 0, column: 1)])
        trace.reset()
        let outside = trace.cells(samples: [CGPoint(x: 5, y: 5), CGPoint(x: -5, y: 5), CGPoint(x: 35, y: 35)], width: 40, size: 4)
        XCTAssertEqual(outside, [Cell(row: 0, column: 0), Cell(row: 3, column: 3)]) // No invented bridge.
    }

    func testQueuedAudioRejectsNotesOlderThanStopOrNewerPlayback() {
        var gate = SoundPlaybackGate()
        XCTAssertTrue(gate.accept(sequence: 1)) // First note.
        XCTAssertTrue(gate.accept(sequence: 4)) // Mute/background stop overtakes queued notes.
        XCTAssertFalse(gate.accept(sequence: 2))
        XCTAssertFalse(gate.accept(sequence: 3))
        XCTAssertTrue(gate.accept(sequence: 6)) // New playback after resume.
        XCTAssertFalse(gate.accept(sequence: 5)) // Old stop must not silence new playback.
        XCTAssertFalse(gate.accept(sequence: 6))
    }

    @MainActor
    func testFastInputBatchSavesOnceAndRestoresEveryAcceptedCell() async throws {
        let name = "hitofude-batch-tests-\(UUID())"
        let defaults = try XCTUnwrap(CountingSessionDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let sound = TestGameSounds()
        let game = GameModel(defaults: defaults, sounds: sound)
        await game.load(.tutorial)
        let writes = defaults.sessionWrites
        game.trace(Array(Puzzle.tutorial.path.prefix(6)))
        XCTAssertEqual(game.route, Array(Puzzle.tutorial.path.prefix(6)))
        XCTAssertEqual(defaults.sessionWrites, writes + 1)
        XCTAssertEqual(sound.events, [.step(index: 5, total: 16)])
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.route, game.route)
        // Duplicate samples do not write. Backtracking still persists within this sample.
        let afterRestore = defaults.sessionWrites
        game.trace([Puzzle.tutorial.path[5], Puzzle.tutorial.path[5]])
        XCTAssertEqual(defaults.sessionWrites, afterRestore)
        game.trace([Puzzle.tutorial.path[4], Puzzle.tutorial.path[3]])
        XCTAssertEqual(game.route, Array(Puzzle.tutorial.path.prefix(4)))
        XCTAssertEqual(defaults.sessionWrites, afterRestore + 1)
        game.trace(Array(Puzzle.tutorial.path.dropFirst(4)))
        XCTAssertTrue(game.isFinished)
        XCTAssertEqual(sound.events, [.step(index: 5, total: 16), .clear])
        XCTAssertEqual(game.route, Puzzle.tutorial.path)
        XCTAssertEqual(defaults.sessionWrites, afterRestore + 2)
    }

    @MainActor
    func testCompletionPanelFitsArtworkAndPrimaryActionsOnPortraitPhones() {
        for width in [CGFloat(296), 351, 366, 406] {
            for isChallenge in [false, true] {
                let panel = CompletionPanel(
                    summary: "むずかしい  12:34", message: "また一筆、つながりました。\n今月10問達成！「夜空」の色が使えるようになったよ",
                    verdict: isChallenge ? "あなたの勝ち！" : nil,
                    challengeURL: URL(string: "https://example.com/#c-h-1-754"),
                    challengeMessage: "対戦しよう", shareText: "結果", next: {}, retry: {}, calendar: {}, dismiss: {},
                    isReturnCompletion: true, completedRoute: Puzzle.tutorial.path, boardSize: 4
                )
                // Measure the initial content, including artwork and both primary choices.
                let host = UIHostingController(rootView: panel.fullContent)
                let size = host.sizeThatFits(in: CGSize(width: width - 32, height: 2000))
                XCTAssertLessThanOrEqual(size.width, width - 32 + 1)
                XCTAssertLessThanOrEqual(size.height + 32, 544, "Artwork and primary actions must fit: width \(width), challenge \(isChallenge)")
                XCTAssertGreaterThan(size.height, 200)
            }
        }
    }

    @MainActor
    func testCompletionPanelUsesBoundedFallbackForLargeTextAndLandscape() {
        let panel = CompletionPanel(
            summary: "ふつう  0:23", message: "自己ベストを更新！", verdict: nil,
            challengeURL: URL(string: "https://example.com/#c-m-1-23"), challengeMessage: "挑戦", shareText: "結果",
            next: {}, retry: {}, calendar: {}, dismiss: {}, isReturnCompletion: true
        )
        for typeSize in [DynamicTypeSize.large, .accessibility3] {
            let host = UIHostingController(rootView: panel.environment(\.dynamicTypeSize, typeSize))
            let size = host.sizeThatFits(in: CGSize(width: 351, height: 320))
            XCTAssertLessThanOrEqual(size.width, 352)
            XCTAssertLessThanOrEqual(size.height, 321)
            XCTAssertGreaterThan(size.height, 44)
        }
    }

    func testPlayScreenReservesActionsAndFitsBoardOnPhoneSizes() {
        let flexible = PlayScreenGeometry(width: .infinity, height: .infinity, headerHeight: 220, footerHeight: 94)
        XCTAssertTrue(flexible.size.width.isFinite)
        XCTAssertTrue(flexible.size.height.isFinite)
        XCTAssertTrue(flexible.board.minX.isFinite)
        let ideal = PlayScreenGeometry(width: 351, height: nil, headerHeight: 220, footerHeight: 94)
        XCTAssertEqual(ideal.size.height, 522) // ViewThatFits must measure the minimum, not a full-width board.
        // Available sizes after safe areas and screen padding, portrait and landscape.
        for size in [CGSize(width: 351, height: 600), CGSize(width: 366, height: 734),
                     CGSize(width: 406, height: 810), CGSize(width: 536, height: 330)] {
            for footerHeight in [CGFloat(58), 94, 130] {
                let plan = PlayScreenGeometry(width: size.width, height: size.height,
                                              headerHeight: 220, footerHeight: footerHeight)
                XCTAssertEqual(plan.board.width, plan.board.height)
                XCTAssertGreaterThanOrEqual(plan.board.width, 192)
                XCTAssertGreaterThanOrEqual(plan.board.minY, plan.header.maxY + 8)
                XCTAssertLessThanOrEqual(plan.board.maxY + 8, plan.footer.minY + 0.01)
                XCTAssertLessThanOrEqual(plan.board.maxX, plan.size.width)
                XCTAssertEqual(plan.footer.maxY, plan.size.height)
                if size.height >= 600 {
                    XCTAssertEqual(plan.size.height, size.height) // No scroll in portrait.
                } else {
                    XCTAssertGreaterThan(plan.size.height, size.height) // Request accessible fallback.
                }
            }
        }
    }

    @MainActor
    func testScreenLayoutMeasuresActualHeaderAndCompletionActions() {
        for width in [CGFloat(351), 366, 406] {
            let root = PlayScreenLayout {
                VStack {
                    Text("ヒトフデ").font(.title2)
                    Text("ふつう　36/36　0:23")
                    DifficultySelector(selected: .medium, isLoading: false, select: { _ in })
                }
                Color.clear
                VStack {
                    Text("ひと筆、完成！")
                    HStack {
                        Button("もう一問") {}.frame(minHeight: 44)
                        Button("結果・共有") {}.frame(minHeight: 44)
                    }
                }
            }
            let host = UIHostingController(rootView: root)
            let size = host.sizeThatFits(in: CGSize(width: width, height: 600))
            XCTAssertEqual(size.width, width, accuracy: 1)
            XCTAssertEqual(size.height, 600, accuracy: 1)
        }
    }

    @MainActor
    func testDifficultySelectorFitPhoneWidthsAndLargeTypeWithoutHorizontalScrolling() {
        for typeSize in [DynamicTypeSize.large, .accessibility5] {
            for screenWidth in [375.0, 390.0, 430.0] {
                let availableWidth = screenWidth - 40 // GameView's horizontal padding.
                let root = DifficultySelector(selected: .easy, isLoading: false, select: { _ in })
                    .environment(\.dynamicTypeSize, typeSize)
                let host = UIHostingController(rootView: root)
                let size = host.sizeThatFits(in: CGSize(width: availableWidth, height: 2000))
                XCTAssertLessThanOrEqual(size.width, availableWidth + 1)
                XCTAssertGreaterThanOrEqual(size.height, 44)
                XCTAssertLessThan(size.height, 2000)
            }
        }
        let host = UIHostingController(rootView: DifficultySelector(selected: .daily, isLoading: false, select: { _ in }))
        let narrow = host.sizeThatFits(in: CGSize(width: 335, height: 2000))
        let wide = host.sizeThatFits(in: CGSize(width: 520, height: 2000))
        XCTAssertEqual(narrow.height, wide.height, accuracy: 1)
        XCTAssertLessThanOrEqual(narrow.height, 52)
    }

    func testSynthesizedSoundsDecodeAndClimbAcrossEveryBoardSize() throws {
        for total in [16, 25, 36, 49, 64] {
            XCTAssertEqual(SoundWave.stepFrequency(index: 0, total: total), 130.81, accuracy: 0.001)
            XCTAssertEqual(SoundWave.stepFrequency(index: total - 1, total: total), 130.81 * 16, accuracy: 0.001)
            let pitches = (0..<total).map { SoundWave.stepFrequency(index: $0, total: total) }
            XCTAssertTrue(zip(pitches, pitches.dropFirst()).allSatisfy { pair in pair.0 < pair.1 })
            let player = try AVAudioPlayer(data: SoundWave.data(for: .step(index: total - 1, total: total)))
            XCTAssertEqual(player.duration, 0.2, accuracy: 0.002)
            XCTAssertEqual(player.numberOfChannels, 1)
        }
        let clear = try AVAudioPlayer(data: SoundWave.data(for: .clear))
        XCTAssertEqual(clear.duration, 1.6, accuracy: 0.002)
    }

    @MainActor
    func testSoundPreferencePersistsAndMuteStopsPlaybackImmediately() throws {
        let name = "hitofude-sound-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let output = TestSoundOutput()
        let audio = GameAudio(defaults: defaults, output: output)
        XCTAssertTrue(audio.enabled)
        audio.play(.step(index: 0, total: 25))
        XCTAssertEqual(output.playCount, 1)
        audio.setEnabled(false)
        XCTAssertEqual(output.stopCount, 1)
        audio.play(.clear)
        XCTAssertEqual(output.playCount, 1)
        let restored = GameAudio(defaults: defaults, output: output)
        XCTAssertFalse(restored.enabled)
        restored.setEnabled(true)
        restored.play(.clear)
        XCTAssertEqual(output.playCount, 2)
        restored.stop()
        XCTAssertTrue(restored.enabled)
        XCTAssertEqual(output.stopCount, 2)
    }

    @MainActor
    func testSoundsOnlyFollowAcceptedStepsAndClearAndStopOnPauseOrReset() async throws {
        let name = "hitofude-sound-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let sound = TestGameSounds()
        let game = GameModel(defaults: defaults, sounds: sound)
        await game.load(.tutorial)
        XCTAssertTrue(sound.events.isEmpty)
        game.step(Puzzle.tutorial.path[2]) // Invalid start.
        game.step(Puzzle.tutorial.path[0])
        game.step(Puzzle.tutorial.path[0]) // Repeated pointer sample.
        game.step(Puzzle.tutorial.path[2]) // Jump over a cell.
        XCTAssertEqual(sound.events, [.step(index: 0, total: 16)])
        game.setActive(false)
        let stopped = sound.stops
        XCTAssertGreaterThan(stopped, 0)
        game.step(Puzzle.tutorial.path[1])
        XCTAssertEqual(sound.events.count, 1)
        game.setActive(true)
        XCTAssertEqual(sound.events.count, 1) // No replay after resuming.
        game.undo()
        XCTAssertEqual(sound.events.count, 1)
        for cell in Puzzle.tutorial.path { game.step(cell) }
        XCTAssertEqual(sound.events.filter { $0 == .clear }.count, 1)
        XCTAssertEqual(Array(sound.events.suffix(2)), [.step(index: 15, total: 16), .clear])
        game.step(Puzzle.tutorial.path.last!)
        XCTAssertEqual(sound.events.filter { $0 == .clear }.count, 1)
        game.reset()
        XCTAssertEqual(sound.stops, stopped + 1)
    }

    func testEveryDifficultyHasUniqueSolutionAndStableSeed() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Generator", withExtension: "js"))
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript(try String(contentsOf: url, encoding: .utf8))
        for mode in [GameMode.easy, .medium, .hard, .oni] {
            for offset in 0..<(mode == .oni ? 2 : 5) {
                let seed = UInt32(1000 + offset)
                let puzzle = try PuzzleGenerator.generate(mode: mode, seed: seed)
                let repeated = try PuzzleGenerator.generate(mode: mode, seed: seed)
                XCTAssertEqual(puzzle.path, repeated.path)
                XCTAssertEqual(puzzle.clues, repeated.clues)
                XCTAssertEqual(Set(puzzle.path).count, mode.size * mode.size)
                XCTAssertEqual(puzzle.clues[puzzle.path.first!], 1)
                XCTAssertEqual(puzzle.clues[puzzle.path.last!], mode.size * mode.size)
                for pair in zip(puzzle.path, puzzle.path.dropFirst()) {
                    XCTAssertTrue(pair.0.isAdjacent(to: pair.1))
                }
                let clues = puzzle.clues.map { "['\($0.key.row),\($0.key.column)',\($0.value)]" }.joined(separator: ",")
                let result = context.evaluateScript("countSolutions(\(mode.size),\(mode.size),new Map([\(clues)]))")
                XCTAssertNil(context.exception)
                XCTAssertEqual(result?.toInt32(), 1, "\(mode) seed \(seed)")
            }
        }
    }

    func testDailySeedUsesLocalCalendarDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 21))!
        XCTAssertEqual(GameMode.dailySeed(date: date, calendar: calendar), 20261021)
    }

    @MainActor
    func testTutorialRejectsInvalidMovesAndCompletes() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.tutorial)
        game.step(Cell(row: 0, column: 1)) // Cannot start away from 1.
        XCTAssertTrue(game.route.isEmpty)
        game.step(Cell(row: 0, column: 0))
        game.step(Cell(row: 1, column: 1)) // Diagonal.
        XCTAssertEqual(game.route.count, 1)
        game.step(Cell(row: 0, column: 1))
        game.step(Cell(row: 1, column: 1)) // Clue 7 cannot be third.
        XCTAssertEqual(game.route.count, 2)
        game.step(Cell(row: 0, column: 0)) // Backtrack.
        XCTAssertEqual(game.route.count, 1)
        game.reset()
        for cell in Puzzle.tutorial.path { game.step(cell) }
        XCTAssertTrue(game.isFinished)
        XCTAssertTrue(defaults.bool(forKey: "hitofude.tutorialCompleted"))
        XCTAssertEqual(game.route.count, 16)
        game.undo()
        XCTAssertEqual(game.route.count, 16)
        game.reset()
        XCTAssertFalse(game.isFinished)
        XCTAssertNil(game.startedAt)
        XCTAssertTrue(game.route.isEmpty)
    }

    @MainActor
    func testHintAndUndo() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.hint()
        XCTAssertEqual(game.highlighted, puzzle.path[1])
        XCTAssertEqual(game.hintNumber, 2)
        XCTAssertTrue(game.route.isEmpty)
        XCTAssertEqual(game.hintsLeft, 2)
        game.step(puzzle.path[0])
        game.step(puzzle.path[1])
        game.undo()
        XCTAssertEqual(game.route, [puzzle.path[0]])
        game.hint()
        XCTAssertEqual(game.highlighted, puzzle.path[1])
        XCTAssertEqual(game.hintsLeft, 1)
    }

    @MainActor
    func testSessionRestoresRouteHintsAndExcludesTimeAway() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1_000)
        let game = GameModel(defaults: defaults, now: { date })
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0]); game.step(puzzle.path[1]); game.hint()
        date = date.addingTimeInterval(12)
        game.setActive(false)
        XCTAssertEqual(game.elapsed(at: date), 12, accuracy: 0.001)
        date = date.addingTimeInterval(3600)
        XCTAssertEqual(game.elapsed(at: date), 12, accuracy: 0.001)
        game.step(puzzle.path[2]) // Inactive scenes cannot accept moves.
        XCTAssertEqual(game.route.count, 2)
        let restored = GameModel(defaults: defaults, now: { date })
        await restored.startInitialGame()
        XCTAssertEqual(restored.route, game.route)
        XCTAssertEqual(restored.puzzle?.path, puzzle.path)
        XCTAssertEqual(restored.seed, 1000)
        XCTAssertEqual(restored.hintsLeft, 2)
        XCTAssertEqual(restored.highlighted, puzzle.path[2])
        XCTAssertEqual(restored.elapsed(at: date), 12, accuracy: 0.001)
        date = date.addingTimeInterval(3)
        XCTAssertEqual(restored.elapsed(at: date), 15, accuracy: 0.001)
        restored.setActive(false); restored.setActive(false)
        date = date.addingTimeInterval(5)
        restored.setActive(true); restored.setActive(true)
        XCTAssertEqual(restored.elapsed(at: date), 15, accuracy: 0.001)
        restored.undo()
        let afterUndo = GameModel(defaults: defaults, now: { date })
        await afterUndo.startInitialGame()
        XCTAssertEqual(afterUndo.route.count, 1)
        afterUndo.reset()
        let afterReset = GameModel(defaults: defaults, now: { date })
        await afterReset.startInitialGame()
        XCTAssertTrue(afterReset.route.isEmpty)
        XCTAssertEqual(afterReset.hintsLeft, 2)
        XCTAssertEqual(afterReset.elapsed(at: date), 0)
    }

    @MainActor
    func testEveryMoveIsSavedWithoutBackgroundNotification() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.tutorial)
        for cell in Puzzle.tutorial.path.prefix(5) { game.step(cell) }
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.route, Array(Puzzle.tutorial.path.prefix(5)))
        XCTAssertFalse(restored.isFinished)
        for cell in Puzzle.tutorial.path.dropFirst(5) { restored.step(cell) }
        let completed = GameModel(defaults: defaults)
        await completed.startInitialGame()
        XCTAssertFalse(completed.isFinished)
        XCTAssertEqual(completed.mode, .easy)
        XCTAssertTrue(completed.route.isEmpty)
    }

    @MainActor
    func testCorruptOrInvalidSessionFallsBackSafely() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("invalid JSON".utf8), forKey: "hitofude.session.v1")
        let game = GameModel(defaults: defaults)
        await game.startInitialGame()
        XCTAssertEqual(game.mode, .easy)
        let valid = try XCTUnwrap(defaults.data(forKey: "hitofude.session.v1"))
        for change in ["version", "route", "elapsed", "hintsLeft"] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
            switch change {
            case "version": object[change] = 999
            case "route": object[change] = [["row": 100, "column": 100]]
            case "elapsed": object[change] = -5
            default: object[change] = 99
            }
            defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: "hitofude.session.v1")
            let fallback = GameModel(defaults: defaults)
            await fallback.startInitialGame()
            XCTAssertEqual(fallback.mode, .easy)
            XCTAssertTrue(fallback.route.isEmpty)
            XCTAssertEqual(fallback.hintsLeft, 3)
        }
    }

    func testChallengeRoundTripAndRejectsInvalidLinks() {
        for mode in GameMode.allCases.filter({ $0 != .tutorial }) {
            let challenge = Challenge(mode: mode, seed: UInt32.max, seconds: 42)
            XCTAssertEqual(Challenge.parse(challenge.url.absoluteString), challenge)
            XCTAssertEqual(Challenge.parse("このタイムに挑戦！\n\(challenge.url.absoluteString)"), challenge)
        }
        XCTAssertEqual(Challenge(mode: .easy, seed: 7, seconds: 20).url.absoluteString,
                       "https://minnano-idea.github.io/hitofude/#c-e-7-20")
        // Links shared before 1.0 (7) used the legacy host; they must keep working.
        XCTAssertEqual(Challenge.parse("https://koheisuzuk25252525.github.io/hitofude/#c-h-9-61"),
                       Challenge(mode: .hard, seed: 9, seconds: 61))
        let base = "https://minnano-idea.github.io/hitofude/"
        for link in ["\(base)#c-x-1-20", "\(base)#c-e-4294967296-20",
                     "\(base)#c-e-1--20", "\(base)#c-e-1-604801",
                     "\(base)#c-e--20", "\(base)#c-e-1-nan",
                     "\(base)#c-e-1-20-extra", "\(base)?x=1#c-e-1-20",
                     "https://example.com/hitofude/#c-e-1-20",
                     "https://koheisuzuk25252525.github.io.evil.example/hitofude/#c-e-1-20",
                     "https://minnano-idea.github.io.evil.example/hitofude/#c-e-1-20",
                     "http://minnano-idea.github.io/hitofude/#c-e-1-20",
                     "https://minnano-idea.github.io/other/#c-e-1-20",
                     "file:///hitofude/#c-e-1-20", String(repeating: "x", count: 4097)] {
            XCTAssertNil(Challenge.parse(link), link)
        }
        XCTAssertNotNil(Challenge.parse("\(base)#c-e-0-0"))
    }

    func testTappedChallengeLinksAreNotMistakenForLetters() throws {
        // A Universal Link arrives as a URL; the app tries the letter first, then the challenge.
        let url = try XCTUnwrap(URL(string: "https://minnano-idea.github.io/hitofude/#c-d-20261209-50"))
        XCTAssertNil(LetterDestination(url: url))
        XCTAssertEqual(Challenge.parse(url.absoluteString), Challenge(mode: .daily, seed: 20261209, seconds: 50))
    }

    @MainActor
    func testChallengeRestoresRivalAndJudgesRoundedTimes() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1_000)
        let challenge = Challenge(mode: .easy, seed: 1000, seconds: 10)
        let game = GameModel(defaults: defaults, now: { date })
        await game.load(challenge.mode, seed: challenge.seed, rival: challenge)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0])
        game.setActive(false)
        let restored = GameModel(defaults: defaults, now: { date })
        await restored.startInitialGame()
        XCTAssertEqual(restored.rival, challenge)
        date = date.addingTimeInterval(9.6)
        for cell in puzzle.path.dropFirst() { restored.step(cell) }
        XCTAssertEqual(restored.verdict, "引き分け！")
        XCTAssertEqual(restored.challenge?.seconds, 10)
        let finished = GameModel(defaults: defaults, now: { date })
        await finished.startInitialGame()
        XCTAssertNil(finished.verdict)
        XCTAssertNil(finished.rival)
        date = date.addingTimeInterval(100)
        XCTAssertEqual(finished.elapsed(at: date), 0, accuracy: 0.001)
        for (seconds, expected) in [(9.0, "あなたの勝ち！"), (11.0, "相手の勝ち。もう一度挑戦しよう！")] {
            await finished.load(challenge.mode, seed: challenge.seed, rival: challenge)
            let fresh = try XCTUnwrap(finished.puzzle)
            finished.step(fresh.path[0])
            date = date.addingTimeInterval(seconds)
            for cell in fresh.path.dropFirst() { finished.step(cell) }
            XCTAssertEqual(finished.verdict, expected)
        }
    }


    func testMonthlyGoalDeduplicatesBoardsAndKeepsRewardNextMonth() throws {
        let calendar = PlayProgress.calendar(timeZone: TimeZone(secondsFromGMT: 9 * 3600)!)
        let october = calendar.date(from: DateComponents(year: 2026, month: 10, day: 21))!
        let november = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        var progress = PlayProgress()
        XCTAssertFalse(progress.record(mode: .tutorial, seed: 1, at: october, calendar: calendar))
        for seed in UInt32(1)...UInt32(9) {
            XCTAssertTrue(progress.record(mode: .easy, seed: seed, at: october, calendar: calendar))
        }
        XCTAssertEqual(progress.count(in: october, calendar: calendar), 9)
        XCTAssertFalse(progress.nightUnlocked)
        XCTAssertFalse(progress.record(mode: .easy, seed: 1, at: october, calendar: calendar))
        XCTAssertEqual(progress.count(in: october, calendar: calendar), 9)
        XCTAssertTrue(progress.record(mode: .easy, seed: 10, at: october, calendar: calendar))
        XCTAssertTrue(progress.nightUnlocked)
        XCTAssertEqual(progress.count(on: october, calendar: calendar), 10)
        XCTAssertEqual(progress.count(in: november, calendar: calendar), 0)
        XCTAssertFalse(progress.record(mode: .easy, seed: 10, at: november, calendar: calendar))
        XCTAssertTrue(progress.nightUnlocked)
        XCTAssertTrue(progress.record(mode: .easy, seed: 11, at: november, calendar: calendar))
        XCTAssertEqual(progress.count(in: november, calendar: calendar), 1)
        let restored = try JSONDecoder().decode(PlayProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertTrue(restored.nightUnlocked)
        XCTAssertEqual(restored.count(in: october, calendar: calendar), 10)
        XCTAssertEqual(restored.count(in: november, calendar: calendar), 1)
    }

    func testDailyCalendarUsesLocalDateAndDeduplicatesMediumBoard() {
        let calendar = PlayProgress.calendar(timeZone: TimeZone(secondsFromGMT: 9 * 3600)!)
        let today = calendar.date(from: DateComponents(year: 2026, month: 10, day: 21))!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        XCTAssertEqual(PlayProgress.dayKey(today, calendar: calendar), "20261021")
        var progress = PlayProgress()
        progress.record(mode: .medium, seed: 20261021, at: today, calendar: calendar)
        XCTAssertFalse(progress.dailyCompleted(on: today, calendar: calendar))
        XCTAssertFalse(progress.record(mode: .daily, seed: 20261021, at: today, calendar: calendar))
        XCTAssertTrue(progress.dailyCompleted(on: today, calendar: calendar))
        XCTAssertEqual(progress.count(in: today, calendar: calendar), 1)
        progress.record(mode: .daily, seed: 20261021, at: tomorrow, calendar: calendar)
        XCTAssertFalse(progress.dailyCompleted(on: tomorrow, calendar: calendar))
        progress.record(mode: .daily, seed: 20261022, at: tomorrow, calendar: calendar)
        XCTAssertTrue(progress.dailyCompleted(on: tomorrow, calendar: calendar))
        XCTAssertEqual(progress.count(on: tomorrow, calendar: calendar), 1)
        // Both sides of local midnight belong to different month buckets.
        let endOfMonth = calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23, minute: 59))!
        let nextMonth = endOfMonth.addingTimeInterval(120)
        progress.record(mode: .hard, seed: 7, at: endOfMonth, calendar: calendar)
        progress.record(mode: .hard, seed: 8, at: nextMonth, calendar: calendar)
        XCTAssertEqual(progress.count(in: nextMonth, calendar: calendar), 1)
    }

    @MainActor
    func testCompletionProgressPersistsAndThemeRequiresUnlock() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let date = Date()
        let game = GameModel(defaults: defaults, now: { date })
        game.selectNightTheme(true)
        XCTAssertFalse(game.isNightTheme)
        await game.load(.tutorial)
        for cell in Puzzle.tutorial.path { game.step(cell) }
        XCTAssertEqual(game.progress.count(in: date), 0)
        for seed in UInt32(1)...UInt32(10) {
            await game.load(.easy, seed: seed)
            let puzzle = try XCTUnwrap(game.puzzle)
            for cell in puzzle.path { game.step(cell) }
        }
        XCTAssertEqual(game.progress.count(in: date), 10)
        XCTAssertTrue(game.progress.nightUnlocked)
        game.selectNightTheme(true)
        XCTAssertTrue(game.isNightTheme)
        let restored = GameModel(defaults: defaults, now: { date })
        await restored.startInitialGame()
        XCTAssertTrue(restored.isNightTheme)
        XCTAssertEqual(restored.progress.count(in: date), 10)
        await restored.load(.easy, seed: 10)
        restored.reset()
        let puzzle = try XCTUnwrap(restored.puzzle)
        for cell in puzzle.path { restored.step(cell) }
        XCTAssertEqual(restored.progress.count(in: date), 10)
        restored.selectNightTheme(false)
        XCTAssertFalse(restored.isNightTheme)
        let standard = GameModel(defaults: defaults)
        XCTAssertFalse(standard.isNightTheme)
    }


    @MainActor
    func testQuickStartPreservesUnfinishedGamesButSkipsCompletedScreen() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        game.setActive(true)
        await game.startInitialGame()
        // The root introduction owns onboarding; the main game starts normally afterward.
        XCTAssertEqual(game.mode, .easy)
        XCTAssertEqual(game.puzzle?.size, 5)
        await game.load(.hard, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0])
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.mode, .hard)
        XCTAssertEqual(restored.seed, 1000)
        XCTAssertEqual(restored.route, [puzzle.path[0]])
        for cell in puzzle.path.dropFirst() { restored.step(cell) }
        let reopened = GameModel(defaults: defaults)
        await reopened.startInitialGame()
        XCTAssertEqual(reopened.mode, .easy)
        XCTAssertFalse(reopened.isFinished)
        XCTAssertNil(reopened.startedAt)
    }

    #if DEBUG
    @MainActor
    func testReturnPreviewArgumentWorksWithEitherStartupOrderAndDoesNotRearm() async throws {
        for activateFirst in [true, false] {
            let name = "hitofude-return-preview-\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let date = Date(timeIntervalSince1970: 1_000_000)
            defaults.set(date, forKey: "hitofude.lastVisit")
            let game = GameModel(defaults: defaults, now: { date },
                                 launchArguments: ["-hitofude-preview-return"])
            if activateFirst { game.setActive(true) }
            await game.startInitialGame()
            game.setActive(true)
            XCTAssertEqual(game.returnGreeting?.text, "おかえりなさい")
            XCTAssertEqual(defaults.integer(forKey: "hitofude.returnCount"), 1)
            for cell in try XCTUnwrap(game.puzzle).path { game.step(cell) }
            XCTAssertTrue(game.isReturnCompletion)
            game.setActive(false)
            game.setActive(true)
            await game.load(.easy, seed: 1000)
            for cell in try XCTUnwrap(game.puzzle).path { game.step(cell) }
            XCTAssertFalse(game.isReturnCompletion)
            XCTAssertNil(game.returnGreeting)
            XCTAssertEqual(defaults.integer(forKey: "hitofude.returnCount"), 1)
        }
    }
    #endif

    @MainActor
    func testReturnCelebrationSurvivesRestartAndTutorialAndOnlyCelebratesOnce() async throws {
        let name = "hitofude-return-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let date = Date(timeIntervalSince1970: 1_000_000)
        defaults.set(date.addingTimeInterval(-72 * 3600), forKey: "hitofude.lastVisit")
        let first = GameModel(defaults: defaults, now: { date })
        await first.startInitialGame()
        XCTAssertEqual(first.returnGreeting?.text, "おかえりなさい")
        first.step(try XCTUnwrap(first.puzzle).path[0])
        first.setActive(false)

        let sound = TestGameSounds()
        let reopened = GameModel(defaults: defaults, now: { date }, sounds: sound)
        await reopened.startInitialGame()
        XCTAssertEqual(reopened.route.count, 1)
        await reopened.load(.tutorial)
        for cell in Puzzle.tutorial.path { reopened.step(cell) }
        XCTAssertFalse(reopened.isReturnCompletion)

        await reopened.load(.easy, seed: 1000)
        reopened.reset() // Restarting a puzzle must keep the welcome pending.
        let puzzle = try XCTUnwrap(reopened.puzzle)
        for cell in puzzle.path { reopened.step(cell) }
        XCTAssertTrue(reopened.isReturnCompletion)
        XCTAssertTrue(try XCTUnwrap(reopened.completionMessage).hasPrefix("また一筆、つながりました。"))
        XCTAssertNotNil(reopened.best)
        XCTAssertEqual(sound.events.filter { $0 == .clear }.count, 2) // No additional welcome sound.

        let next = GameModel(defaults: defaults, now: { date })
        await next.startInitialGame()
        for cell in try XCTUnwrap(next.puzzle).path { next.step(cell) }
        XCTAssertTrue(next.isFinished)
        XCTAssertFalse(next.isReturnCompletion)
        XCTAssertFalse(try XCTUnwrap(next.completionMessage).contains("また一筆"))
    }

    @MainActor
    func testReturnGreetingThresholdAndForegroundVisit() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1_000_000)
        let game = GameModel(defaults: defaults, now: { date })
        // The initial inactive callback must not overwrite the previous visit.
        game.setActive(false)
        await game.startInitialGame()
        game.setActive(true)
        XCTAssertNil(game.returnGreeting)
        XCTAssertFalse(defaults.bool(forKey: "hitofude.returnCelebrationPending"))
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0])
        game.setActive(false)
        date = date.addingTimeInterval(72 * 3600 - 1)
        game.setActive(true)
        XCTAssertNil(game.returnGreeting)
        game.setActive(false)
        date = date.addingTimeInterval(72 * 3600)
        let returning = GameModel(defaults: defaults, now: { date })
        returning.setActive(false)
        await returning.startInitialGame()
        XCTAssertEqual(returning.returnGreeting, .star)
        XCTAssertEqual(returning.route, [puzzle.path[0]])
        returning.setActive(true)
        XCTAssertEqual(defaults.integer(forKey: "hitofude.returnCount"), 1)
        returning.setActive(false)
        date = date.addingTimeInterval(72 * 3600)
        returning.setActive(false) // Background -> inactive -> active must keep the original departure.
        returning.setActive(true)
        XCTAssertEqual(returning.returnGreeting, .leaf)
        XCTAssertEqual(defaults.integer(forKey: "hitofude.returnCount"), 2)
        XCTAssertEqual(returning.route, [puzzle.path[0]])
        XCTAssertEqual(returning.elapsed(at: date), 0, accuracy: 0.001)
    }

    @MainActor
    func testFinishedRecordAndSharingStayFrozenAcrossTimeAndBackground() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1000)
        let game = GameModel(defaults: defaults, now: { date })
        await game.load(.easy, seed: 1000, rival: Challenge(mode: .easy, seed: 1000, seconds: 20))
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0])
        date = date.addingTimeInterval(12.345)
        for cell in puzzle.path.dropFirst() { game.step(cell) }
        let text = game.shareText
        let link = game.challenge?.url
        XCTAssertEqual(try XCTUnwrap(game.finalTime), 12.345, accuracy: 0.001)
        XCTAssertEqual(game.challenge?.seconds, 12)
        XCTAssertTrue(text.contains("タイム差：8秒"))
        XCTAssertTrue(text.hasSuffix("\n#ヒトフデ @MinnanoIdeaGame"), text)
        date = date.addingTimeInterval(86400)
        game.setActive(false); game.setActive(true)
        game.hint(); game.undo(); game.step(puzzle.path[0])
        XCTAssertEqual(game.shareText, text)
        XCTAssertEqual(game.challenge?.url, link)
        XCTAssertEqual(game.elapsed(at: date), 12.345, accuracy: 0.001)
        XCTAssertEqual(defaults.double(forKey: "hitofude.best.easy"), 12.345, accuracy: 0.001)
        let saved = try XCTUnwrap(defaults.data(forKey: "hitofude.session.v1"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertEqual(try XCTUnwrap(object["elapsed"] as? Double), 12.345, accuracy: 0.001)
    }

    @MainActor
    func testMandatoryTutorialStartsWithThreeCellsThenResumesFourByFour() throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let intro = OnboardingModel(defaults: defaults)
        XCTAssertEqual(intro.stage, .line)
        XCTAssertEqual(intro.path.count, 3)
        XCTAssertEqual(intro.clues.values.sorted(), [1, 3])
        intro.advance()
        XCTAssertEqual(intro.stage, .line)
        intro.trace([Cell(row: 0, column: 2)])
        XCTAssertEqual(intro.progress, 0)
        var stroke = BoardTrace()
        intro.trace(stroke.cells(samples: [CGPoint(x: 5, y: 50), CGPoint(x: 295, y: 50)], width: 300, size: 3))
        XCTAssertTrue(intro.isComplete)
        let restored = OnboardingModel(defaults: defaults)
        XCTAssertEqual(restored.stage, .line)
        XCTAssertTrue(restored.isComplete)
        restored.advance()
        XCTAssertEqual(restored.stage, .board)
        XCTAssertEqual(restored.progress, 0)
        restored.trace(Array(restored.path.prefix(2)))
        restored.trace([Cell(row: 1, column: 1)]) // "7" cannot be the third cell.
        XCTAssertEqual(restored.progress, 2)
        XCTAssertTrue(restored.message?.contains("7番目") == true)
        let resumed = OnboardingModel(defaults: defaults)
        XCTAssertEqual(resumed.stage, .board)
        XCTAssertEqual(resumed.progress, 2)
        resumed.advance()
        XCTAssertEqual(resumed.stage, .board)
        resumed.setActive(false)
        resumed.trace([resumed.path[2]])
        XCTAssertEqual(resumed.progress, 2)
        resumed.setActive(true)
        resumed.trace(Array(resumed.path.dropFirst(2)))
        XCTAssertTrue(resumed.isComplete)
        resumed.advance()
        XCTAssertEqual(resumed.stage, .done)
        XCTAssertEqual(OnboardingModel(defaults: defaults).stage, .done)
    }

    @MainActor
    func testNewTutorialKeepsSavedGameAndReplacesOnlyOldPractice() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.hard, seed: 1000)
        game.step(try XCTUnwrap(game.puzzle).path[0])
        let saved = defaults.data(forKey: "hitofude.session.v1")
        let intro = OnboardingModel(defaults: defaults)
        intro.trace(intro.path); intro.advance(); intro.trace(intro.path); intro.advance()
        XCTAssertEqual(defaults.data(forKey: "hitofude.session.v1"), saved)
        let resumed = GameModel(defaults: defaults)
        await resumed.startInitialGame()
        XCTAssertEqual(resumed.mode, .hard)
        XCTAssertEqual(resumed.route.count, 1)
        await game.load(.tutorial)
        defaults.removeObject(forKey: "hitofude.onboarding.v2.stage")
        let legacy = OnboardingModel(defaults: defaults)
        legacy.trace(legacy.path); legacy.advance(); legacy.trace(legacy.path); legacy.advance()
        XCTAssertNil(defaults.data(forKey: "hitofude.session.v1"))
        let after = GameModel(defaults: defaults)
        await after.startInitialGame()
        XCTAssertEqual(after.mode, .easy)
    }

    @MainActor
    func testResetUndoRestoresRouteClockAndHintWithoutRefillingBudget() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1_000_000)
        let game = GameModel(defaults: defaults, now: { date })
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0]); game.step(puzzle.path[1]); game.hint()
        date = date.addingTimeInterval(12)
        let route = game.route
        let hint = game.highlighted
        game.resetWithUndo()
        XCTAssertTrue(game.canUndoReset)
        XCTAssertTrue(game.route.isEmpty)
        XCTAssertEqual(game.hintsLeft, 2)
        date = date.addingTimeInterval(3)
        game.undoReset()
        XCTAssertEqual(game.route, route)
        XCTAssertEqual(game.highlighted, hint)
        XCTAssertEqual(game.hintsLeft, 2)
        XCTAssertEqual(game.elapsed(at: date), 12)
        let restored = GameModel(defaults: defaults, now: { date })
        await restored.startInitialGame()
        XCTAssertEqual(restored.route, route)
        XCTAssertEqual(restored.hintsLeft, 2)
        game.resetWithUndo()
        date = date.addingTimeInterval(9)
        game.undoReset()
        XCTAssertTrue(game.route.isEmpty)
        XCTAssertFalse(game.canUndoReset)
        game.step(puzzle.path[0]); game.resetWithUndo(); game.step(puzzle.path[0])
        game.undoReset()
        XCTAssertFalse(game.canUndoReset)
        XCTAssertEqual(game.route, [puzzle.path[0]])
        game.resetWithUndo()
        await game.load(.easy, seed: 1001)
        game.undoReset()
        XCTAssertTrue(game.route.isEmpty)
        XCTAssertFalse(game.canUndoReset)
    }

    @MainActor
    func testGuideOfferMatchesRewardAndExplainsWrongTurnCorrection() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        for _ in 0..<3 { game.hint(); game.reset() }
        for index in 1..<puzzle.path.count {
            let previous = puzzle.path[index - 1]
            if let wrong = puzzle.path.first(where: {
                previous.isAdjacent(to: $0) && !puzzle.path.prefix(index).contains($0) &&
                $0 != puzzle.path[index] && (puzzle.clues[$0] == nil || puzzle.clues[$0] == index + 1)
            }) {
                for cell in puzzle.path.prefix(index) { game.step(cell) }
                game.step(wrong)
                let countBefore = game.guidedIndices.count
                let offer = game.guideOfferText
                XCTAssertTrue(offer.contains("分岐点（\(index)マス目）"))
                XCTAssertEqual(game.guideCorrectionCell, previous)
                XCTAssertEqual(game.route.last, wrong, "The offer must not change the route before consent")
                let cancelled = try XCTUnwrap(game.beginSuperHintReward())
                game.cancelSuperHintReward(cancelled)
                XCTAssertEqual(game.route.last, wrong)
                XCTAssertTrue(game.earnSuperHint(try XCTUnwrap(game.beginSuperHintReward())))
                XCTAssertTrue(offer.contains("次の\(game.guidedIndices.count - countBefore)マス"))
                XCTAssertEqual(game.route, Array(puzzle.path.prefix(index)))
                XCTAssertEqual(game.correctionCell, previous)
                XCTAssertTrue(game.message?.contains("戻しました") == true)
                game.step(puzzle.path[index])
                XCTAssertNil(game.correctionCell)
                return
            }
        }
        XCTFail("Fixture must contain a legal wrong turn")
    }

    @MainActor
    func testGuideReplayNeverConnectsAcrossUnpurchasedGapAndMigratesOldReward() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        for _ in 0..<3 { game.hint(); game.reset() }
        XCTAssertTrue(game.earnSuperHint(try XCTUnwrap(game.beginSuperHintReward())))
        let firstEnd = try XCTUnwrap(game.guidePreview.last)
        for index in 0...(firstEnd + 3) { game.step(puzzle.path[index]) }
        XCTAssertTrue(game.earnSuperHint(try XCTUnwrap(game.beginSuperHintReward())))
        game.reset()
        game.replayGuide()
        XCTAssertEqual(game.guidePreview, Array(0...firstEnd))
        for index in 0...firstEnd { game.step(puzzle.path[index]) }
        let gapOffer = game.guideOfferText
        XCTAssertTrue(game.earnSuperHint(try XCTUnwrap(game.beginSuperHintReward())))
        XCTAssertTrue(gapOffer.contains("次の\(game.guidePreview.count - 1)マス"))
        game.reset()

        // Old builds stored only the all-answer entitlement, not purchased sections.
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(defaults.data(forKey: "hitofude.session.v1"))) as? [String: Any])
        legacy.removeValue(forKey: "guidedIndices")
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: "hitofude.session.v1")
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertFalse(restored.canRequestSuperHint)
        restored.replayGuide()
        XCTAssertEqual(restored.guidePreview, Array(0...6))
        XCTAssertEqual(restored.guidedIndices.count, puzzle.path.count - 1)
    }

    @MainActor
    func testRewardedGuideRevealsShortSectionsAndAllowsMoreAdsAfterFollowing() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        for _ in 0..<3 { game.hint(); game.reset() }
        var rewards = 0
        while !game.isFinished {
            let correct = game.route.count
            let start = max(1, correct)
            let clueEnd = try XCTUnwrap(puzzle.clues.values.map { $0 - 1 }.filter { $0 >= start }.min())
            let expectedEnd = min(clueEnd, start + 5)
            let token = try XCTUnwrap(game.beginSuperHintReward())
            XCTAssertTrue(game.earnSuperHint(token))
            rewards += 1
            XCTAssertEqual(game.guidePreview, Array((start - 1)...expectedEnd))
            XCTAssertLessThanOrEqual(game.guidePreview.count, 7) // Anchor plus at most six new cells.
            XCTAssertNil(game.beginSuperHintReward(), "Replaying a purchased section must not ask for another ad")
            let paid = game.guidedIndices
            game.replayGuide()
            XCTAssertEqual(game.guidedIndices, paid)
            for index in correct...expectedEnd { game.step(puzzle.path[index]) }
        }
        XCTAssertGreaterThan(rewards, 1)
        XCTAssertNil(game.best)
        game.reset()
        XCTAssertTrue(game.canReplayGuide)
        XCTAssertFalse(game.canRequestSuperHint)
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.guidedIndices, game.guidedIndices)
        restored.replayGuide()
        XCTAssertLessThanOrEqual(restored.guidePreview.count, 7)
        XCTAssertEqual(restored.hintsLeft, 0)
        await restored.load(.easy, seed: 1001)
        XCTAssertTrue(restored.guidedIndices.isEmpty)
        XCTAssertTrue(restored.guidePreview.isEmpty)
    }

    @MainActor
    func testRestartPreservesHintBudgetAndRewardAcrossRelaunch() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        XCTAssertNil(game.beginSuperHintReward())
        for remaining in [2, 1, 0] {
            game.hint()
            game.reset()
            XCTAssertEqual(game.hintsLeft, remaining)
        }
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.hintsLeft, 0)
        XCTAssertFalse(restored.superHintUnlocked)
        let cancelled = try XCTUnwrap(restored.beginSuperHintReward())
        restored.cancelSuperHintReward(cancelled)
        XCTAssertFalse(restored.earnSuperHint(cancelled))
        let stale = try XCTUnwrap(restored.beginSuperHintReward())
        restored.reset()
        XCTAssertFalse(restored.earnSuperHint(stale))
        let token = try XCTUnwrap(restored.beginSuperHintReward())
        XCTAssertNil(restored.beginSuperHintReward())
        restored.setActive(false)
        XCTAssertTrue(restored.earnSuperHint(token))
        XCTAssertFalse(restored.earnSuperHint(token))
        restored.reset()
        XCTAssertTrue(restored.superHintUnlocked)
        let rewarded = GameModel(defaults: defaults)
        await rewarded.startInitialGame()
        XCTAssertTrue(rewarded.superHintUnlocked)
        XCTAssertEqual(rewarded.hintsLeft, 0)
        let puzzle = try XCTUnwrap(rewarded.puzzle)
        for cell in puzzle.path { rewarded.step(cell) }
        XCTAssertTrue(rewarded.isFinished)
        XCTAssertNil(rewarded.best)
        XCTAssertNil(rewarded.challenge)
        XCTAssertTrue(rewarded.shareText.contains("道案内使用"))
        XCTAssertTrue(rewarded.shareText.hasSuffix("\n#ヒトフデ @MinnanoIdeaGame"))
        await rewarded.load(.easy, seed: 1001)
        XCTAssertEqual(rewarded.hintsLeft, 3)
        XCTAssertFalse(rewarded.superHintUnlocked)
        XCTAssertFalse(rewarded.earnSuperHint(token))
    }

    @MainActor
    func testHintCannotBeSpentTwiceAndSurvivesRelaunch() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        game.hint(); game.hint()
        XCTAssertEqual(game.hintsLeft, 2)
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        let puzzle = try XCTUnwrap(restored.puzzle)
        restored.hint()
        XCTAssertEqual(restored.hintsLeft, 2)
        XCTAssertEqual(restored.highlighted, puzzle.path[1])
        XCTAssertEqual(restored.hintNumber, 2)
        XCTAssertTrue(restored.message?.contains("2マス目") == true)
        restored.step(puzzle.path[0]); restored.hint()
        XCTAssertEqual(restored.highlighted, puzzle.path[1])
        XCTAssertEqual(restored.hintsLeft, 2)
        restored.step(puzzle.path[1])
        XCTAssertNil(restored.highlighted)
        restored.hint(); restored.hint()
        XCTAssertEqual(restored.hintsLeft, 1)
        XCTAssertEqual(restored.highlighted, puzzle.path[2])
        restored.step(puzzle.path[2]); restored.hint()
        XCTAssertEqual(restored.hintsLeft, 0)
        XCTAssertEqual(restored.highlighted, puzzle.path[3])
        restored.step(puzzle.path[3])
        XCTAssertNil(restored.highlighted)
    }

    @MainActor
    func testOneHintRepairsWrongTurnAndShowsNextCell() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        for index in 1..<puzzle.path.count {
            let previous = puzzle.path[index - 1]
            if let wrong = puzzle.path.first(where: {
                previous.isAdjacent(to: $0) && !puzzle.path.prefix(index).contains($0) &&
                $0 != puzzle.path[index] && (puzzle.clues[$0] == nil || puzzle.clues[$0] == index + 1)
            }) {
                for cell in puzzle.path.prefix(index) { game.step(cell) }
                game.step(wrong)
                XCTAssertEqual(game.route.last, wrong)
                game.hint()
                XCTAssertEqual(game.route, Array(puzzle.path.prefix(index)))
                XCTAssertEqual(game.highlighted, puzzle.path[index])
                XCTAssertEqual(game.hintsLeft, 2)
                XCTAssertTrue(game.message?.contains("戻しました") == true)
                return
            }
        }
        XCTFail("Fixture must contain a legal wrong turn")
    }

    @MainActor
    func testRandomPlaySurvivesGenerationFailureAndRestoresTheRealSeed() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults,
            prefetch: { _, _ in throw PuzzleGenerator.Failure.invalid },
            generate: { _, _ in throw PuzzleGenerator.Failure.invalid })
        for mode in [GameMode.easy, .medium, .hard, .oni] {
            var seeds = Set<UInt32>()
            for _ in 0..<16 {
                await game.load(mode)
                await game.preparationTask?.value
                let puzzle = try XCTUnwrap(game.puzzle)
                XCTAssertEqual(puzzle.size, mode.size)
                XCTAssertNil(game.message)
                XCTAssertFalse(game.isLoading)
                XCTAssertTrue(seeds.insert(game.seed).inserted)
                let shared = try PuzzleGenerator.generate(mode: mode, seed: game.seed, timeoutMilliseconds: 0)
                XCTAssertEqual(puzzle.path, shared.path)
                XCTAssertEqual(puzzle.clues, shared.clues)
            }
        }
        let puzzle = try XCTUnwrap(game.puzzle)
        game.step(puzzle.path[0])
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.seed, game.seed)
        XCTAssertEqual(restored.mode, .oni)
        XCTAssertEqual(restored.route, game.route)
        XCTAssertEqual(restored.puzzle?.clues, puzzle.clues)
    }

    @MainActor
    func testPreparedNextPuzzleIsUsedAndExplicitChallengesAreNotReplaced() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefetched = try PuzzleGenerator.generate(mode: .easy, seed: 1001, timeoutMilliseconds: 0)
        let date = Date(timeIntervalSince1970: 1700000000)
        let game = GameModel(defaults: defaults, now: { date },
            prefetch: { _, _ in prefetched },
            generate: { _, _ in throw PuzzleGenerator.Failure.invalid })
        await game.load(.easy)
        XCTAssertEqual(game.puzzle?.size, 5)
        await game.preparationTask?.value
        await game.load(.easy)
        XCTAssertEqual(game.puzzle?.path, prefetched.path) // Injected result proves cache consumption.
        await game.preparationTask?.value
        let challenge = Challenge(mode: .oni, seed: 42, seconds: 30)
        await game.load(.oni, seed: challenge.seed, rival: challenge)
        XCTAssertNil(game.puzzle)
        XCTAssertEqual(game.seed, challenge.seed)
        XCTAssertEqual(game.rival, challenge)
        XCTAssertNotNil(game.message)
        await game.load(.daily)
        XCTAssertNil(game.puzzle)
        XCTAssertEqual(game.seed, GameMode.dailySeed(date: date))
    }

    @MainActor
    func testGenerationFailurePreservesSavedGameAndAllowsRecovery() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults, generate: { mode, seed in
            if mode == .oni { throw PuzzleGenerator.Failure.invalid }
            return try PuzzleGenerator.generate(mode: mode, seed: seed)
        })
        await game.load(.tutorial)
        game.step(Puzzle.tutorial.path[0])
        let saved = defaults.data(forKey: "hitofude.session.v1")
        await game.load(.oni, seed: 1000)
        XCTAssertFalse(game.isLoading)
        XCTAssertNil(game.puzzle)
        XCTAssertNotNil(game.message)
        XCTAssertEqual(defaults.data(forKey: "hitofude.session.v1"), saved)
        let restored = GameModel(defaults: defaults)
        await restored.startInitialGame()
        XCTAssertEqual(restored.route, [Puzzle.tutorial.path[0]])
        await game.load(.easy, seed: 1000)
        XCTAssertNotNil(game.puzzle)
        XCTAssertNil(game.message)
    }

    @MainActor
    func testGuidanceTracksUndoAndCompletion() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.tutorial)
        XCTAssertEqual(game.nextClue, 1)
        for cell in Puzzle.tutorial.path.prefix(4) { game.step(cell) }
        XCTAssertTrue(game.guidance.contains("いま4マス目"))
        XCTAssertTrue(game.guidance.contains("7番目"))
        game.undo()
        XCTAssertTrue(game.guidance.contains("いま3マス目"))
        XCTAssertTrue(game.guidance.contains("7番目"))
        for cell in Puzzle.tutorial.path.dropFirst(3) { game.step(cell) }
        XCTAssertNil(game.nextClue)
        XCTAssertEqual(game.guidance, "すべてのマスが、一本の線に。")
    }

    func testFastStrokeIncludesIntermediateCellsAndBreaksOutsideBoard() {
        var trace = BoardTrace()
        XCTAssertEqual(trace.cells(to: CGPoint(x: 50, y: 50), width: 400, size: 4), [Cell(row: 0, column: 0)])
        XCTAssertEqual(trace.cells(to: CGPoint(x: 350, y: 50), width: 400, size: 4), (0...3).map { Cell(row: 0, column: $0) })
        XCTAssertEqual(trace.cells(to: CGPoint(x: 150, y: 50), width: 400, size: 4), [3,2,1].map { Cell(row: 0, column: $0) })
        XCTAssertTrue(trace.cells(to: CGPoint(x: -20, y: 50), width: 400, size: 4).isEmpty)
        XCTAssertEqual(trace.cells(to: CGPoint(x: 350, y: 50), width: 400, size: 4), [Cell(row: 0, column: 3)])
        trace.reset()
        XCTAssertEqual(trace.cells(to: CGPoint(x: 50, y: 350), width: 400, size: 4), [Cell(row: 3, column: 0)])
    }

    func testGenerationBudgetCanExpireWithoutPoisoningNextRequest() throws {
        let context = try XCTUnwrap(JSContext())
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Generator", withExtension: "js"))
        context.evaluateScript(try String(contentsOf: url, encoding: .utf8))
        context.evaluateScript("nativePuzzle(8,'hard',4000,0)") // A seed outside the prepared bank.
        XCTAssertNotNil(context.exception)
        context.exception = nil
        let result = context.evaluateScript("nativePuzzle(5,'easy',1000)")
        XCTAssertNil(context.exception)
        XCTAssertNotNil(result?.toString())
    }

    func testBundledAnalyticsDefaultsDisableAutomaticCollection() throws {
        for key in ["FIREBASE_ANALYTICS_COLLECTION_ENABLED", "GOOGLE_ANALYTICS_IDFV_COLLECTION_ENABLED",
                    "FirebaseAutomaticScreenReportingEnabled", "GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_PERSONALIZATION_SIGNALS"] {
            let value = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: key), key)
            if let number = value as? NSNumber { XCTAssertFalse(number.boolValue, key) }
            else if let string = value as? NSString { XCTAssertFalse(string.boolValue, key) }
            else { XCTFail("Unexpected setting type: \(key)") }
        }
    }

    @MainActor
    func testAnalyticsRequiresOptInAndStopsImmediatelyWhenDisabled() throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let client = TestAnalyticsClient()
        let analytics = PlayAnalytics(defaults: defaults, client: client)
        analytics.record(.start, parameters: [:])
        XCTAssertTrue(client.events.isEmpty)
        XCTAssertEqual(client.enables, 0)
        analytics.setEnabled(true)
        analytics.record(.start, parameters: ["mode": "easy"])
        XCTAssertEqual(client.events.map { $0.0 }, ["puzzle_start"])
        XCTAssertEqual(client.enables, 1)
        analytics.setEnabled(true)
        XCTAssertEqual(client.enables, 1)
        let relaunched = PlayAnalytics(defaults: defaults, client: client)
        XCTAssertTrue(relaunched.enabled)
        relaunched.setEnabled(false)
        relaunched.record(.complete, parameters: [:])
        XCTAssertEqual(client.resets, 1)
        XCTAssertEqual(client.events.count, 1)
        XCTAssertFalse(PlayAnalytics(defaults: defaults, client: client).enabled)
    }

    @MainActor
    func testUnconfiguredAnalyticsCannotBeEnabled() throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let client = TestAnalyticsClient()
        client.available = false
        let analytics = PlayAnalytics(defaults: defaults, client: client)
        analytics.setEnabled(true)
        analytics.record(.start, parameters: [:])
        XCTAssertFalse(analytics.enabled)
        XCTAssertEqual(client.enables, 0)
        XCTAssertTrue(client.events.isEmpty)
    }

    @MainActor
    func testAnalyticsDistinguishesMenuBackgroundRestartAndClear() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var date = Date(timeIntervalSince1970: 1000)
        let recorder = TestPlayRecorder()
        let game = GameModel(defaults: defaults, now: { date }, analytics: recorder)
        await game.load(.easy, seed: 1000)
        let puzzle = try XCTUnwrap(game.puzzle)
        game.hint(); game.hint()
        game.step(puzzle.path[0]); game.step(puzzle.path[1])
        XCTAssertEqual(recorder.events.filter { $0.0 == .start }.count, 1)
        XCTAssertEqual(recorder.events.filter { $0.0 == .hint }.count, 1)
        date = date.addingTimeInterval(5)
        game.setActive(false, reason: "menu"); game.setActive(false, reason: "menu")
        game.setActive(false, reason: "background"); game.setActive(false, reason: "background")
        date = date.addingTimeInterval(3600)
        game.setActive(true); game.setActive(true)
        let pauses = recorder.events.filter { $0.0 == .pause }
        XCTAssertEqual(pauses.compactMap { $0.1["reason"] as? String }, ["menu", "background"])
        XCTAssertEqual(recorder.events.filter { $0.0 == .resume }.count, 1)
        XCTAssertEqual(game.elapsed(at: date), 5)
        for cell in puzzle.path.dropFirst(2) { game.step(cell) }
        let result = try XCTUnwrap(recorder.events.first { $0.0 == .complete }?.1)
        XCTAssertEqual(result["elapsed_seconds"] as? Int, 5)
        XCTAssertEqual(result["progress_bucket"] as? Int, 100)
        XCTAssertEqual(result["hints_used"] as? Int, 1)
        XCTAssertEqual(result["completed"] as? Int, 1)
        XCTAssertNil(result["seed"])
        XCTAssertNil(result["route"])
        await game.load(.easy, seed: 1001)
        XCTAssertFalse(recorder.events.contains { $0.0 == .leave })
        let next = try XCTUnwrap(game.puzzle)
        game.step(next.path[0]); game.reset()
        XCTAssertEqual(recorder.events.filter { $0.0 == .restart }.count, 1)
        game.step(next.path[0]); await game.load(.medium, seed: 1000)
        XCTAssertEqual(recorder.events.filter { $0.0 == .leave }.count, 1)
    }

    @MainActor
    func testAnalyticsCapturesLeavingBeforeFirstMove() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let recorder = TestPlayRecorder()
        let game = GameModel(defaults: defaults, analytics: recorder)
        await game.load(.tutorial)
        game.setActive(false)
        let pause = try XCTUnwrap(recorder.events.first { $0.0 == .pause }?.1)
        XCTAssertEqual(pause["started"] as? Int, 0)
        XCTAssertEqual(pause["progress_bucket"] as? Int, 0)
        XCTAssertFalse(recorder.events.contains { $0.0 == .start })
        game.setActive(true)
        await game.load(.easy, seed: 1000)
        XCTAssertEqual(recorder.events.filter { $0.0 == .leave }.count, 1)
    }

    @MainActor
    func testAnalyticsAttemptSurvivesRestoreAndOldSaveRemainsCompatible() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let recorder = TestPlayRecorder()
        let game = GameModel(defaults: defaults, analytics: recorder)
        await game.load(.tutorial)
        game.step(Puzzle.tutorial.path[0])
        let startID = try XCTUnwrap(recorder.events.first { $0.0 == .start }?.1["attempt_id"] as? String)
        let restored = GameModel(defaults: defaults, analytics: recorder)
        await restored.startInitialGame()
        let restoreID = try XCTUnwrap(recorder.events.first { $0.0 == .restored }?.1["attempt_id"] as? String)
        XCTAssertEqual(startID, restoreID)
        XCTAssertEqual(recorder.events.filter { $0.0 == .start }.count, 1)
        let saved = try XCTUnwrap(defaults.data(forKey: "hitofude.session.v1"))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        object.removeValue(forKey: "attemptID")
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: "hitofude.session.v1")
        let legacy = GameModel(defaults: defaults, analytics: recorder)
        await legacy.startInitialGame()
        XCTAssertEqual(legacy.route, game.route)
        XCTAssertEqual(legacy.seed, game.seed)
    }

    @MainActor
    func testFeedbackContainsReproductionContextWithoutAnalyticsIdentifier() async throws {
        let name = "hitofude-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let game = GameModel(defaults: defaults)
        await game.load(.easy, seed: 1000)
        XCTAssertTrue(game.feedbackContext.contains("seed：1000"))
        XCTAssertTrue(game.feedbackContext.contains("進捗：0/25"))
        XCTAssertFalse(game.feedbackContext.contains("attempt_id"))
    }

}


@MainActor
private final class TestAnalyticsClient: AnalyticsClient {
    var available = true
    var enables = 0
    var resets = 0
    var events: [(String, [String: Any])] = []
    func enable() { enables += 1 }
    func disableAndReset() { resets += 1 }
    func log(_ name: String, parameters: [String: Any]) { events.append((name, parameters)) }
}

@MainActor
private final class TestPlayRecorder: PlayEventRecording {
    var events: [(PlayEvent, [String: Any])] = []
    func record(_ event: PlayEvent, parameters: [String: Any]) { events.append((event, parameters)) }
}

@MainActor
private final class TestSoundOutput: SoundOutput {
    var playCount = 0
    var stopCount = 0
    func play(_ sound: GameSound) { playCount += 1 }
    func stop() { stopCount += 1 }
}

@MainActor
private final class TestGameSounds: GameSoundPlaying {
    var events: [GameSound] = []
    var stops = 0
    func play(_ sound: GameSound) { events.append(sound) }
    func stop() { stops += 1 }
}

private final class CountingSessionDefaults: UserDefaults, @unchecked Sendable {
    var sessionWrites = 0
    override func set(_ value: Any?, forKey defaultName: String) {
        if defaultName == "hitofude.session.v1" { sessionWrites += 1 }
        super.set(value, forKey: defaultName)
    }
}

@MainActor
private final class TestAdConsent: AdConsentProviding {
    var refreshSucceeds = true
    var suspendRefresh = false
    var resumeRefresh: CheckedContinuation<Bool, Never>?
    var formCount = 0
    var failForm = false
    var canRequestAds = false
    var requiresPrivacyOptions = true
    func refresh() async -> Bool {
        if suspendRefresh { return await withCheckedContinuation { resumeRefresh = $0 } }
        return refreshSucceeds
    }
    func presentIfRequired() async throws {
        formCount += 1
        if failForm { throw NSError(domain: "TestConsent", code: 1) }
    }
    func presentPrivacyOptions() async throws { formCount += 1 }
}

final class LetterLinkTests: XCTestCase {
    private func link(text: String = "いつもありがとう", version: Int = 2, prefix: String = "https://minnano-idea.github.io/hitofude/letter.html") throws -> URL {
        let data = try JSONSerialization.data(withJSONObject: ["v":version,"text":text,"from":"友だち","puzzle":2])
        let payload = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return try XCTUnwrap(URL(string: prefix + "#letter=" + payload))
    }
    func testHTTPSAndAppLinksKeepTheWholeLetter() throws {
        for prefix in ["https://minnano-idea.github.io/hitofude/letter.html",
                       "https://koheisuzuk25252525.github.io/hitofude/letter.html", "hitofude://letter"] {
            let source = try link(text: "いつもありがとう。また遊びに行こうね。", prefix: prefix)
            let destination = try XCTUnwrap(LetterDestination(url: source))
            XCTAssertEqual(destination.webURL.fragment, source.fragment)
            // Old letters open on the new public page.
            XCTAssertEqual(destination.webURL.host, "minnano-idea.github.io")
            XCTAssertEqual(destination.webURL.path, "/hitofude/letter.html")
            XCTAssertEqual(URLComponents(url: destination.webURL, resolvingAgainstBaseURL: false)?.queryItems, [URLQueryItem(name: "inApp", value: "1")])
        }
        XCTAssertNotNil(LetterDestination(url: try link(version: 1)))
    }
    func testRejectsOtherRoutesAndMalformedPayloads() throws {
        for prefix in ["https://example.com/hitofude/letter.html", "http://koheisuzuk25252525.github.io/hitofude/letter.html", "hitofude://other", "https://koheisuzuk25252525.github.io/other.html",
                       "http://minnano-idea.github.io/hitofude/letter.html", "https://minnano-idea.github.io/other.html",
                       "https://minnano-idea.github.io.evil.example/hitofude/letter.html"] {
            XCTAssertNil(LetterDestination(url: try link(prefix: prefix)))
        }
        for value in ["hitofude://letter", "hitofude://letter#letter=broken", "hitofude://letter#letter=" + String(repeating: "a", count: 8200)] {
            XCTAssertNil(LetterDestination(url: try XCTUnwrap(URL(string: value))))
        }
        XCTAssertNil(LetterDestination(url: try link(text: "")))
        XCTAssertNil(LetterDestination(url: try link(version: 3)))
        XCTAssertNil(LetterDestination(url: try link(text: "あ\nい")))
        XCTAssertNil(LetterDestination(url: try link(text: String(repeating: "あ", count: 10), version: 1)))
    }
}

final class PublicLinkTests: XCTestCase {
    func testPublicPagesUseTheGameSite() {
        XCTAssertEqual(HitofudeLinks.privacy.absoluteString, "https://minnano-idea.github.io/hitofude/privacy.html")
        XCTAssertEqual(HitofudeLinks.support.absoluteString, "https://minnano-idea.github.io/hitofude/support.html")
        XCTAssertEqual(LetterDestination.compose.webURL.absoluteString, "https://minnano-idea.github.io/hitofude/letter.html?inApp=1")
        XCTAssertEqual(HitofudeLinks.feedbackForm.absoluteString, "https://docs.google.com/forms/d/e/1FAIpQLSfTL588xw2OuYpiyKbB4_TfbRErp8OAjiPblSyufe8CBvb3hA/viewform")
    }

    func testFeedbackIsPostedToTheGameForm() throws {
        let report = FeedbackSubmission.report(category: "操作しづらい", note: "  止まった & 戻れない+?  \n", context: "ヒトフデ 1.0 (9)\nseed：1011")
        XCTAssertEqual(report, "【操作しづらい】\n止まった & 戻れない+?\n\nヒトフデ 1.0 (9)\nseed：1011")
        let request = FeedbackSubmission.request(category: "操作しづらい", report: report)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://docs.google.com/forms/d/e/1FAIpQLSfTL588xw2OuYpiyKbB4_TfbRErp8OAjiPblSyufe8CBvb3hA/formResponse")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded; charset=utf-8")
        let body = try XCTUnwrap(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        let fields = Dictionary(uniqueKeysWithValues: body.split(separator: "&").map { pair -> (String, String) in
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return (parts[0], parts[1].removingPercentEncoding ?? "")
        })
        XCTAssertEqual(fields.count, 2, "only the kind and the report are sent")
        XCTAssertEqual(fields["entry.2030270071"], "感想・要望")
        XCTAssertEqual(fields["entry.1118396314"], report)
        XCTAssertFalse(body.contains("+"), "a plus sign must stay a plus sign, not become a space")
    }

    func testFeedbackKindsMatchTheFormChoices() {
        XCTAssertEqual(FeedbackSubmission.formKind("不具合"), "不具合")
        XCTAssertEqual(FeedbackSubmission.formKind("操作しづらい"), "感想・要望")
        XCTAssertEqual(FeedbackSubmission.formKind("難しすぎる"), "感想・要望")
        XCTAssertEqual(FeedbackSubmission.formKind("よかった"), "感想・要望")
        XCTAssertEqual(FeedbackSubmission.formKind("その他"), "その他")
    }
}
