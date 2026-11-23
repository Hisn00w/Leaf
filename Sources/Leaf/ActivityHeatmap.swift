import SwiftUI

enum HeatmapMetric: String, CaseIterable, Identifiable, Sendable {
    case daily
    case weekly
    case cumulative

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .daily: tr("每天")
        case .weekly: tr("每周")
        case .cumulative: tr("累计总量")
        }
    }
}

struct HeatmapCell: Identifiable, Equatable, Sendable {
    let date: Date
    /// Aggregated value for the active metric, not always a plain daily count.
    let value: Int
    let bytes: Int64
    /// Plain number of actions recorded on this day, kept for tooltips.
    let dayCount: Int

    var id: Date { date }
}

struct HeatmapMonthMark: Identifiable, Equatable, Sendable {
    let column: Int
    let title: String

    var id: Int { column }
}

struct ActivityHeatmapGrid: Equatable, Sendable {
    /// One entry per week column, seven entries per column (top to bottom).
    /// `nil` pads the leading/trailing days outside the chosen window.
    let columns: [[HeatmapCell?]]
    let monthMarks: [HeatmapMonthMark]
    let metric: HeatmapMetric
    let totalActions: Int
    let activeDays: Int
    let peakValue: Int

    var isEmpty: Bool { totalActions == 0 }
}

enum ActivityHeatmapBuilder {
    /// Daily counts use absolute buckets so one busy day cannot wash out the
    /// rest. Weekly and cumulative views scale to the window's own peak because
    /// their ranges depend on how long the app has been in use.
    static func level(for value: Int, metric: HeatmapMetric, peak: Int) -> Int {
        guard value > 0 else { return 0 }
        if metric == .daily {
            switch value {
            case 1: return 1
            case 2...3: return 2
            case 4...6: return 3
            default: return 4
            }
        }
        guard peak > 1 else { return 4 }
        let fraction = Double(value) / Double(peak)
        switch fraction {
        case ..<0.26: return 1
        case ..<0.51: return 2
        case ..<0.76: return 3
        default: return 4
        }
    }

    static func build(
        events: [ActivityRecord],
        metric: HeatmapMetric = .daily,
        endingAt: Date = Date(),
        months: Int = 12,
        calendar: Calendar = .current
    ) -> ActivityHeatmapGrid {
        let end = calendar.startOfDay(for: endingAt)
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: end)) ?? end
        let windowStart = calendar.date(byAdding: .month, value: -(max(1, months) - 1), to: monthStart) ?? monthStart

        // Align the first column to the calendar's first weekday so every row
        // is the same weekday, like a printed calendar.
        let weekday = calendar.component(.weekday, from: windowStart)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let gridStart = calendar.date(byAdding: .day, value: -leading, to: windowStart) ?? windowStart

        let span = calendar.dateComponents([.day], from: gridStart, to: end).day ?? 0
        let totalDays = max(0, span) + 1
        let columnCount = (totalDays + 6) / 7

        var totals: [Date: (count: Int, bytes: Int64)] = [:]
        for event in events {
            let day = calendar.startOfDay(for: event.date)
            guard day >= gridStart, day <= end else { continue }
            var entry = totals[day] ?? (0, 0)
            entry.count += 1
            entry.bytes += max(0, event.bytes)
            totals[day] = entry
        }

        // Weekly totals are computed per column so every cell in a column
        // carries the same value.
        var weeklyTotals = [Int](repeating: 0, count: columnCount)
        for offset in 0..<totalDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: gridStart) else { continue }
            weeklyTotals[offset / 7] += totals[day]?.count ?? 0
        }

        var columns = Array(
            repeating: [HeatmapCell?](repeating: nil, count: 7),
            count: columnCount
        )
        var totalActions = 0
        var activeDays = 0
        var running = 0
        var peak = 0

        for offset in 0..<totalDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: gridStart) else { continue }
            let column = offset / 7
            let row = offset % 7
            guard column < columnCount else { continue }
            let entry = totals[day]
            let dayCount = entry?.count ?? 0
            totalActions += dayCount
            if dayCount > 0 { activeDays += 1 }
            running += dayCount

            let value: Int
            switch metric {
            case .daily: value = dayCount
            case .weekly: value = weeklyTotals[column]
            case .cumulative: value = running
            }
            peak = max(peak, value)
            columns[column][row] = HeatmapCell(
                date: day,
                value: value,
                bytes: entry?.bytes ?? 0,
                dayCount: dayCount
            )
        }

        return ActivityHeatmapGrid(
            columns: columns,
            monthMarks: monthMarks(from: windowStart, to: end, gridStart: gridStart, calendar: calendar),
            metric: metric,
            totalActions: totalActions,
            activeDays: activeDays,
            peakValue: peak
        )
    }

    /// Labels the first visible week of each month, skipping any that would sit
    /// on top of the previous label.
    static func monthMarks(
        from windowStart: Date,
        to end: Date,
        gridStart: Date,
        calendar: Calendar,
        minimumSpacing: Int = 4
    ) -> [HeatmapMonthMark] {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("MMM")

        var marks: [HeatmapMonthMark] = []
        var cursor = windowStart
        while cursor <= end {
            let offset = calendar.dateComponents([.day], from: gridStart, to: cursor).day ?? 0
            let column = max(0, offset / 7)
            if marks.last.map({ column - $0.column >= minimumSpacing }) ?? true {
                marks.append(HeatmapMonthMark(column: column, title: formatter.string(from: cursor)))
            }
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return marks
    }
}

