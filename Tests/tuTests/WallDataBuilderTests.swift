import Testing
@testable import tu

@Test func testClassifyEmptyValues() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 0, 0])
    #expect(result == [0, 0, 0])
}

@Test func testClassifySingleValue() {
    let builder = WallDataBuilder()
    let result = builder.classifyMetricValues([0, 100, 0])
    #expect(result == [0, 4, 0])
}

@Test func testClassifyMultipleValues() {
    let builder = WallDataBuilder()
    // 8 non-zero values: [10, 20, 30, 40, 50, 60, 70, 80]
    // q1=25%, q2=50%, q3=75%
    let values = [0, 10, 20, 30, 40, 50, 60, 70, 80]
    let result = builder.classifyMetricValues(values)
    #expect(result[0] == 0) // zero stays level 0
    #expect(result[1] == 1) // 10 <= q1
    #expect(result[8] == 4) // 80 > q3
}
