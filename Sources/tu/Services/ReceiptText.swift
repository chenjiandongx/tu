import Foundation

enum ReceiptText {
    static let width = 48

    private static let generatedDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = FormatLocale.posix
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    static func render(_ receipt: UsageReceipt, username: String) -> String {
        var inner: [String] = []
        inner.append(center("AI CODING USAGE RECEIPT"))
        inner.append(rule("="))
        inner.append("TXN: \(txnID(from: receipt.generatedAt))")
        inner.append(dotted("User:", receiptUsername(username)))
        inner.append(dotted("Date:", displayDate(for: receipt)))
        inner.append(rule("-"))
        inner.append(rightHeader("TOKENS"))
        inner.append(dotted("USAGE", WallColors.formatCount(receipt.totalTokens)))
        for model in receipt.models {
            inner.append(dotted(" - \(model.modelName)", WallColors.formatCount(model.totalTokens)))
        }
        inner.append(rule("-"))
        inner.append(rightHeader("COST"))
        inner.append(dotted("TOTAL", WallColors.formatCost(receipt.totalCost)))
        inner.append(dotted(" - INPUT", WallColors.formatCost(receipt.inputCost)))
        inner.append(dotted(" - OUTPUT", WallColors.formatCost(receipt.outputCost)))
        inner.append(dotted(" - CACHE", WallColors.formatCost(receipt.cacheCost)))
        inner.append(rule("="))
        inner.append(center("HAPPY VIBE CODING"))
        inner.append(center("made with tu"))

        let border = "+" + String(repeating: "-", count: width + 2) + "+"
        var framed: [String] = [border]
        for line in inner {
            framed.append("| " + pad(line, to: width) + " |")
        }
        framed.append(border)
        return framed.joined(separator: "\n")
    }

    private static func center(_ s: String) -> String {
        String(repeating: " ", count: max(0, (width - s.count) / 2)) + s
    }

    private static func rightHeader(_ s: String) -> String {
        String(repeating: " ", count: max(0, width - s.count)) + s
    }

    private static func dotted(_ label: String, _ value: String) -> String {
        let dots = max(0, width - label.count - value.count)
        return label + String(repeating: ".", count: dots) + value
    }

    private static func receiptUsername(_ username: String) -> String {
        let value = "@\(username)"
        let maxValueWidth = width - "User:".count
        return middleEllipsize(value, to: maxValueWidth)
    }

    private static func middleEllipsize(_ value: String, to limit: Int) -> String {
        guard value.count > limit, limit > 3 else { return value }
        let prefixCount = (limit - 3) / 2
        let suffixCount = limit - 3 - prefixCount
        return String(value.prefix(prefixCount)) + "..." + String(value.suffix(suffixCount))
    }

    private static func rule(_ ch: String) -> String {
        String(repeating: ch, count: width)
    }

    static func displayDate(for receipt: UsageReceipt) -> String {
        guard let range = receipt.dateRange else {
            return generatedDateFormatter.string(from: receipt.generatedAt)
        }
        let start = slashDate(range.start)
        let end = slashDate(range.end)
        return start == end ? start : "\(start) - \(end)"
    }

    private static func slashDate(_ date: String) -> String {
        date.replacingOccurrences(of: "-", with: "/")
    }

    private static func pad(_ s: String, to target: Int) -> String {
        if s.count >= target { return s }
        return s + String(repeating: " ", count: target - s.count)
    }

    // Same second → same TXN. Hex of unix timestamp, formatted as XXXX-XXXX.
    static func txnID(from date: Date) -> String {
        let seconds = Int(date.timeIntervalSince1970) & 0xFFFFFFFF
        let hex = String(seconds, radix: 16, uppercase: true)
        let padded = String(repeating: "0", count: max(0, 8 - hex.count)) + hex
        let trimmed = padded.suffix(8)
        return "\(trimmed.prefix(4))-\(trimmed.dropFirst(4))"
    }
}