struct ActivityHeatmapCard: View {
    let events: [ActivityRecord]
    @State private var metric = HeatmapMetric.daily

    private var heatmap: ActivityHeatmapGrid {
        ActivityHeatmapBuilder.build(events: events, metric: metric)
    }

    private var caption: String {
        let totals = String(
            format: tr("共 %d 次操作 · %d 天有记录"),
            heatmap.totalActions,
            heatmap.activeDays
        )
        switch metric {
        case .daily:
            return String(format: tr("%@，每一格是一天。"), totals)
        case .weekly:
            return String(format: tr("%@，每一列是一周。"), totals)
        case .cumulative:
            return String(format: tr("%@，颜色表示截至当天的累计。"), totals)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("运行记录")).font(.system(size: 10, weight: .semibold)).foregroundStyle(ForestPalette.forest)
                    Text(tr("过去一年的运行记录")).font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(ForestPalette.ink)
                    Text(caption)
                        .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer(minLength: 8)
                LeafSegments(
                    selection: $metric,
                    choices: HeatmapMetric.allCases.map { LeafChoice(id: $0, title: $0.title) }
                )
                .frame(width: 232)
            }
            ActivityHeatmapView(grid: heatmap)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ForestPalette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(ForestPalette.border, lineWidth: 1))
    }
}

struct ActivityHeatmapView: View {
    let grid: ActivityHeatmapGrid

    private let gap: CGFloat = 3
    private let labelHeight: CGFloat = 13
    private let palette = [0.10, 0.34, 0.56, 0.78]

    /// Cells stay square and grow with the available width up to a ceiling, so
    /// a wide window fills out without turning into giant blocks.
    private func cellSide(for width: CGFloat) -> CGFloat {
        let columnCount = max(1, grid.columns.count)
        let available = (width - gap * CGFloat(columnCount - 1)) / CGFloat(columnCount)
        return max(4, min(17, available))
    }

    private var gridHeight: CGFloat { 7 * 17 + gap * 6 + labelHeight + 6 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let cell = cellSide(for: proxy.size.width)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: gap) {
                        ForEach(Array(grid.columns.enumerated()), id: \.offset) { _, column in
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { row in
                                    cellView(column[row], side: cell)
                                }
                            }
                        }
                    }
                    ZStack(alignment: .topLeading) {
                        Color.clear.frame(height: labelHeight)
                        ForEach(grid.monthMarks) { mark in
                            Text(mark.title)
                                .font(.system(size: 9))
                                .foregroundStyle(ForestPalette.secondaryInk)
                                .fixedSize()
                                .offset(x: CGFloat(mark.column) * (cell + gap))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: gridHeight)

            HStack(spacing: 10) {
                if grid.isEmpty {
                    Text(tr("还没有活动记录。完成一次清理或优化，这一格就会亮起。"))
                        .font(.system(size: 9))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Text(tr("少")).font(.system(size: 8)).foregroundStyle(ForestPalette.secondaryInk)
                    ForEach(0..<5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(fill(level))
                            .frame(width: 9, height: 9)
                    }
                    Text(tr("多")).font(.system(size: 8)).foregroundStyle(ForestPalette.secondaryInk)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func cellView(_ cell: HeatmapCell?, side: CGFloat) -> some View {
        let level = cell.map {
            ActivityHeatmapBuilder.level(for: $0.value, metric: grid.metric, peak: grid.peakValue)
        } ?? -1
        return RoundedRectangle(cornerRadius: max(2, side * 0.22), style: .continuous)
            .fill(fill(level))
            .frame(width: side, height: side)
            .help(cell.map(tooltip) ?? "")
    }

    private func fill(_ level: Int) -> Color {
        guard level >= 0 else { return .clear }
        guard level > 0 else { return Color.primary.opacity(0.07) }
        return ForestPalette.forest.opacity(palette[min(level - 1, palette.count - 1)])
    }

    private func tooltip(_ cell: HeatmapCell) -> String {
        let day = cell.date.formatted(date: .abbreviated, time: .omitted)
        if cell.dayCount == 0 { return day }
        switch grid.metric {
        case .daily:
            return String(format: tr("%@ · %d 次操作"), day, cell.dayCount)
        case .weekly:
            return String(format: tr("%@ · 当周 %d 次"), day, cell.value)
        case .cumulative:
            return String(format: tr("%@ · 累计 %d 次"), day, cell.value)
        }
    }

    private var accessibilityText: String {
        if grid.isEmpty { return tr("活动热力图，暂无记录") }
        return String(
            format: tr("活动热力图，共 %d 次操作，%d 天有记录"),
            grid.totalActions,
            grid.activeDays
        )
    }
}
