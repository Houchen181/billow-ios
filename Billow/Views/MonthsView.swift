import Charts
import SwiftData
import SwiftUI

struct MonthTotal: Identifiable {
    let month: Date      // first day of the month
    let cents: Int
    let count: Int
    var id: Date { month }
}

enum Months {
    static func start(of date: Date) -> Date {
        Calendar.current.dateInterval(of: .month, for: date)?.start ?? Day.start(date)
    }

    static func title(_ month: Date) -> String {
        month.formatted(.dateTime.month(.wide).year())
    }

    /// Spending per calendar month, oldest first, ending with the current month.
    static func totals(_ charges: [Charge], count: Int) -> [MonthTotal] {
        var cents: [Date: Int] = [:]
        var counts: [Date: Int] = [:]
        for charge in charges where charge.isSpending {
            let key = start(of: charge.date)
            cents[key, default: 0] += charge.amountCents
            counts[key, default: 0] += 1
        }
        let current = start(of: .now)
        return (0..<count).reversed().compactMap { offset in
            Calendar.current.date(byAdding: .month, value: -offset, to: current).map {
                MonthTotal(month: $0, cents: max(0, cents[$0] ?? 0), count: counts[$0] ?? 0)
            }
        }
    }

    /// Average of the completed months that have spending. The current month is
    /// left out because it isn't over yet.
    static func average(_ months: [MonthTotal]) -> Int {
        let current = start(of: .now)
        let done = months.filter { $0.month < current && $0.cents > 0 }
        return done.isEmpty ? 0 : done.reduce(0) { $0 + $1.cents } / done.count
    }

    /// The monthly average every screen shows: the last 12 months.
    static func recentAverage(_ charges: [Charge]) -> Int {
        average(totals(charges, count: 12))
    }

    /// Number of months from the oldest charge through this month (capped).
    static func historyCount(_ charges: [Charge], limit: Int = 24) -> Int {
        guard let oldest = charges.map(\.date).min() else { return 1 }
        let span = Calendar.current.dateComponents([.month], from: start(of: oldest), to: start(of: .now)).month ?? 0
        return min(limit, max(1, span + 1))
    }
}

/// One bar per month. The current month is drawn faded because it isn't
/// over yet; the dashed line is the monthly average.
struct MonthlyChart: View {
    let months: [MonthTotal]
    /// Pass `Months.recentAverage` so every screen shows the same average;
    /// defaults to the completed months on the chart.
    var average: Int?
    @State private var selection: Date?

