import Testing
import Foundation
@testable import tu

@MainActor
@Suite struct ReceiptImageRendererTests {
    private func makeReceipt(
        models: [UsageReceipt.ModelLine] = []
    ) -> UsageReceipt {
        UsageReceipt(
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            dateRange: UsageReceipt.DateRange(start: "2026-06-26", end: "2026-06-26"),
            models: models,
            inputTokens: 840_000,
            outputTokens: 1_420_000,
            cacheTokens: 320_000,
            totalTokens: 5_420_000,
            inputCost: 0.84,
            outputCost: 1.42,
            cacheCost: 0.32,
            totalRequests: 423
        )
    }

    @Test func classicRenderProducesValidPngBytes() {
        let receipt = makeReceipt(models: [
            UsageReceipt.ModelLine(modelName: "claude-sonnet-4.5", totalTokens: 4_200_000),
            UsageReceipt.ModelLine(modelName: "claude-opus-4.5", totalTokens: 1_220_000)
        ])
        let data = ReceiptImageRenderer.renderPNG(receipt: receipt, username: "alice", theme: .classic)
        #expect(!data.isEmpty)
        // PNG magic header: 89 50 4E 47 0D 0A 1A 0A
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        #expect(data.count > 1024)
    }

    @Test func allThemesProduceNonEmptyPng() {
        let receipt = makeReceipt(models: [
            UsageReceipt.ModelLine(modelName: "claude-sonnet-4.5", totalTokens: 4_200_000)
        ])
        for theme in ReceiptTheme.allCases {
            let data = ReceiptImageRenderer.renderPNG(receipt: receipt, username: "alice", theme: theme)
            #expect(!data.isEmpty, "theme \(theme.id) produced empty PNG")
            #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]), "theme \(theme.id) missing PNG header")
        }
    }

    @Test func defaultFilenameUsesGeneratedDateTxnAndTheme() {
        // 1_700_000_000 = 2023-11-14/15 depending on local TZ — only assert
        // the year-month prefix and the .png suffix so the test is TZ-stable.
        // TXN suffix guarantees uniqueness across multiple receipts the same day.
        // Theme suffix disambiguates different visual variants of the same receipt.
        let receipt = makeReceipt()
        let filename = ReceiptExporter.defaultFilename(for: receipt, theme: .thermal)
        #expect(filename.hasPrefix("tu-receipt-2023111"))
        #expect(filename.hasSuffix("-thermal.png"))

        let txn = ReceiptText.txnID(from: receipt.generatedAt)
        #expect(filename == "tu-receipt-20231115-\(txn)-thermal.png"
                    || filename == "tu-receipt-20231114-\(txn)-thermal.png")
    }

    @Test func defaultFilenameIsUniquePerReceiptAndTheme() {
        // Two receipts built at different seconds must produce different filenames.
        let r1 = makeReceipt()
        let r2 = UsageReceipt(
            generatedAt: Date(timeIntervalSince1970: 1_700_000_001),
            dateRange: nil,
            models: [],
            inputTokens: 0, outputTokens: 0, cacheTokens: 0,
            totalTokens: 0,
            inputCost: 0, outputCost: 0, cacheCost: 0,
            totalRequests: 0
        )
        #expect(ReceiptExporter.defaultFilename(for: r1, theme: .classic)
                    != ReceiptExporter.defaultFilename(for: r2, theme: .classic))

        // Same receipt, different themes → different filenames.
        #expect(ReceiptExporter.defaultFilename(for: r1, theme: .thermal)
                    != ReceiptExporter.defaultFilename(for: r1, theme: .telegram))
    }
}
