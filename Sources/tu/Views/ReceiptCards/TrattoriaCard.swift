import SwiftUI

struct TrattoriaCard: View {
    let receipt: UsageReceipt
    let username: String

    private let ink = Color(red: 0.1, green: 0.1, blue: 0.1)
    private let paper = Color(red: 1.0, green: 0.99, blue: 0.97)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            thinDivider
            metadataRow
            blackThinLine
            columnHeader
            itemsList
            summarySection
            totalRow
            authRow
            grazie
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(width: 380, alignment: .leading)
        .background(paper)
        .overlay(alignment: .top) {
            VStack(spacing: 3) {
                Rectangle().fill(ink).frame(height: 3)
                Rectangle().fill(ink).frame(height: 3)
            }
            .padding(.top, 8)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 3) {
                Rectangle().fill(ink).frame(height: 3)
                Rectangle().fill(ink).frame(height: 3)
            }
            .padding(.bottom, 8)
        }
    }

    private var header: some View {
        VStack(spacing: 3) {
            Text("VIBE TRATTORIA")
                .font(.system(size: 26, weight: .semibold, design: .serif))
                .tracking(0.04)
            Text("TOKEN CUCINA · EST. 2026")
                .font(.system(size: 10))
                .tracking(0.25)
                .foregroundStyle(ink.opacity(0.55))
            Text("123 Pasta Lane · (555) 010-1234")
                .font(.system(size: 11))
                .foregroundStyle(ink.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var metadataRow: some View {
        HStack {
            Text(ReceiptText.displayDate(for: receipt))
            Spacer()
            Text("SERVER: \(username.uppercased())")
            Spacer()
            Text("TABLE 04")
        }
        .font(.system(size: 11))
        .foregroundStyle(ink.opacity(0.65))
        .padding(.vertical, 8)
    }

    private var columnHeader: some View {
        HStack {
            Text("QTY")
                .frame(width: 32, alignment: .leading)
            Text("ITEM")
            Spacer()
            Text("PRICE")
        }
        .font(.system(size: 10))
        .tracking(0.2)
        .foregroundStyle(ink.opacity(0.55))
        .padding(.vertical, 6)
        .overlay(Rectangle().fill(ink).frame(height: 1), alignment: .top)
    }

    private var blackThinLine: some View {
        Rectangle().fill(ink).frame(height: 1)
    }

    private var itemsList: some View {
        VStack(spacing: 0) {
            ForEach(receipt.models, id: \.modelName) { model in
                HStack(alignment: .firstTextBaseline) {
                    Text("1")
                        .font(.system(size: 16, weight: .regular, design: .serif))
                        .frame(width: 32, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.modelName)
                            .font(.system(size: 14))
                        Text("\(WallColors.formatCount(model.totalTokens)) tokens · pairing")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(0.55))
                    }
                    Spacer()
                    Text(WallColors.formatCost(receipt.costShare(for: model)))
                        .font(.system(size: 14, weight: .medium))
                        .monospacedDigit()
                }
                .padding(.vertical, 10)
                .overlay(
                    Rectangle().fill(ink.opacity(0.18)).frame(height: 1).blur(radius: 0.5),
                    alignment: .bottom
                )
            }
        }
    }

    private var summarySection: some View {
        VStack(spacing: 3) {
            HStack {
                Text("SUBTOTAL")
                Spacer()
                Text(WallColors.formatCost(receipt.totalCost)).monospacedDigit()
            }
            HStack {
                Text("SUGGESTED TIP (18%)")
                    .foregroundStyle(ink.opacity(0.55))
                Spacer()
                Text(WallColors.formatCost(receipt.totalCost * 0.18))
                    .foregroundStyle(ink.opacity(0.55))
                    .monospacedDigit()
            }
        }
        .font(.system(size: 13))
        .padding(.top, 12)
    }

    private var totalRow: some View {
        HStack {
            Text("TOTAL")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Spacer()
            Text(WallColors.formatCost(receipt.totalCost))
                .font(.system(size: 22, weight: .semibold, design: .serif))
                .monospacedDigit()
        }
        .padding(.top, 12)
        .overlay(Rectangle().fill(ink).frame(height: 1), alignment: .top)
    }

    private var authRow: some View {
        HStack {
            Spacer()
            Text("VISA ****4242 · AUTH \(ReceiptText.txnID(from: receipt.generatedAt))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(ink.opacity(0.65))
            Spacer()
        }
        .padding(.top, 14)
    }

    private var grazie: some View {
        VStack(spacing: 2) {
            Text("Grazie mille!")
                .font(.system(size: 15, weight: .regular, design: .serif).italic())
                .foregroundStyle(ink.opacity(0.6))
            Text("COME AGAIN SOON")
                .font(.system(size: 9))
                .tracking(0.2)
                .foregroundStyle(ink.opacity(0.4))
            ReceiptWatermark(color: ink)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private var thinDivider: some View {
        Rectangle().fill(ink.opacity(0.15)).frame(height: 1)
    }
}
