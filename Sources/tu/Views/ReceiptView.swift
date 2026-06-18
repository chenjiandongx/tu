import SwiftUI
import AppKit

struct ReceiptView: View {
    let receipt: UsageReceipt

    private static let contentWidth: CGFloat = 308
    private static let paperBackground = Color(red: 0.96, green: 0.94, blue: 0.91)
    private static let ink = Color(red: 0.13, green: 0.13, blue: 0.13)
    private static let inkSecondary = Color(red: 0.42, green: 0.42, blue: 0.42)

    private static let dateFont: Font = .system(size: 11, design: .monospaced)
    private static let bodyFont: Font = .system(size: 11, design: .monospaced)
    private static let labelFont: Font = .system(size: 11, weight: .bold, design: .monospaced)
    private static let titleFont: Font = .system(size: 14, weight: .bold, design: .monospaced)
    private static let subtitleFont: Font = .system(size: 10, design: .monospaced)

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd  HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            rule("=")
            dateRow
            rule("-")
            ForEach(receipt.entries, id: \.agent.rawValue) { entry in
                agentSection(entry)
                rule("-")
            }
            subtotal
            rule("=")
            footer
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .background(Self.paperBackground)
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text("tu")
                .font(Self.titleFont)
                .foregroundStyle(Self.ink)
                .frame(maxWidth: .infinity, alignment: .center)
            Text("AI CODING USAGE RECEIPT")
                .font(Self.labelFont)
                .foregroundStyle(Self.ink)
                .frame(maxWidth: .infinity, alignment: .center)
            Text("ALL-TIME")
                .font(Self.subtitleFont)
                .foregroundStyle(Self.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var dateRow: some View {
        dotLeader(label: "Date:", value: Self.dateFormatter.string(from: receipt.generatedAt))
    }

    private func agentSection(_ entry: UsageReceipt.AgentEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.agent.receiptLabel.uppercased())
                .font(Self.labelFont)
                .foregroundStyle(Self.ink)
            ForEach(Array(entry.models.enumerated()), id: \.offset) { _, model in
                dotLeader(label: "  \(model.modelName)", value: "\(WallColors.formatCount(model.totalTokens))")
            }
            dotLeader(label: "  - input", value: WallColors.formatCost(entry.inputCost))
            dotLeader(label: "  - output", value: WallColors.formatCost(entry.outputCost))
            dotLeader(label: "  - cache", value: WallColors.formatCost(entry.cacheCost))
        }
    }

    private var subtotal: some View {
        VStack(alignment: .leading, spacing: 2) {
            dotLeader(label: "SUBTOTAL", value: WallColors.formatCost(receipt.entries.reduce(0) { $0 + $1.totalCost }))
            dotLeader(label: "Tokens", value: "\(WallColors.formatCount(receipt.entries.reduce(0) { $0 + $1.totalTokens }))")
            dotLeader(label: "Requests", value: "\(WallColors.formatCount(receipt.totalRequests))")
            dotLeader(label: "Streak", value: "\(receipt.currentStreak)d (Best \(receipt.longestStreak)d)")
            dotLeader(label: "Active days", value: "\(receipt.activeDays)")
        }
    }

    private var footer: some View {
        Text("Thank you, come again")
            .font(Self.bodyFont)
            .foregroundStyle(Self.ink)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func rule(_ ch: String) -> some View {
        Text(String(repeating: ch, count: 36))
            .font(Self.bodyFont)
            .foregroundStyle(Self.inkSecondary)
    }

    private func dotLeader(label: String, value: String) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(Self.bodyFont)
                .foregroundStyle(Self.ink)
            Text(String(repeating: ".", count: dotCount(label: label, value: value)))
                .font(Self.bodyFont)
                .foregroundStyle(Self.inkSecondary)
            Text(value)
                .font(Self.bodyFont)
                .foregroundStyle(Self.ink)
            Spacer(minLength: 0)
        }
    }

    private func dotCount(label: String, value: String) -> Int {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)]
        let labelW = (label as NSString).size(withAttributes: attrs).width
        let valueW = (value as NSString).size(withAttributes: attrs).width
        let dotAdvance = ("." as NSString).size(withAttributes: attrs).width
        return max(0, Int((Self.contentWidth - labelW - valueW) / dotAdvance))
    }
}