    var body: some View {
        let current = months.last?.month
        let selected = selection.flatMap { s in
            months.first { Calendar.current.isDate($0.month, equalTo: s, toGranularity: .month) }
        }
        let avg = average ?? Months.average(months)
        // "Jun Jul" until it gets crowded; single letters ("J J") only beyond 8 months.
        let monthFormat: Date.FormatStyle = months.count > 8
            ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated)
        // Mid-month ticks put each label under its bar. (Centered labels need a
        // following tick, so the newest month's label would go missing.)
        let ticks = months.compactMap { Calendar.current.date(byAdding: .day, value: 14, to: $0.month) }
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let selected {
                    Text("\(Months.title(selected.month)) · \(Money.string(selected.cents))\(selected.month == current ? " so far" : "") · \(selected.count) \(selected.count == 1 ? "purchase" : "purchases")")
                } else if avg > 0 {
                    Text("Average \(Money.short(avg)) a month · tap a bar")
                } else {
                    Text("Tap a bar for its total")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            Chart {
                ForEach(months) { m in
                    BarMark(
                        x: .value("Month", m.month, unit: .month),
                        y: .value("Spent", Double(m.cents) / 100)
                    )
                    .foregroundStyle(Palette.series.opacity(barOpacity(m, selected: selected, current: current)))
                    .cornerRadius(4)
                }
                if avg > 0 {
                    RuleMark(y: .value("Average", Double(avg) / 100))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartXSelection(value: $selection)
            .chartXAxis {
                AxisMarks(values: ticks) { _ in
                    AxisValueLabel(format: monthFormat)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let dollars = value.as(Double.self) {
                            Text(Money.axis(Int((dollars * 100).rounded())))
                        }
                    }
                }
            }
            .frame(height: 170)
            .accessibilityLabel("Spending per month")

            // "Faded", not "lighter": in dark mode the bar looks darker.
            Text("Faded bar: this month so far\(avg > 0 ? " · dashed line: monthly average" : "")")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func barOpacity(_ m: MonthTotal, selected: MonthTotal?, current: Date?) -> Double {
        if let selected { return selected.month == m.month ? 1 : 0.35 }
        return m.month == current ? 0.6 : 1   // faded, but still visible on dark cards
    }
}

/// Every month with spending, newest first, with the change from the month before.
struct MonthsView: View {
    @Query(sort: \Charge.date, order: .reverse) private var allCharges: [Charge]
    @Query private var accounts: [BankAccount]
    @Query private var banks: [LinkedBank]

    var body: some View {
        let charges = visibleCharges(allCharges, accounts: accounts, banks: banks)
        let months = Months.totals(charges, count: Months.historyCount(charges))
        List {
            Section {
                MonthlyChart(months: Array(months.suffix(12)), average: Months.recentAverage(charges))
                    .padding(.vertical, 6)
            }
            Section("By month") {
                ForEach(Array(months.enumerated().reversed()), id: \.element.id) { pair in
                    NavigationLink {
                        MonthDetailView(month: pair.element.month)
                    } label: {
                        MonthRow(month: pair.element,
                                 previous: pair.offset > 0 ? months[pair.offset - 1] : nil,
                                 isCurrent: pair.offset == months.count - 1)
                    }
                }
            }
        }
        .navigationTitle("Monthly spending")
    }
}

struct MonthRow: View {
    let month: MonthTotal
    let previous: MonthTotal?
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Months.title(month.month)).font(.body.weight(.medium))
                Text("\(isCurrent ? "So far · " : "")\(month.count) \(month.count == 1 ? "purchase" : "purchases")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.string(month.cents)).font(.body.weight(.semibold)).monospacedDigit()
                if let previous, previous.cents > 0, !isCurrent {
                    let delta = month.cents - previous.cents
                    let percent = Int((Double(delta) / Double(previous.cents) * 100).rounded())
                    Text("\(Image(systemName: delta > 0 ? "arrow.up.right" : "arrow.down.right")) \(percent > 0 ? "+" : "")\(percent)% vs \(previous.month.formatted(.dateTime.month(.abbreviated)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// One month: total and comparison, daily bars, categories, cards and its charges.
/// The toolbar arrows step to the previous / next month.
struct MonthDetailView: View {
    @Query(sort: \Charge.date, order: .reverse) private var allCharges: [Charge]
    @Query private var accounts: [BankAccount]
    @Query private var banks: [LinkedBank]
    @State private var month: Date

    init(month: Date) {
        _month = State(initialValue: Months.start(of: month))
    }

    var body: some View {
        let calendar = Calendar.current
        let charges = visibleCharges(allCharges, accounts: accounts, banks: banks)
        let inMonth = charges.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
        let previousMonth = calendar.date(byAdding: .month, value: -1, to: month) ?? month
        let previousTotal = spendingTotal(charges.filter {
            calendar.isDate($0.date, equalTo: previousMonth, toGranularity: .month)
        })
        let isCurrent = calendar.isDate(month, equalTo: .now, toGranularity: .month)
        let lastDay = isCurrent ? Day.start(.now)
            : (calendar.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month)
        let dayCount = (calendar.dateComponents([.day], from: month, to: lastDay).day ?? 0) + 1
        let total = spendingTotal(inMonth)
        let purchases = inMonth.filter { $0.isSpending && $0.amountCents > 0 }.count
        let oldestMonth = charges.map(\.date).min().map(Months.start(of:)) ?? month
        let subtitle = month.formatted(.dateTime.month(.wide))

        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isCurrent ? "So far this month" : "Total spent")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(Money.short(total))
                        .font(.system(size: 40, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    let count = Label("\(purchases) \(purchases == 1 ? "purchase" : "purchases")", systemImage: "creditcard")
                    let perDay = Label("\(Money.short(total / max(1, dayCount)))/day", systemImage: "calendar")
                    let delta = total - previousTotal
                    let comparison: Label<Text, Image>? = previousTotal > 0 && !isCurrent
                        ? Label("\(Money.short(abs(delta))) \(delta > 0 ? "more" : "less") than \(previousMonth.formatted(.dateTime.month(.wide)))",
                                systemImage: delta > 0 ? "arrow.up.right" : "arrow.down.right")
                        : nil
                    // One line when it fits; the comparison drops to its own line on smaller phones.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { count; perDay; comparison }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 12) { count; perDay }
                            comparison
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SectionCard(title: "Daily spending") {
                    DailyChart(charges: inMonth, lastDay: lastDay, dayCount: dayCount, title: subtitle,
                               ticksFromFirstDay: true)
                }
                CategoryBreakdown(charges: inMonth, subtitle: subtitle, month: month)
                CardBreakdown(charges: inMonth, subtitle: subtitle, month: month)

                if !inMonth.isEmpty {
                    NavigationLink {
                        ActivityView(month: month)
                    } label: {
                        HStack {
                            Text("See all \(inMonth.count) charges in \(subtitle)")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(16)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    }
                } else {
                    ContentUnavailableView("No charges in \(subtitle)", systemImage: "calendar")
                        .padding(.top, 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Months.title(month))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    month = previousMonth
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(month <= oldestMonth)
                .accessibilityLabel("Previous month")
                Button {
                    month = calendar.date(byAdding: .month, value: 1, to: month) ?? month
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(isCurrent)
                .accessibilityLabel("Next month")
            }
        }
    }
}
