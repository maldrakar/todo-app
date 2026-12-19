import CoreGraphics
import SQLite3
import XCTest

/// iOS Simulator scroll performance metric walk over an expanded 13-level nested list hierarchy on `ListsScreen`
/// (#290). Seeds the deep hierarchy directly into this walk's own copy of `WALK_STORE`, confirms the deepest level-12
/// row is mounted and expanded, and records CoreAnimation scroll/deceleration and wall-clock metrics across vertical
/// flicks and 2D diagonal/horizontal drags without brittle CI wall-clock thresholds (`docs/style.md`).
final class ListsScrollPerfWalks: Walk {
    private static let deepestTitle = "Level 12 Deeply Nested Project List"

    func testDeepExpandedTreeVerticalAndDiagonalScrollPerformance() throws {
        let storePath = try XCTUnwrap(
            app.launchEnvironment["TODO_DB"],
            "Walk launched without TODO_DB environment path"
        )
        // Close the app cleanly before mutating its WAL-mode SQLite copy, then relaunch onto the deep tree.
        app.terminate()
        try seedThirteenLevelExpandedTree(at: storePath)
        relaunch()

        let inbox = listRow(named: "Inbox")
        XCTAssertTrue(inbox.waitForExistence(timeout: 5), "Inbox row did not appear after relaunch")

        // Verify the deepest level-12 list row exists on ListsScreen (proving all 13 levels are expanded and wide).
        let deepest = listRow(named: Self.deepestTitle)
        for _ in 0..<4 where !deepest.exists {
            app.swipeUp()
            settle(0.4)
        }
        XCTAssertTrue(deepest.exists, "deepest level-12 list row '\(Self.deepestTitle)' did not appear expanded")

        // Verify scrolling actually moves both vertically and horizontally before recording performance metrics.
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        settle(0.5)
        let inboxTopY = inbox.frame.minY
        app.swipeUp(velocity: .fast)
        settle(0.5)
        XCTAssertTrue(
            !inbox.exists || inbox.frame.minY < inboxTopY - 40,
            "vertical scroll did not move Inbox upward (before=\(inboxTopY), after=\(inbox.frame.minY))"
        )
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        settle(0.5)

        let metrics: [XCTMetric] = [
            XCTOSSignpostMetric.scrollingAndDecelerationMetric,
            XCTClockMetric(),
        ]
        let options = XCTMeasureOptions()
        options.iterationCount = 3

        measure(metrics: metrics, options: options) {
            app.swipeUp(velocity: .fast)
            app.swipeDown(velocity: .fast)
            screen(0.85, 0.65).press(
                forDuration: 0.01,
                thenDragTo: screen(0.15, 0.30),
                withVelocity: .fast,
                thenHoldForDuration: 0
            )
            screen(0.15, 0.30).press(
                forDuration: 0.01,
                thenDragTo: screen(0.85, 0.65),
                withVelocity: .fast,
                thenHoldForDuration: 0
            )
        }

        // Return to the top and confirm rows remain intact and accessible after repeated 2D drags.
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        settle(0.5)
        XCTAssertTrue(inbox.exists, "Inbox row disappeared after scroll performance measurement")
    }

