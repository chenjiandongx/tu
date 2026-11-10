import Foundation
import Czstd

// Decode-only wrapper over the vendored zstd decompressor, used for dsh's
// session.v4.jsonl.zstd logs. Every failure maps to nil rather than throwing:
// dsh rewrites session files via temp-file rename, so a frame can vanish or
// read truncated mid-refresh — callers treat that as "no data this cycle".
enum ZstdDecoder {
    // Generous bound for a decompressed session log; guards against runaway
    // growth on a corrupt/hostile frame header. Real logs are single-digit MB.
    private static let maxOutputBytes = 256 << 20
    private static let chunkSize = 1 << 16

    // zstd.h spells these ZSTD_CONTENTSIZE_UNKNOWN / _ERROR as (0ULL-1)/(0ULL-2);
    // the ULL arithmetic keeps the macros out of ClangImporter, so they are
    // restated here numerically.
    private static let contentSizeUnknown: UInt64 = 0xFFFF_FFFF_FFFF_FFFF
    private static let contentSizeError: UInt64 = 0xFFFF_FFFF_FFFF_FFFE

    static func decompress(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            guard let src = raw.baseAddress else { return nil }
            let dctx = ZSTD_createDCtx()
            defer { ZSTD_freeDCtx(dctx) }

            let contentSize = ZSTD_getFrameContentSize(src, raw.count)
            if contentSize != contentSizeUnknown, contentSize != contentSizeError,
               contentSize <= UInt64(maxOutputBytes),
               let single = decompressSingleFrame(dctx: dctx, src: src, srcSize: raw.count, size: Int(contentSize)) {
                return single
            }
            // No declared size, oversized, or a concatenated frame cluster
            // (the content-size probe only reports frame 1, whose one-shot
            // decode then overruns the destination) — streaming handles all.
            return decompressStreaming(dctx: dctx, src: src, srcSize: raw.count)
        }
    }

    // Fast path for the common dsh shape: one frame with a declared content
    // size (zstd CLI and streaming encoders both record it).
    private static func decompressSingleFrame(dctx: OpaquePointer?, src: UnsafeRawPointer, srcSize: Int, size: Int) -> Data? {
        // Data(count:) hands its zero-filled storage straight to zstd, so the
        // decoded result needs no final copy out of a scratch buffer.
        var dst = Data(count: size)
        let ret = dst.withUnsafeMutableBytes { raw in
            ZSTD_decompressDCtx(dctx, raw.baseAddress, raw.count, src, srcSize)
        }
        guard ZSTD_isError(ret) == 0 else { return nil }
        return dst
    }

    // Fallback for frames without a content size (and concatenated frames).
    // A positive ZSTD_decompressStream return means the DCtx still holds
    // decoded-but-unflushed output (up to one 128 KB block) even after the
    // input is exhausted, so the loop must keep calling until it returns 0 —
    // stopping at input exhaustion alone would silently truncate the tail.
    // Appends whatever decoded before a late error: a truncated final line
    // fails JSON parsing downstream anyway, which is the same outcome as
    // dropping it here.
    private static func decompressStreaming(dctx: OpaquePointer?, src: UnsafeRawPointer, srcSize: Int) -> Data? {
        var input = ZSTD_inBuffer(src: src, size: srcSize, pos: 0)
        var out = Data()
        out.reserveCapacity(chunkSize)
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var pendingFlush = true
        var lastInputPos = -1
        var lastOutCount = -1

        while input.pos < input.size || pendingFlush {
            let ret = chunk.withUnsafeMutableBytes { raw -> Int in
                var output = ZSTD_outBuffer(dst: raw.baseAddress, size: raw.count, pos: 0)
                let ret = ZSTD_decompressStream(dctx, &output, &input)
                if ZSTD_isError(ret) == 0, output.pos > 0 {
                    out.append(contentsOf: raw.bindMemory(to: UInt8.self)[..<output.pos])
                }
                return ret
            }
            guard ZSTD_isError(ret) == 0 else { break }
            if out.count > maxOutputBytes { return nil }
            pendingFlush = ret > 0

            // Progress guard: a round that consumed no input and produced no
            // output cannot make progress on any later round either.
            if input.pos == lastInputPos, out.count == lastOutCount {
                break
            }
            lastInputPos = input.pos
            lastOutCount = out.count
        }
        return out.isEmpty ? nil : out
    }
}
