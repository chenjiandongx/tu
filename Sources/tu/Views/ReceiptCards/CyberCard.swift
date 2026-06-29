import SwiftUI

struct CyberCard: View {
    let receipt: UsageReceipt
    let username: String

    private let bg = Color(red: 0.04, green: 0, blue: 0.08)
    private let cyan = Color(red: 0, green: 0.94, blue: 1)
    private let magenta = Color(red: 1, green: 0, blue: 0.67)
    private let dim = Color(red: 0.53, green: 0.53, blue: 0.6)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            bootLines
            divider
            metadata
            divider
            runLines
            divider
            totalBlock
            breakdown
            divider
            footer
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(cyan)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 24)
        .frame(width: 340, alignment: .leading)
        .background(bg)
        .overlay(scanlineOverlay.allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: magenta.opacity(0.3), radius: 24, x: 0, y: 0)
    }

    private var titleBar: some View {
        HStack {
            Text("▌ VIBE//RECEIPT.EXE")
                .font(.system(size: 13, design: .monospaced).bold())
                .foregroundStyle(magenta)
                .shadow(color: magenta, radius: 8)
            Spacer()
            Text("v4.20.69")
                .foregroundStyle(magenta.opacity(0.6))
        }
        .padding(.bottom, 12)
    }

    private var bootLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            bootLine("CONNECTING TO MAINFRAME...")
            bootLine("AUTH: @\(username) [OK]", highlight: "@\(username)")
            bootLine("DECRYPTING LEDGER...")
        }
        .opacity(0.75)
        .padding(.bottom, 2)
    }

    private func bootLine(_ text: String, highlight: String? = nil) -> some View {
        HStack(spacing: 0) {
            Text("> ")
                .foregroundStyle(dim)
            if let highlight {
                Text(text.replacingOccurrences(of: highlight, with: ""))
                Text(highlight)
                    .foregroundStyle(Color(red: 0, green: 1, blue: 0.53))
            } else {
                Text(text)
            }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("TXN", ReceiptText.txnID(from: receipt.generatedAt))
            row("DATE", ReceiptText.displayDate(for: receipt))
            row("CORE", "\(WallColors.formatCount(receipt.totalTokens)) TOKENS", valueColor: .white)
        }
        .padding(.vertical, 4)
    }

    private var runLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(receipt.models, id: \.modelName) { model in
                HStack(spacing: 0) {
                    Text("> RUN ")
                        .foregroundStyle(dim)
                    Text(model.modelName)
                        .foregroundStyle(cyan)
                    Text(" :: ")
                        .foregroundStyle(dim)
                    Spacer()
                    Text(WallColors.formatCount(model.totalTokens))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var totalBlock: some View {
        HStack(spacing: 0) {
            Text("TOTAL")
                .font(.system(size: 16, design: .monospaced).bold())
                .foregroundStyle(magenta)
                .shadow(color: magenta.opacity(0.7), radius: 4)
            Spacer()
            Text(WallColors.formatCost(receipt.totalCost))
                .font(.system(size: 16, design: .monospaced).bold())
                .foregroundStyle(.white)
                .shadow(color: cyan, radius: 6)
        }
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("IN  ", WallColors.formatCost(receipt.inputCost))
            row("OUT ", WallColors.formatCost(receipt.outputCost))
            row("CACH", WallColors.formatCost(receipt.cacheCost))
        }
        .padding(.top, 4)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text("> ")
                    .foregroundStyle(magenta)
                Text("HAPPY_VIBE_CODING")
                    .foregroundStyle(magenta)
                    .shadow(color: magenta.opacity(0.7), radius: 4)
                Spacer()
                Text("_")
                    .foregroundStyle(cyan)
                    .shadow(color: cyan, radius: 4)
            }
            HStack(spacing: 0) {
                Text("> ")
                Text("made with tu")
                Spacer()
            }
            .foregroundStyle(dim.opacity(0.7))
        }
        .padding(.top, 10)
    }

    private func row(_ label: String, _ value: String, valueColor: Color? = nil) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .foregroundStyle(dim)
            Spacer()
            Text(value)
                .foregroundStyle(valueColor ?? cyan)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(magenta.opacity(0.6))
            .frame(height: 1)
            .padding(.vertical, 10)
    }

    private var scanlineOverlay: some View {
        Canvas { ctx, size in
            for y in stride(from: 0, to: size.height, by: 3) {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                         with: .color(.white.opacity(0.03)))
            }
        }
    }
}
