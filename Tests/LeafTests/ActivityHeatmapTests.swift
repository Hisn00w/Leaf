import XCTest
@testable import Leaf

final class ActivityHeatmapTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func event(at date: Date) -> ActivityRecord {
        ActivityRecord(date: date, kind: .cleanup, title: "清理", detail: "", itemCount: 1, bytes: 1024, succeeded: true)
    }

    func testGridAlignsColumnsToFirstWeekday() {
        let grid = ActivityHeatmapBuilder.build(
            events: [],
            endingAt: day(2026, 3, 15),
            months: 1,
            calendar: calendar
        )
        for column in grid.columns {
            XCTAssertEqual(column.count, 7)
        }
        // A column is one week, so a row must hold a single weekday across
        // every column.
        for row in 0..<7 {
            let weekdays = Set(grid.columns.compactMap { column in
                column[row].flatMap { calendar.component(.weekday, from: $0.date) }
            })
            XCTAssertEqual(weekdays.count, 1, "row \(row) mixed weekdays")
        }
    }

    func testDailyCountsAndActiveDays() {
        let events = [
            event(at: day(2026, 3, 2)),
            event(at: day(2026, 3, 2)),
            event(at: day(2026, 3, 9))
        ]
        let grid = ActivityHeatmapBuilder.build(
            events: events,
            metric: .daily,
            endingAt: day(2026, 3, 15),
            months: 1,
            calendar: calendar
        )
        XCTAssertEqual(grid.totalActions, 3)
        XCTAssertEqual(grid.activeDays, 2)
        XCTAssertEqual(grid.peakValue, 2)

        let target = day(2026, 3, 2)
        let cell = grid.columns.flatMap { $0 }.compactMap { $0 }.first { calendar.isDate($0.date, inSameDayAs: target) }
        XCTAssertEqual(cell?.value, 2)
        XCTAssertEqual(cell?.dayCount, 2)
    }

    func testWeeklyViewRepeatsTheColumnTotal() {
        let events = [
            event(at: day(2026, 3, 2)),
            event(at: day(2026, 3, 4)),
            event(at: day(2026, 3, 11))
        ]
        let grid = ActivityHeatmapBuilder.build(
            events: events,
            metric: .weekly,
            endingAt: day(2026, 3, 15),
            months: 1,
            calendar: calendar
        )
        let weekOfFirst = grid.columns.flatMap { $0 }.compactMap { $0 }
            .first { calendar.isDate($0.date, inSameDayAs: day(2026, 3, 2)) }
        let weekOfThird = grid.columns.flatMap { $0 }.compactMap { $0 }
            .first { calendar.isDate($0.date, inSameDayAs: day(2026, 3, 4)) }
        XCTAssertEqual(weekOfFirst?.value, weekOfThird?.value, "same week shares one total")
        XCTAssertEqual(weekOfFirst?.value, 2)
        XCTAssertEqual(grid.totalActions, 3, "totals stay daily even in the weekly view")
    }

    func testCumulativeViewNeverDecreases() {
        let events = [event(at: day(2026, 3, 2)), event(at: day(2026, 3, 5)), event(at: day(2026, 3, 5))]
        let grid = ActivityHeatmapBuilder.build(
            events: events,
            metric: .cumulative,
            endingAt: day(2026, 3, 15),
            months: 1,
            calendar: calendar
        )
        let ordered = grid.columns.flatMap { $0 }.compactMap { $0 }
            .sorted { $0.date < $1.date }
        var previous = 0
        for cell in ordered {
            XCTAssertGreaterThanOrEqual(cell.value, previous, "cumulative dropped at \(cell.date)")
            previous = cell.value
        }
        XCTAssertEqual(ordered.last?.value, 3)
    }

    func testEventsOutsideTheWindowAreIgnored() {
        let events = [
            event(at: day(2025, 1, 5)),
            event(at: day(2026, 3, 2))
        ]
        let grid = ActivityHeatmapBuilder.build(
            events: events,
            endingAt: day(2026, 3, 15),
            months: 1,
            calendar: calendar
        )
        XCTAssertEqual(grid.totalActions, 1)
    }

    func testDailyLevelsAreAbsoluteAndRelativeOnesScale() {
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 0, metric: .daily, peak: 20), 0)
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 1, metric: .daily, peak: 20), 1)
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 5, metric: .daily, peak: 6), 3)
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 9, metric: .daily, peak: 9), 4)

        // The same count lands in a lower bucket once the window peak is larger.
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 3, metric: .cumulative, peak: 100), 1)
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 90, metric: .cumulative, peak: 100), 4)
        XCTAssertEqual(ActivityHeatmapBuilder.level(for: 1, metric: .weekly, peak: 1), 4)
    }

    func testMonthMarksStayOrderedAndSpaced() {
        let grid = ActivityHeatmapBuilder.build(
            events: [],
            endingAt: day(2026, 3, 15),
            months: 12,
            calendar: calendar
        )
        XCTAssertFalse(grid.monthMarks.isEmpty)
        var previous = -1
        for mark in grid.monthMarks {
            XCTAssertGreaterThan(mark.column, previous)
            XCTAssertFalse(mark.title.isEmpty)
            previous = mark.column
        }
    }
}
