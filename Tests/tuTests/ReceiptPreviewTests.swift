import Testing
import Foundation
import AppKit
@testable import tu

@MainActor
@Test func copyReceiptCopiesRenderedText() {
    let receipt = UsageReceipt(
        generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
        dateRange: UsageReceipt.DateRange(start: "2026-06-19", end: "2026-06-19"),
        models: [UsageReceipt.ModelLine(modelName: "gpt-5", totalTokens: 1_234)],
        inputTokens: 1_000,
        outputTokens: 200,
        cacheTokens: 34,
        totalTokens: 1_234,
        inputCost: 0.01,
        outputCost: 0.02,
        cacheCost: 0.03,
        totalRequests: 1
    )

    ReceiptExporter.copy(receipt: receipt, username: SettingsStore.defaultUsername)

    #expect(NSPasteboard.general.string(forType: .string) == ReceiptText.render(receipt, username: SettingsStore.defaultUsername))
}
