import Testing
@testable import tu

@Suite struct ReceiptThemeTests {
    @Test func themeCountIsSix() {
        #expect(ReceiptTheme.allCases.count == 6)
    }

    @Test func idsMatchSpec() {
        let expected: Set<String> = [
            "classic", "thermal", "trattoria", "ledger", "cyber", "telegram"
        ]
        #expect(Set(ReceiptTheme.allCases.map(\.id)) == expected)
    }

    @Test func idsAreUnique() {
        let ids = ReceiptTheme.allCases.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func displayNameNonEmpty() {
        for theme in ReceiptTheme.allCases {
            #expect(!theme.displayName.isEmpty, "theme \(theme.id) has empty displayName")
        }
    }
}
