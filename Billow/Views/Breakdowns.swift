import SwiftUI

/// Spending by category, largest first. Rows open Activity filtered to that
/// category (and to `month`, when the breakdown is for a single month).
struct CategoryBreakdown: View {
    let charges: [Charge]
    var subtitle: String
    var month: Date?

    private var rows: [(key: SpendCategory, value: Int)] {
        var sums: [SpendCategory: Int] = [:]
        for charge in charges where charge.isSpending {
            sums[charge.category, default: 0] += charge.amountCents
        }
        return sums.filter { $0.value > 0 }.sorted { $0.value > $1.value }
    }

    var body: some View {
        let list = rows
        let total = max(1, list.reduce(0) { $0 + $1.value })
        let largest = max(1, list.first?.value ?? 1)
        if !list.isEmpty {
            SectionCard(title: "Categories", subtitle: subtitle) {
                VStack(spacing: 12) {
                    ForEach(list, id: \.key) { row in
                        NavigationLink {
                            ActivityView(category: row.key, month: month)
                        } label: {
                            CategoryRow(category: row.key, cents: row.value,
                                        fraction: Double(row.value) / Double(largest),
                                        share: Double(row.value) / Double(total))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Spending per card, largest first; shown only when more than one card has charges.
struct CardBreakdown: View {
    let charges: [Charge]
    var subtitle: String
    var month: Date?

    private var rows: [(key: String, value: Int)] {
        var sums: [String: Int] = [:]
        for charge in charges where charge.isSpending {
            sums[charge.cardName, default: 0] += charge.amountCents
        }
        return sums.sorted { $0.value > $1.value }
    }

    var body: some View {
        let list = rows
        if list.count > 1 {
            SectionCard(title: "Cards", subtitle: subtitle) {
                VStack(spacing: 10) {
                    ForEach(list, id: \.key) { row in
                        NavigationLink {
                            ActivityView(card: row.key, month: month)
                        } label: {
                            HStack {
                                Image(systemName: "creditcard").foregroundStyle(.secondary)
                                Text(row.key).font(.subheadline).lineLimit(1)
                                Spacer()
                                Text(Money.short(row.value)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
