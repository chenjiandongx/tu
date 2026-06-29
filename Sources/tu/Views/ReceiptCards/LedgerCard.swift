import SwiftUI

struct LedgerCard: View {
    let receipt: UsageReceipt
    let username: String

    private let ink = Color(red: 0.04, green: 0.04, blue: 0.04)
    private let paper = Color(red: 0.98, green: 0.97, blue: 0.94)
    private let debit = Color(red: 0.72, green: 0.11, blue: 0.11)
    private let credit = Color(red: 0.16, green: 0.48, blue: 0.16)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            masthead
            accountRow
            columnHeader
            entries
            totalsBlock
            microFooter
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(ink)
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(width: 400, alignment: .leading)
        .background(paper)
        .overlay(Rectangle().stroke(ink.opacity(0.18), lineWidth: 1))
    }

    private var masthead: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text("FIRST TOKEN BANK")
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .tracking(0.06)
                Text("MEMBER FDIC · EST. 2026")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(0.12)
                    .foregroundStyle(ink.opacity(0.55))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("STATEMENT")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(0.12)
                    .foregroundStyle(ink.opacity(0.55))
                Text("OF ACTIVITY")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(0.12)
                    .foregroundStyle(ink.opacity(0.55))
            }
        }
        .padding(.bottom, 12)
        .overlay(Rectangle().fill(ink).frame(height: 2), alignment: .bottom)
    }

    private var accountRow: some View {
        HStack {
            Text("ACCOUNT ****0426")
            Spacer()
            Text("PERIOD \(ReceiptText.displayDate(for: receipt))")
        }
        .font(.system(size: 11, design: .monospaced))
        .tracking(0.06)
        .foregroundStyle(ink.opacity(0.65))
        .padding(.vertical, 10)
    }

    private var columnHeader: some View {
        HStack {
            Text("DATE")
                .frame(width: 56, alignment: .leading)
            Text("DESCRIPTION")
            Spacer()
            Text("AMOUNT")
                .frame(width: 72, alignment: .trailing)
        }
        .font(.system(size: 10, design: .monospaced))
        .tracking(0.16)
        .foregroundStyle(ink.opacity(0.55))
        .padding(.vertical, 6)
        .overlay(Rectangle().fill(ink).frame(height: 1), alignment: .bottom)
    }

    private var entries: some View {
        VStack(spacing: 0) {
            ForEach(receipt.models, id: \.modelName) { model in
                entryRow(
                    description: "\(model.modelName.uppercased()) DEBIT",
                    amount: -receipt.costShare(for: model),
                    color: debit
                )
            }
            if receipt.cacheCost > 0 {
                entryRow(
                    description: "CACHE REBATE",
                    amount: receipt.cacheCost,
                    color: credit
                )
            }
        }
    }

    private func entryRow(description: String, amount: Double, color: Color) -> some View {
        HStack {
            Text(dateStub)
                .frame(width: 56, alignment: .leading)
            Text(description)
            Spacer()
            Text(formattedAmount(amount))
                .frame(width: 72, alignment: .trailing)
                .foregroundStyle(color)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.vertical, 8)
        .overlay(
            Rectangle().fill(ink.opacity(0.2)).frame(height: 1).blur(radius: 0.4),
            alignment: .bottom
        )
    }

    private var totalsBlock: some View {
        VStack(spacing: 6) {
            HStack {
                Text("TOTAL DEBITS")
                    .font(.system(size: 13, design: .monospaced).bold())
                Spacer()
                Text(WallColors.formatCost(receipt.totalCost))
                    .font(.system(size: 13, design: .monospaced).bold())
                    .monospacedDigit()
            }
            .padding(.top, 12)
            .overlay(Rectangle().fill(ink).frame(height: 2), alignment: .top)

            HStack {
                Text("\(receipt.totalTokens) TOKENS CONSUMED")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.6))
                Spacer()
                Text("NEW BAL: $0.00")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ink.opacity(0.6))
            }
        }
    }

    private var microFooter: some View {
        VStack(spacing: 4) {
            Text("Activity subject to Terms of Service. All sales final. For questions, call 1-800-VIBE-CODE.")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(ink.opacity(0.5))
            ReceiptWatermark(color: ink)
        }
        .padding(.top, 16)
        .overlay(Rectangle().fill(ink.opacity(0.2)).frame(height: 1), alignment: .top)
    }

    private var dateStub: String {
        Self.shortDateFormatter.string(from: receipt.generatedAt)
    }

    private func formattedAmount(_ value: Double) -> String {
        value < 0 ? "−\(WallColors.formatCost(-value))" : "+\(WallColors.formatCost(value))"
    }

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "MM/dd"
        return f
    }()
}
