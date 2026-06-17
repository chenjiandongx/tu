import Foundation

enum FileParserConstants {
    // 64 KiB matches typical filesystem block size; amortizes read() without bloating peak buffer on huge rollouts.
    static let readChunkSize = 64 * 1024
}
