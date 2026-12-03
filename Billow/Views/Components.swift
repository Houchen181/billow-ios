import Charts
import SwiftUI

/// Hidden everywhere: charges from accounts the user switched off, and from
/// banks linked in the other Plaid environment (Sandbox test data vs real).
func visibleCharges(_ charges: [Charge], accounts: [BankAccount], banks: [LinkedBank]) -> [Charge] {
    let environment = AppConfig.environment.rawValue
    let otherEnvironmentItems = Set(banks.filter { $0.environment != environment }.map(\.itemID))
    let hiddenAccounts = Set(accounts.filter { !$0.included }.map(\.accountID))
    guard !hiddenAccounts.isEmpty || !otherEnvironmentItems.isEmpty else { return charges }
    return charges.filter { charge in
        if let item = charge.itemID, otherEnvironmentItems.contains(item) { return false }
        if let account = charge.accountID, hiddenAccounts.contains(account) { return false }
        return true
    }
}

/// Net spending in cents (refunds subtract, transfers/payments ignored).
func spendingTotal(_ charges: [Charge]) -> Int {
    charges.reduce(0) { $0 + ($1.isSpending ? $1.amountCents : 0) }
}

struct SectionCard<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct StatTile: View {
    let label: String
    let cents: Int
    var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(Money.short(cents))
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let hint {
                Text(hint).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CategoryIcon: View {
    let category: SpendCategory
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(category.color, in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

struct ChargeRow: View {
    let charge: Charge

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(category: charge.category)
            VStack(alignment: .leading, spacing: 2) {
                Text(charge.merchant)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    // Category and tags keep their width; the card name truncates first.
                    Text(charge.category.title).lineLimit(1).fixedSize()
                    Text("·")
                    // Middle truncation keeps the last four digits: "American…•1001".
                    Text(charge.cardName).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                    if charge.pending { Text("· Pending").fixedSize() }
                    if charge.source == "demo" { Text("· Demo").fixedSize() }
                    if charge.source == "tap" {
                        Image(systemName: "wave.3.right").accessibilityLabel("Apple Pay tap")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(Money.string(charge.amountCents, currency: charge.currency))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(charge.isSpending ? .primary : .secondary)
        }
        .contentShape(Rectangle())
    }
}

struct CategoryRow: View {
    let category: SpendCategory
    let cents: Int
    let fraction: Double    // of the largest category, for bar length
    let share: Double       // of total spending, for the label

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(category: category, size: 28)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(category.title).font(.subheadline)
                    Spacer()
                    Text(Money.short(cents)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("\(Int((share * 100).rounded()))%")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule().fill(category.color)
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                }
                .frame(height: 6)
            }
        }
        .contentShape(Rectangle())
    }
}

struct DayTotal: Identifiable {
    let date: Date
    let cents: Int
    let count: Int
    var id: Date { date }
}

/// Daily bars ending on `lastDay` (default: the last 30 days). Drag or tap to
/// inspect a day; the header shows its total.
struct DailyChart: View {
    let charges: [Charge]
    var lastDay: Date = .now
    var dayCount: Int = 30
    var title: String = "Last 30 days"
    /// Label the 1st, 8th, 15th… (a calendar month) instead of counting back from `lastDay`.
    var ticksFromFirstDay = false
    @State private var selection: Date?

    private var days: [DayTotal] {
        let end = Day.start(lastDay)
        var cents: [Date: Int] = [:]
        var counts: [Date: Int] = [:]
        for charge in charges where charge.isSpending {
            let key = Day.start(charge.date)
            cents[key, default: 0] += charge.amountCents
            counts[key, default: 0] += 1
        }
        return (0..<max(1, dayCount)).reversed().compactMap { offset in
            Calendar.current.date(byAdding: .day, value: -offset, to: end).map {
                DayTotal(date: $0, cents: max(0, cents[$0] ?? 0), count: counts[$0] ?? 0)
            }
        }
    }

    /// Weekly ticks that stop short of the right edge, so no label is clipped.
    private var weeklyTicks: [Date] {
        let calendar = Calendar.current
        let end = Day.start(lastDay)
        let ticks: [Date]
        if ticksFromFirstDay {
            let first = calendar.date(byAdding: .day, value: -(dayCount - 1), to: end) ?? end
            // A label such as "Nov 22" spans about 15% of the chart's days.
            let room = max(1, Int((Double(dayCount) * 0.15).rounded(.up)))
            ticks = stride(from: 0, through: dayCount - room, by: 7).compactMap {
                calendar.date(byAdding: .day, value: $0, to: first)
            }
        } else {
            let offsets = Array(stride(from: 7, to: dayCount, by: 7)).reversed()
            ticks = offsets.compactMap { calendar.date(byAdding: .day, value: -$0, to: end) }
        }
        return ticks.isEmpty ? days.prefix(1).map(\.date) : ticks
    }

    var body: some View {
        let data = days
        let selected = selection.flatMap { s in data.first { Calendar.current.isDate($0.date, inSameDayAs: s) } }
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let selected {
                    Text("\(Day.label(selected.date)) · \(Money.string(selected.cents)) · \(selected.count) \(selected.count == 1 ? "purchase" : "purchases")")
                } else {
                    Text("\(title) · \(Money.short(data.reduce(0) { $0 + $1.cents })) · tap a bar")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()

            Chart(data) { day in
                BarMark(
                    x: .value("Day", day.date, unit: .day),
                    y: .value("Spent", Double(day.cents) / 100)
                )
                .foregroundStyle(Palette.series.opacity(selected == nil || selected?.date == day.date ? 1 : 0.35))
                .cornerRadius(3)
            }
            .chartXSelection(value: $selection)
            .chartXAxis {
                AxisMarks(values: weeklyTicks) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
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
            .accessibilityLabel("Daily spending, \(title)")
        }
    }
}
