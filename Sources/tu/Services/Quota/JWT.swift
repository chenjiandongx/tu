import Foundation

// Minimal JWT payload decoder for offline claim extraction (e.g. Codex's
// chatgpt_plan_type from auth.json's id_token). Does NOT verify signature —
// tu only reads claims for display, not for auth decisions.
enum JWT {
    static func payloadDictionary(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return nil }
        var base64 = String(parts[1])
        // JWT uses base64URL (- and _); pad to multiple of 4 for Data init.
        base64 = base64.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = (4 - base64.count % 4) % 4
        base64.append(String(repeating: "=", count: pad))
        guard let data = Data(base64Encoded: base64),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any]
        else { return nil }
        return dict
    }
}
