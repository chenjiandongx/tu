import SwiftUI

struct ThermalCard: View {
    let receipt: UsageReceipt
    let username: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            DashedDivider(color: .black.opacity(0.4))
            metadata

            DashedDivider(color: .black.opacity(0.4))
            items

            DashedDivider(color: .black.opacity(0.4))
            totals

            DashedDivider(color: .black.opacity(0.4))
            payment

            BarcodeView(seed: seedString)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)

            Text(ReceiptText.txnID(from: receipt.generatedAt))
                .font(.system(size: 11, design: .monospaced))
                .frame(maxWidth: .infinity)
                .padding(.top, 6)

            Text("* HAPPY VIBE CODING *")
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .frame(maxWidth: .infinity)
                .padding(.top, 12)

            ReceiptWatermark(color: .black)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
        .font(.system(size: 13, design: .monospaced))
        .foregroundStyle(Color(red: 0.04, green: 0.04, blue: 0.04))
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 22)
        .frame(width: 320)
        .background(Color(red: 0.97, green: 0.94, blue: 0.86))
        .clipShape(ZigzagEdgeShape())
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text("VIBE MARKET")
                .font(.system(size: 24, weight: .heavy, design: .monospaced))
            Text("123 VIBE ST · INTERNET")
                .font(.system(size: 11, design: .monospaced))
                .opacity(0.75)
            Text("(555) 010-0426")
                .font(.system(size: 11, design: .monospaced))
                .opacity(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var metadata: some View {
        VStack(spacing: 2) {
            HStack {
                Text(ReceiptText.displayDate(for: receipt))
                Spacer()
                Text("REG 04")
            }
            HStack {
                Text("TXN")
                Spacer()
                Text(ReceiptText.txnID(from: receipt.generatedAt))
            }
            HStack {
                Text("CASHIER")
                Spacer()
                Text("@\(username)".uppercased())
            }
        }
        .padding(.vertical, 4)
    }

    private var items: some View {
        VStack(spacing: 2) {
            ForEach(receipt.models, id: \.modelName) { model in
                HStack {
                    Text(model.modelName.uppercased())
                    Spacer()
                    Text(WallColors.formatCost(receipt.costShare(for: model)))
                }
                HStack {
                    Text("  \(WallColors.formatCount(model.totalTokens)) TOK")
                        .font(.system(size: 11, design: .monospaced))
                        .opacity(0.7)
                    Spacer()
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var totals: some View {
        VStack(spacing: 2) {
            HStack {
                Text("SUBTOTAL")
                Spacer()
                Text(WallColors.formatCost(receipt.totalCost))
            }
            HStack {
                Text("TAX")
                Spacer()
                Text(WallColors.formatCost(0))
            }
            HStack {
                Text("TOTAL")
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                Spacer()
                Text(WallColors.formatCost(receipt.totalCost))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 4)
    }

    private var payment: some View {
        HStack {
            Text("VISA ****4242")
            Spacer()
            Text(WallColors.formatCost(receipt.totalCost))
        }
        .padding(.vertical, 4)
    }

    private var seedString: String {
        String(receipt.generatedAt.timeIntervalSince1970)
    }
}
