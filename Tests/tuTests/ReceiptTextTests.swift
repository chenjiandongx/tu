import Testing
import Foundation
import CoreGraphics
@testable import tu

@Suite struct ReceiptTextTests {
    private func makeReceipt(
        dateRange: UsageReceipt.DateRange? = nil,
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
            dateRange: dateRange,
            models: models,
            inputTokens: 0, outputTokens: 0, cacheTokens: 0,
            totalTokens: totalTokens,
            inputCost: inputCost, outputCost: outputCost, cacheCost: cacheCost,
            totalRequests: totalRequests
        )
    }

    // Defaulted username wrapper so existing render() callsites stay terse
    // without bumping the parameter through every test that doesn't care
    // about the User row.
    private func renderText(_ receipt: UsageReceipt) -> String {
        ReceiptText.render(receipt, username: SettingsStore.defaultUsername)
    }

    @Test func renderHasHeaderFooterAndRules() {
        let text = renderText(makeReceipt())
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        // Outer frame: top and bottom borders are +---...---+.
        let border = "+" + String(repeating: "-", count: ReceiptText.width + 2) + "+"
        #expect(lines.first == border)
        #expect(lines.last == border)

        // Header/footer rows live inside the frame, wrapped in "| ... |".
        #expect(lines[1].contains("AI CODING USAGE RECEIPT"))
        #expect(lines[lines.count - 2].contains("made with tu"))
        #expect(lines[lines.count - 3].contains("HAPPY VIBE CODING"))

        // Inner heavy/light rules are full-width runs of = / - wrapped by the frame.
        let innerEquals = lines.filter { $0.contains("=") && !$0.contains("+") }
        #expect(innerEquals.count == 2)
        #expect(innerEquals.allSatisfy { $0.filter { $0 == "=" }.count == ReceiptText.width })

        let innerDashes = lines.filter { $0.contains("-") && !$0.contains("+") && !$0.contains("|") == false && $0.hasPrefix("|") }
        #expect(innerDashes.count >= 2)
    }

    @Test func renderedReceiptRowsMatchFrameWidth() {
        let text = renderText(makeReceipt(
            models: [UsageReceipt.ModelLine(modelName: "gpt-5", totalTokens: 1_234)],
            totalTokens: 1_234
        ))
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        // Inner width + 2 frame chars + 2 padding spaces.
        #expect(lines.allSatisfy { $0.count == ReceiptText.width + 4 })
    }

    @Test func dottedRowFitsWidthWhenLabelAndValueAreShort() {
        let text = renderText(makeReceipt(
            models: [UsageReceipt.ModelLine(modelName: "gpt-5", totalTokens: 1_234)]
        ))
        // Model rows are indented as " - gpt-5".
        let modelLine = text.split(separator: "\n").first { $0.contains("- gpt-5") }
        #expect(modelLine != nil)
        #expect(modelLine?.hasPrefix("|  - gpt-5") == true)
        #expect(modelLine?.hasPrefix("|   - gpt-5") == false)
        // Frame wraps the inner row with "| " and " |" — total length is width + 4.
        #expect(modelLine?.count == ReceiptText.width + 4)
        #expect(modelLine?.contains("...") == true)
        #expect(modelLine?.hasSuffix("1.23K |") == true)
    }

    @Test func dottedRowOverflowsWhenLabelAndValueExceedWidth() {
        // Label is " - " (3 chars) + name; needs to overflow the inner width.
        let longName = String(repeating: "x", count: 50)
        let text = renderText(makeReceipt(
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
        let text = renderText(makeReceipt(models: models))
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
        let text = renderText(makeReceipt(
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
        let inputLine = text.split(separator: "\n").first { $0.contains("- INPUT") }.map(String.init)
        let outputLine = text.split(separator: "\n").first { $0.contains("- OUTPUT") }.map(String.init)
        let cacheLine = text.split(separator: "\n").first { $0.contains("- CACHE") }.map(String.init)
        #expect(inputLine?.hasPrefix("|  - INPUT") == true)
        #expect(outputLine?.hasPrefix("|  - OUTPUT") == true)
        #expect(cacheLine?.hasPrefix("|  - CACHE") == true)
        #expect(inputLine?.hasPrefix("|   - INPUT") == false)
        #expect(outputLine?.hasPrefix("|   - OUTPUT") == false)
        #expect(cacheLine?.hasPrefix("|   - CACHE") == false)
        #expect(text.contains("- input") == false)
        #expect(text.contains("- output") == false)
        #expect(text.contains("- cache") == false)
        // Token total is rendered as USAGE value (5.0M).
        #expect(text.contains("$12.34"))
        #expect(text.contains("5.00M"))
        // TXN line present.
        #expect(text.contains("TXN:"))
        #expect(text.contains("Requests") == false)
    }

    @Test func dateRowUsesReceiptDateWithoutTime() {
        let receipt = makeReceipt()
        let text = renderText(receipt)
        // generatedAt = 1700000000 = 2023-11-14 22:13:20 UTC. Local TZ shifts
        // the day ±1, but year-month is stable across all TZs.
        #expect(text.contains("2023/11"))
        #expect(text.contains("22:13") == false)
    }

    @Test func userRowAppearsBetweenTxnAndDate() {
        let lines = renderText(makeReceipt())
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        let txnIndex = lines.firstIndex { $0.contains("TXN:") }
        let userIndex = lines.firstIndex { $0.contains("User:") }
        let dateIndex = lines.firstIndex { $0.contains("Date:") }

        guard let txnIndex, let userIndex, let dateIndex else {
            Issue.record("expected TXN, User, and Date rows")
            return
        }

        #expect(lines[userIndex].contains("@vibe-coder"))
        #expect(txnIndex < userIndex)
        #expect(userIndex < dateIndex)
    }

    @Test func renderUsesCustomUsername() {
        let text = ReceiptText.render(makeReceipt(), username: "alice")
        let userLine = text.split(separator: "\n").first { $0.contains("User:") }
        #expect(userLine?.contains("@alice") == true)
    }

    @Test func renderAutoPrependsAtSign() {
        let text = ReceiptText.render(makeReceipt(), username: "bob")
        let userLine = text.split(separator: "\n").first { $0.contains("User:") }
        #expect(userLine?.contains("@bob") == true)
        #expect(userLine?.contains("@@") == false)
    }

    @Test func sanitizeStripsIllegalChars() {
        #expect(SettingsStore.sanitize("Al ice!@#") == "Alice")
        #expect(SettingsStore.sanitize("a_b-c") == "a_b-c")
    }

    @Test func sanitizeKeepsLongUsernamesUpToStorageLimit() {
        let username = String(repeating: "a", count: 50)
        #expect(SettingsStore.maxUsernameLength == 64)
        #expect(SettingsStore.sanitize(username) == username)
    }

    @Test func sanitizeTruncatesOnlyBeyondStorageLimit() {
        let username = String(repeating: "a", count: 80)
        #expect(SettingsStore.sanitize(username).count == SettingsStore.maxUsernameLength)
    }

    @Test func longUsernameIsEllipsizedOnlyInReceiptUserRow() {
        let username = "avery_long_username_that_should_be_saved_but_shortened_inside_receipts"
        let text = ReceiptText.render(makeReceipt(), username: username)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let userLine = lines.first { $0.contains("User:") }

        #expect(userLine != nil)
        #expect(lines.allSatisfy { $0.count == ReceiptText.width + 4 })
        #expect(userLine?.contains("@avery_long") == true)
        #expect(userLine?.contains("...") == true)
        #expect(userLine?.contains("receipts") == true)
        #expect(userLine?.contains(username) == false)
    }

    @Test func dateRowUsesSingleSelectedDate() {
        let receipt = makeReceipt(dateRange: UsageReceipt.DateRange(start: "2026-06-19", end: "2026-06-19"))
        let text = renderText(receipt)

        #expect(text.contains("Date:"))
        #expect(text.contains("2026/06/19"))
        #expect(text.contains("2026-06-19") == false)
        #expect(text.contains("03:38") == false)
    }

    @Test func dateRowUsesSelectedDateRange() {
        let receipt = makeReceipt(dateRange: UsageReceipt.DateRange(start: "2026-06-19", end: "2026-06-20"))
        let text = renderText(receipt)

        #expect(text.contains("2026/06/19 - 2026/06/20"))
        #expect(text.contains("2026-06-19") == false)
    }

    @Test func txnIdIsHexWithDash() {
        let text = renderText(makeReceipt())
        // TXN line: "TXN: XXXX-XXXX" where X is uppercase hex.
        let txnLine = text.split(separator: "\n").first { $0.contains("TXN:") }
        #expect(txnLine != nil)
        let pattern = "TXN: [0-9A-F]{4}-[0-9A-F]{4}"
        #expect((txnLine?.range(of: pattern, options: .regularExpression)) != nil)
    }

    @Test func receiptScrollHeightFitsSingleModelTextWithoutClipping() {
        let text = renderText(makeReceipt(
            models: [UsageReceipt.ModelLine(modelName: "gpt-5", totalTokens: 1_234)],
            totalTokens: 1_234,
            totalCost: 0.01,
            inputCost: 0.01
        ))
        let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
        let fullTextHeight = CGFloat(lineCount) * ReceiptLayout.textLineHeight + ReceiptLayout.verticalPadding
        let height = ReceiptLayout.preferredScrollHeight(for: text)

        #expect(height >= fullTextHeight)
        #expect(height < ReceiptLayout.maxScrollHeight)
    }

    @Test func receiptScrollHeightCapsLongReceipts() {
        let models = (1...80).map {
            UsageReceipt.ModelLine(modelName: "model-\($0)", totalTokens: $0 * 100)
        }
        let text = renderText(makeReceipt(models: models, totalTokens: 324_000))

        #expect(ReceiptLayout.maxScrollHeight == 600)
        #expect(ReceiptLayout.preferredScrollHeight(for: text) == ReceiptLayout.maxScrollHeight)
    }
}
