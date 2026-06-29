import SwiftUI

struct TelegramCard: View {
    let receipt: UsageReceipt
    let username: String

    private let paper = Color(red: 0.96, green: 0.93, blue: 0.84)
    private let ink = Color(red: 0.10, green: 0.07, blue: 0.03)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            masthead
            headerRows
            DashedDivider(color: ink.opacity(0.4))
            message
            DashedDivider(color: ink.opacity(0.4))
            footer
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(ink)
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(width: 320, alignment: .leading)
        .background(paper)
        .overlay(Rectangle().stroke(ink, lineWidth: 3))
        .overlay(
            Rectangle().stroke(ink, lineWidth: 1).padding(3)
        )
    }

    private var masthead: some View {
        VStack(spacing: 2) {
            Text("WESTERN VIBE")
                .font(.system(size: 22, weight: .black))
                .tracking(0.1)
            Text("TELEGRAPHIC DEPT · EST. 2026")
                .font(.system(size: 9, design: .monospaced))
                .tracking(0.2)
                .foregroundStyle(ink.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
        .overlay(Rectangle().fill(ink).frame(height: 2), alignment: .bottom)
    }

    private var headerRows: some View {
        VStack(spacing: 3) {
            row("FROM:", "@\(username.uppercased())")
            row("TO:", "VIBE CORP")
            row("DATE:", "\(displayDate.uppercased())")
            row("CHGS:", "\(WallColors.formatCount(receipt.totalTokens)) WORDS")
        }
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
        }
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 3) {
            line("DEPLOY VIBE CODING PROTOCOL STOP")
            line("\(numberWithCommas(receipt.totalTokens)) TOKENS TRANSMITTED STOP")
            ForEach(receipt.models, id: \.modelName) { model in
                Text("\(model.modelName.uppercased()) \(WallColors.formatCount(model.totalTokens)) STOP")
                    .lineSpacing(3)
            }
            line("CHARGE \(WallColors.formatCost(receipt.totalCost)) USD STOP")
            line("HAPPY VIBE CODING=")
        }
        .padding(.vertical, 6)
        .tracking(0.04)
    }

    private func line(_ text: String) -> some View {
        Text(text)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom) {
                Text("TXN \(ReceiptText.txnID(from: receipt.generatedAt))")
                    .font(.system(size: 9, design: .monospaced))
                    .tracking(0.08)
                    .foregroundStyle(ink.opacity(0.6))
                Spacer()
                Text("★ PAID ★")
                    .font(.system(size: 13, weight: .black))
                    .tracking(0.1)
                    .foregroundStyle(paper)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(ink)
                    .overlay(Rectangle().stroke(ink, lineWidth: 1))
                    .rotationEffect(.degrees(-3))
            }
            ReceiptWatermark(color: ink)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 4)
    }

    private var displayDate: String {
        ReceiptText.displayDate(for: receipt)
    }

    private func numberWithCommas(_ n: Int) -> String {
        Self.commaFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private static let commaFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = FormatLocale.posix
        f.numberStyle = .decimal
        return f
    }()
}
