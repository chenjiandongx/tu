import Testing
@testable import tu

@Test func testFormatCountRawNumber() {
    #expect(WallColors.formatCount(0) == "0")
    #expect(WallColors.formatCount(500) == "500")
    #expect(WallColors.formatCount(999) == "999")
}

@Test func testFormatCountThousands() {
    #expect(WallColors.formatCount(1000) == "1.0K")
    #expect(WallColors.formatCount(1500) == "1.5K")
}

@Test func testFormatCountMillions() {
    #expect(WallColors.formatCount(1_000_000) == "1.0M")
    #expect(WallColors.formatCount(2_500_000) == "2.5M")
}

@Test func testFormatCountBillions() {
    #expect(WallColors.formatCount(1_000_000_000) == "1.0B")
    #expect(WallColors.formatCount(3_700_000_000) == "3.7B")
}
