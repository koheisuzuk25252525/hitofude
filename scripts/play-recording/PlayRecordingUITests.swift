import XCTest

/// 収録専用の UI テスト。「きょうの1問」を選び、盤面の読み上げラベルから
/// 手がかりを読み取って答えを計算し、隣り合うマスを指でなぞるように解く。
///
/// このファイルは収録のときだけ、取り出したソースのコピーに足される。
/// アプリ本体（ios/Hitofude）のコードには依存しない。
final class PlayRecordingUITests: XCTestCase {
    private struct BoardCell: Hashable {
        let row: Int
        let column: Int
    }

    private struct Board {
        let size: Int
        let clues: [BoardCell: Int]
        let centers: [BoardCell: CGPoint]
        let cellSide: CGFloat
    }

    @MainActor
    func testSolveDailyPuzzle() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        // 説明画面は UserDefaults を起動引数で上書きして飛ばす（アプリのコードは変えない）。
        let onboardingDone = Data(#"{"stage":2,"progress":0}"#.utf8)
            .map { String(format: "%02x", $0) }.joined()
        app.launchArguments = [
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP",
            "-hitofude.tutorialCompleted", "YES",
            "-hitofude.onboarding.v2.stage", "<\(onboardingDone)>",
        ]
        // 「きょうの1問」は端末の日付で決まる。クラウドの Mac は UTC なので日本時間にそろえる。
        app.launchEnvironment["TZ"] = "Asia/Tokyo"
        app.launch()

        let selector = app.descendants(matching: .any).matching(identifier: "difficulty-selector").firstMatch
        if !selector.waitForExistence(timeout: 40) {
            capture("99-failure-launch")
            XCTFail("ゲーム画面が出ませんでした（説明画面を飛ばせなかった可能性があります）")
            return
        }
        waitUntil(timeout: 30, "難易度ボタンが押せるようになるのを待つ") { selector.isEnabled }

        selector.tap()
        var daily = app.buttons["mode-daily"]
        if !daily.waitForExistence(timeout: 5) { daily = app.buttons["きょうの1問"] }
        XCTAssertTrue(daily.waitForExistence(timeout: 5), "「きょうの1問」のボタンが見つかりません")
        daily.tap()

        let board = try readDailyBoard(app: app, selector: selector)
        let path = try XCTUnwrap(Self.solve(board), "答えを計算できませんでした")
        XCTAssertEqual(path.count, board.size * board.size)
        mark("solved", ["size": board.size, "clues": board.clues.count])

        // 録画の頭に、まっさらな盤面を少し見せる。
        pause(1.2)
        mark("start")
        capture("01-before")

        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        func point(_ cell: BoardCell) -> XCUICoordinate {
            let center = board.centers[cell]!
            return origin.withOffset(CGVector(dx: center.x, dy: center.y))
        }
        // 1マスあたり約0.2秒で進む速さ。
        let velocity = XCUIGestureVelocity(rawValue: max(150, board.cellSide * 5))
        var capturedMidway = false
        var index = 0
        while index < path.count - 1 {
            // まっすぐ進めるところは、1回のなぞりでまとめて進む。
            let dr = path[index + 1].row - path[index].row
            let dc = path[index + 1].column - path[index].column
            var end = index + 1
            while end + 1 < path.count,
                  path[end + 1].row - path[end].row == dr,
                  path[end + 1].column - path[end].column == dc { end += 1 }
            point(path[index]).press(forDuration: 0.08, thenDragTo: point(path[end]),
                                     withVelocity: velocity, thenHoldForDuration: 0.08)
            index = end
            if !capturedMidway && index + 1 >= path.count / 2 && index < path.count - 1 {
                capturedMidway = true
                capture("02-midway")
            }
        }

        if !app.staticTexts["ひと筆、完成！"].waitForExistence(timeout: 15) {
            capture("99-failure-not-cleared")
            XCTFail("最後までなぞっても、クリアの画面が出ませんでした")
            return
        }
        XCTAssertTrue(app.buttons["completion-next-puzzle"].waitForExistence(timeout: 5))
        // クリアの演出が落ち着いてから写す。
        pause(1.8)
        capture("03-clear")
        // 動画の終わりに、クリア画面を少し長めに残す。
        pause(2.5)
        mark("end")
    }

    // MARK: - 盤面の読み取り

