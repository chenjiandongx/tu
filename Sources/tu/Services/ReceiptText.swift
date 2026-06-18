import Foundation

enum ReceiptText {
    static let width = 50

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd  HH:mm"
        return f
    }()

    static func render(_ receipt: UsageReceipt) -> String {
        var inner: [String] = []
        inner.append(center("tu"))
        inner.append(center("AI CODING USAGE RECEIPT"))
        inner.append(rule("="))
        inner.append(dotted("Date:", dateFormatter.string(from: receipt.generatedAt)))
        inner.append(rule("-"))
        for model in receipt.models {
            inner.append(dotted(model.modelName, WallColors.formatCount(model.totalTokens)))
        }
        inner.append(rule("-"))
        inner.append(dotted("SUBTOTAL", WallColors.formatCost(receipt.totalCost)))
        inner.append(dotted("  - input", WallColors.formatCost(receipt.inputCost)))
        inner.append(dotted("  - output", WallColors.formatCost(receipt.outputCost)))
        inner.append(dotted("  - cache", WallColors.formatCost(receipt.cacheCost)))
        inner.append(dotted("Tokens", WallColors.formatCount(receipt.totalTokens)))
        inner.append(dotted("Requests", WallColors.formatCount(receipt.totalRequests)))
        inner.append(rule("="))
        inner.append(center("Thank you, come again"))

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

    private static func dotted(_ label: String, _ value: String) -> String {
        let dots = max(0, width - label.count - value.count)
        return label + String(repeating: ".", count: dots) + value
    }

    private static func rule(_ ch: String) -> String {
        String(repeating: ch, count: width)
    }

    private static func pad(_ s: String, to target: Int) -> String {
        if s.count >= target { return s }
        return s + String(repeating: " ", count: target - s.count)
    }
}
