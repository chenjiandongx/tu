import CoreGraphics

enum ReceiptLayout {
    static let textLineHeight: CGFloat = 14
    static let contentTopPadding: CGFloat = 6
    static let contentBottomPadding: CGFloat = 4
    static let textBottomPadding: CGFloat = 4
    static let floatingCopyButtonSize: CGFloat = 30
    static let floatingCopyButtonTopPadding: CGFloat = 10
    static let floatingCopyButtonTrailingPadding: CGFloat = 10
    static let floatingExportButtonSize: CGFloat = 30
    static let floatingButtonsSpacing: CGFloat = 0
    static let verticalPadding = contentTopPadding + contentBottomPadding + textBottomPadding
    static let minScrollHeight: CGFloat = 260
    static let maxScrollHeight: CGFloat = 600
    static let exportCanvasWidth: CGFloat = 480
    static let exportPopoverPreviewHeight: CGFloat = 320

    static func preferredScrollHeight(for text: String) -> CGFloat {
        let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
        let fullHeight = CGFloat(lineCount) * textLineHeight + verticalPadding
        return min(max(fullHeight, minScrollHeight), maxScrollHeight)
    }
}
