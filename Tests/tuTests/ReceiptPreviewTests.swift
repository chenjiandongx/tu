import Testing
import Foundation
@testable import tu

@MainActor
@Test func generateReceiptPreview() throws {
    let cacheURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("tu", isDirectory: true)
        .appendingPathComponent("cache.db")

    let store = CacheStore(dbPath: cacheURL.path)
    guard let receipt = store.receiptData(agent: nil, dateRange: nil) else {
        Issue.record("no receipt data — is the real cache present?")
        return
    }
    print("receipt entries: \(receipt.entries.count), total cost: \(receipt.entries.reduce(0) { $0 + $1.totalCost })")

    guard let png = ReceiptExporter.renderPNG(receipt: receipt) else {
        Issue.record("render failed")
        return
    }

    let outURL = URL(fileURLWithPath: "/tmp/tu-receipt-preview.png")
    try png.write(to: outURL)
    print("wrote \(outURL.path) (\(png.count) bytes)")
}
