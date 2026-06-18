import Testing
import Foundation
@testable import tu

@Suite struct ReceiptTextTests {
    private func makeReceipt(
        models: [UsageReceipt.ModelLine] = [],
        totalTokens: Int = 0,
        totalRequests: Int = 0,
        totalCost: Double = 0,
        inputCost: Double = 0,
        outputCost: Double = 0,
        cacheCost: Double = 0
    ) -> UsageReceipt {
        UsageReceipt(
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            models: models,
            inputTokens: 0, outputTokens: 0, cacheTokens: 0,
            totalTokens: totalTokens,
            inputCost: inputCost, outputCost: outputCost, cacheCost: cacheCost,
            totalRequests: totalRequests
        )
    }

    @Test func renderHasHeaderFooterAndRules() {
        let text = ReceiptText.render(makeReceipt())
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        // Outer frame: top and bottom borders are +---...---+.
        let border = "+" + String(repeating: "-", count: ReceiptText.width + 2) + "+"
        #expect(lines.first == border)
        #expect(lines.last == border)

        // Header/footer rows live inside the frame, wrapped in "| ... |".
        #expect(lines[1].contains("AI CODING USAGE RECEIPT"))
        #expect(lines[lines.count - 2].contains("Thank you, come again"))

        // Inner heavy/light rules are still full-width runs of = / -, now also
        // wrapped by the frame's | ... |.
        let innerEquals = lines.filter { $0.contains("=") && !$0.contains("+") }
        #expect(innerEquals.count == 2)
        #expect(innerEquals.allSatisfy { $0.filter { $0 == "=" }.count == ReceiptText.width })

        let innerDashes = lines.filter { $0.contains("-") && !$0.contains("+") && !$0.contains("|") == false && $0.hasPrefix("|") }
        #expect(innerDashes.count >= 2)
    }

    @Test func dottedRowFitsWidthWhenLabelAndValueAreShort() {
        let text = ReceiptText.render(makeReceipt(
            models: [UsageReceipt.ModelLine(modelName: "gpt-5", totalTokens: 1_234)]
        ))
        // Model rows are now indented as "  - gpt-5".
        let modelLine = text.split(separator: "\n").first { $0.contains("- gpt-5") }
        #expect(modelLine != nil)
        // Frame wraps the inner row with "| " and " |" — total length is width + 4.
        #expect(modelLine?.count == ReceiptText.width + 4)
        #expect(modelLine?.contains("...") == true)
        #expect(modelLine?.hasSuffix("1.2K |") == true)
    }

    @Test func dottedRowOverflowsWhenLabelAndValueExceedWidth() {
        // Label is "  - " (4 chars) + name; needs to overflow the inner width.
        let longName = String(repeating: "x", count: 50)
        let text = ReceiptText.render(makeReceipt(
            models: [UsageReceipt.ModelLine(modelName: longName, totalTokens: 50)]
        ))
        let modelLine = text.split(separator: "\n").first { $0.contains(longName) }
        #expect(modelLine != nil)
        // Overflow breaks frame alignment on this row only — line wider than width + 4.
        #expect((modelLine?.count ?? 0) > ReceiptText.width + 4)
        // No dots inserted when overflow — label and value butt directly.
        #expect(modelLine?.contains(".") == false)
    }

    @Test func perModelLinesPreserveOrder() {
        let models = [
            UsageReceipt.ModelLine(modelName: "alpha", totalTokens: 100),
            UsageReceipt.ModelLine(modelName: "beta", totalTokens: 200),
            UsageReceipt.ModelLine(modelName: "gamma", totalTokens: 300)
        ]
        let text = ReceiptText.render(makeReceipt(models: models))
        let alphaRange = text.range(of: "alpha")
        let betaRange = text.range(of: "beta")
        let gammaRange = text.range(of: "gamma")
        #expect(alphaRange != nil)
        #expect(betaRange != nil)
        #expect(gammaRange != nil)
        #expect(alphaRange!.lowerBound < betaRange!.lowerBound)
        #expect(betaRange!.lowerBound < gammaRange!.lowerBound)
    }

    @Test func summaryBlockContainsAllKeyRows() {
        let text = ReceiptText.render(makeReceipt(
            totalTokens: 5_000_000,
            totalRequests: 423,
            totalCost: 12.34,
            inputCost: 4.00,
            outputCost: 6.00,
            cacheCost: 2.34
        ))
        // Section headers (right-aligned).
        #expect(text.contains("TOKENS"))
        #expect(text.contains("COST"))
        // Section totals — USAGE (tokens) and TOTAL (cost).
        #expect(text.contains("USAGE"))
        #expect(text.contains("TOTAL"))
        // Cost breakdown.
        #expect(text.contains("- input"))
        #expect(text.contains("- output"))
        #expect(text.contains("- cache"))
        // Token total is rendered as USAGE value (5.0M), not as "Tokens" label.
        #expect(text.contains("$12.34"))
        #expect(text.contains("5.0M"))
        // TXN line present.
        #expect(text.contains("TXN:"))
        // Requests no longer rendered.
        #expect(text.contains("Requests") == false)
    }

    @Test func dateRowUsesReceiptTimestamp() {
        let receipt = makeReceipt()
        let text = ReceiptText.render(receipt)
        // generatedAt = 1700000000 = 2023-11-14 22:13:20 UTC. Local TZ shifts
        // the day ±1, but year-month is stable across all TZs.
        #expect(text.contains("2023-11"))
    }

    @Test func txnIdIsHexWithDash() {
        let text = ReceiptText.render(makeReceipt())
        // TXN line: "TXN: XXXX-XXXX" where X is uppercase hex.
        let txnLine = text.split(separator: "\n").first { $0.contains("TXN:") }
        #expect(txnLine != nil)
        let pattern = "TXN: [0-9A-F]{4}-[0-9A-F]{4}"
        #expect((txnLine?.range(of: pattern, options: .regularExpression)) != nil)
    }
}