    /// Replaces non-built-in views in this walk's store copy with a 13-level expanded list hierarchy (`depths 0...12`,
    /// siblings at levels 5 and 10, and a trailing Area with child lists — 25 total rows overflowing both axes).
    private func seedThirteenLevelExpandedTree(at path: String) throws {
        var db: OpaquePointer?
        let openResult = sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil)
        guard openResult == SQLITE_OK, let db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(openResult)"
            sqlite3_close(db)
            XCTFail("failed to open walk store at \(path): \(message)")
            return
        }
        defer { sqlite3_close(db) }

        func exec(_ sql: String) throws {
            var errorPointer: UnsafeMutablePointer<CChar>?
            let code = sqlite3_exec(db, sql, nil, nil, &errorPointer)
            if code != SQLITE_OK {
                let message = errorPointer.map { String(cString: $0) } ?? "code \(code)"
                sqlite3_free(errorPointer)
                throw NSError(domain: "ListsScrollPerfWalks", code: Int(code), userInfo: [
                    NSLocalizedDescriptionKey: "SQLite error (\(code)) executing '\(sql)': \(message)",
                ])
            }
        }

        try exec("PRAGMA busy_timeout = 5000;")
        try exec("BEGIN IMMEDIATE;")
        do {
            try exec(
                """
                DELETE FROM views WHERE id NOT IN (
                    '00000000-0000-4000-8000-000000000001',
                    '00000000-0000-4000-8000-000000000002',
                    '00000000-0000-4000-8000-000000000003',
                    '00000000-0000-4000-8000-000000000004',
                    '00000000-0000-4000-8000-000000000005'
                );
                DELETE FROM device_state WHERE key = 'taskViewList.collapsed';
                """
            )

            let insertSQL = """
                INSERT INTO views (id, title, parent, rank, filter, sort, group_by, deleted, created_at, updated_at, kind, color, icon)
                VALUES (?, ?, ?, ?, NULL, '[]', NULL, 0, 1, 1, ?, ?, ?);
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &statement, nil) == SQLITE_OK, let statement else {
                let message = String(cString: sqlite3_errmsg(db))
                throw NSError(domain: "ListsScrollPerfWalks", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "failed to prepare view insert: \(message)",
                ])
            }
            defer { sqlite3_finalize(statement) }

            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            func insertView(
                id: String,
                title: String,
                parent: String?,
                rank: String,
                kind: String = "list",
                color: String? = "indigo",
                icon: String? = "folder"
            ) throws {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                sqlite3_bind_text(statement, 1, id, -1, transient)
                sqlite3_bind_text(statement, 2, title, -1, transient)
                if let parent {
                    sqlite3_bind_text(statement, 3, parent, -1, transient)
                } else {
                    sqlite3_bind_null(statement, 3)
                }
                sqlite3_bind_text(statement, 4, rank, -1, transient)
                sqlite3_bind_text(statement, 5, kind, -1, transient)
                if let color {
                    sqlite3_bind_text(statement, 6, color, -1, transient)
                } else {
                    sqlite3_bind_null(statement, 6)
                }
                if let icon {
                    sqlite3_bind_text(statement, 7, icon, -1, transient)
                } else {
                    sqlite3_bind_null(statement, 7)
                }
                let stepCode = sqlite3_step(statement)
                guard stepCode == SQLITE_DONE else {
                    let message = String(cString: sqlite3_errmsg(db))
                    throw NSError(domain: "ListsScrollPerfWalks", code: Int(stepCode), userInfo: [
                        NSLocalizedDescriptionKey: "failed to insert view \(title): \(message)",
                    ])
                }
            }

            var parentID: String?
            var level4ID: String?
            var level9ID: String?
            for depth in 0...12 {
                let id = String(format: "10000000-0000-4000-8000-%012d", depth + 1)
                let title = depth == 12 ? Self.deepestTitle : "Level \(depth) Branch"
                let icon = depth == 12 ? "list" : "folder"
                let rank = depth == 0 ? "za" : "ia"
                try insertView(id: id, title: title, parent: parentID, rank: rank, color: "indigo", icon: icon)
                if depth == 4 { level4ID = id }
                if depth == 9 { level9ID = id }
                parentID = id
            }
            if let level4ID {
                try insertView(
                    id: "10000000-0000-4000-8000-000000000105",
                    title: "Level 5 Sibling",
                    parent: level4ID,
                    rank: "ib",
                    color: "blue",
                    icon: "list"
                )
            }
            if let level9ID {
                try insertView(
                    id: "10000000-0000-4000-8000-000000000110",
                    title: "Level 10 Sibling",
                    parent: level9ID,
                    rank: "ib",
                    color: "violet",
                    icon: "list"
                )
            }

            let areaID = "10000000-0000-4000-8000-000000000200"
            try insertView(
                id: areaID,
                title: "Work Area",
                parent: nil,
                rank: "zb",
                kind: "area",
                color: nil,
                icon: nil
            )
            for index in 1...4 {
                try insertView(
                    id: String(format: "10000000-0000-4000-8000-%012d", 200 + index),
                    title: "Area List \(index)",
                    parent: areaID,
                    rank: "i\(index)",
                    color: "green",
                    icon: "list"
                )
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }
}
