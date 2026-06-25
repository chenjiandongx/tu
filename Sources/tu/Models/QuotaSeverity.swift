import AppKit
import SwiftUI

// Shared severity bands so the menu bar icon tint and the quota summary bars
// agree on where "warning" and "critical" begin. Adjust the thresholds here
// once and both surfaces pick up the new cutoff.
/// Three-band severity (normal / warning / critical at 70% / 90% utilization) driving menu-bar tint and quota bars.
enum QuotaSeverity: Int, Comparable, Sendable {
    case normal
    case warning
    case critical

    static func resolve(from quotas: [QuotaAgent: SubscriptionQuota]) -> Self {
        quotas.values.reduce(.normal) { severity, quota in
            guard quota.success else { return severity }
            let quotaSeverity = quota.tiers.reduce(.normal) { tierSeverity, tier in
                max(tierSeverity, Self(utilization: tier.utilization))
            }
            return max(severity, quotaSeverity)
        }
    }

    // 70% / 90% mirror the green→orange→red progress-bar convention: warn before saturation, urgent at saturation.
    init(utilization: Double) {
        if utilization >= 90 {
            self = .critical
        } else if utilization >= 70 {
            self = .warning
        } else {
            self = .normal
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var swiftUIColor: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    var nsColor: NSColor {
        switch self {
        case .normal: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
    }
}