    /// 「3行2列、数字7」「1行1列、空白」のようなラベルから盤面を組み立てる。
    @MainActor
    private func readDailyBoard(app: XCUIApplication, selector: XCUIElement) throws -> Board {
        let pattern = try NSRegularExpression(pattern: #"^(\d+)行(\d+)列、(?:数字(\d+))?"#)
        let deadline = Date().addingTimeInterval(40)
        var lastProblem = "まだ読み取っていません"
        while Date() < deadline {
            if selector.isEnabled, (selector.value as? String) == "きょうの1問" {
                var clues: [BoardCell: Int] = [:]
                var frames: [BoardCell: CGRect] = [:]
                var stack = [try app.snapshot()]
                while let node = stack.popLast() {
                    stack.append(contentsOf: node.children)
                    guard node.elementType == .button else { continue }
                    let label = node.label
                    let range = NSRange(label.startIndex..., in: label)
                    guard let match = pattern.firstMatch(in: label, range: range),
                          let row = Int(label[Range(match.range(at: 1), in: label)!]),
                          let column = Int(label[Range(match.range(at: 2), in: label)!]) else { continue }
                    let cell = BoardCell(row: row - 1, column: column - 1)
                    frames[cell] = node.frame
                    if let clueRange = Range(match.range(at: 3), in: label), let value = Int(label[clueRange]) {
                        clues[cell] = value
                    }
                }
                let size = Int(Double(frames.count).squareRoot().rounded())
                if size >= 4, size * size == frames.count, clues.values.contains(1),
                   frames.keys.allSatisfy({ (0..<size).contains($0.row) && (0..<size).contains($0.column) }) {
                    let side = frames.values.map { min($0.width, $0.height) }.min() ?? 40
                    return Board(size: size, clues: clues,
                                 centers: frames.mapValues { CGPoint(x: $0.midX, y: $0.midY) },
                                 cellSide: side)
                }
                lastProblem = "マスを\(frames.count)個、手がかりを\(clues.count)個読み取りました"
            } else {
                lastProblem = "きょうの1問への切り替えを待っています"
            }
            pause(0.5)
        }
        capture("99-failure-board")
        throw NSError(domain: "PlayRecording", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "盤面を読み取れませんでした：\(lastProblem)"])
    }

    // MARK: - 答えの計算

    /// 手がかりの数字どおりの順番で、全マスを1回ずつ通る道を深さ優先で探す。
    private static func solve(_ board: Board) -> [BoardCell]? {
        let n = board.size, total = n * n
        var cellFor: [Int: BoardCell] = [:]
        for (cell, value) in board.clues { cellFor[value] = cell }
        guard let start = cellFor[1] else { return nil }
        let clueValues = cellFor.keys.sorted()
        var visited = Set<BoardCell>([start])
        var path = [start]

        func neighbors(_ c: BoardCell) -> [BoardCell] {
            [(-1, 0), (1, 0), (0, -1), (0, 1)]
                .map { BoardCell(row: c.row + $0.0, column: c.column + $0.1) }
                .filter { (0..<n).contains($0.row) && (0..<n).contains($0.column) }
        }

        func search() -> Bool {
            if path.count == total { return true }
            let current = path.last!
            let order = path.count + 1 // 次に置くマスの順番（1始まり）
            // 次の手がかりまで、残りの手数で届かないなら打ち切る。
            if let nextValue = clueValues.first(where: { $0 >= order }), let target = cellFor[nextValue] {
                let distance = abs(target.row - current.row) + abs(target.column - current.column)
                if distance > nextValue - path.count { return false }
            }
            for next in neighbors(current) where !visited.contains(next) {
                if let value = board.clues[next], value != order { continue }
                if board.clues[next] == nil, let required = cellFor[order], required != next { continue }
                visited.insert(next); path.append(next)
                if search() { return true }
                visited.remove(next); path.removeLast()
            }
            return false
        }
        return search() ? path : nil
    }

    // MARK: - 補助

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        mark("screenshot", ["name": name])
    }

    /// 録画の切り出し位置を、収録スクリプトに時刻で知らせる。
    private func mark(_ name: String, _ extra: [String: Any] = [:]) {
        guard let path = ProcessInfo.processInfo.environment["HITOFUDE_RECORDING_MARKS"], !path.isEmpty else { return }
        var entry = extra
        entry["name"] = name
        entry["time"] = Date().timeIntervalSince1970
        guard var line = try? JSONSerialization.data(withJSONObject: entry) else { return }
        line.append(0x0A)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(line); try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: line)
        }
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval, _ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            pause(0.3)
        }
        XCTFail("時間切れ：\(what)")
    }
}
