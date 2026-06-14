import Testing
@testable import tu

@Test func testActiveSessionDetectorEmpty() {
    #expect(ActiveSessionDetector.isWorking(files: [], now: 1000) == false)
}

@Test func testActiveSessionDetectorAllStale() {
    let files = [
        (path: "/a.jsonl", mtime: 500),
        (path: "/b.jsonl", mtime: 700)
    ]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == false)
}

@Test func testActiveSessionDetectorMtimeEqualsNow() {
    let files = [(path: "/a.jsonl", mtime: 1000)]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == true)
}

@Test func testActiveSessionDetectorWithinThreshold() {
    let files = [(path: "/a.jsonl", mtime: 995)]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == true)
}

@Test func testActiveSessionDetectorOutsideThreshold() {
    let files = [(path: "/a.jsonl", mtime: 989)]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == false)
}

@Test func testActiveSessionDetectorMixedStaleAndFresh() {
    let files = [
        (path: "/stale.jsonl", mtime: 500),
        (path: "/fresh.jsonl", mtime: 995)
    ]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == true)
}

@Test func testActiveSessionDetectorMultiAllStale() {
    let files = [
        (path: "/a.jsonl", mtime: 500),
        (path: "/b.jsonl", mtime: 700),
        (path: "/c.jsonl", mtime: 800)
    ]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == false)
}

@Test func testActiveSessionDetectorBoundaryExclusive() {
    let files = [(path: "/a.jsonl", mtime: 990)]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == false)
}

@Test func testActiveSessionDetectorCustomThreshold() {
    let files = [(path: "/a.jsonl", mtime: 985)]
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 20) == true)
    #expect(ActiveSessionDetector.isWorking(files: files, now: 1000, threshold: 10) == false)
}
