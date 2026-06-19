import Testing
@testable import tu

@Test func testProjectPaneLayoutAllowsMoreRowsThanOriginalCap() {
    let shortListHeight = ProjectPaneLayout.contentHeight(rowCount: 2, chromeHeight: ProjectPaneLayout.projectHeaderHeight)
    let longListHeight = ProjectPaneLayout.contentHeight(rowCount: 50, chromeHeight: ProjectPaneLayout.projectHeaderHeight)

    #expect(shortListHeight < ProjectPaneLayout.maxContentHeight)
    #expect(shortListHeight == ProjectPaneLayout.projectHeaderHeight + ProjectPaneLayout.rowHeight * 2)
    #expect(longListHeight == ProjectPaneLayout.maxContentHeight)
}

@Test func testProjectPaneLayoutCapsVisibleRowsAtFifteen() {
    #expect(ProjectPaneLayout.maxVisibleRows == 15)
    #expect(ProjectPaneLayout.rowHeight == 28)
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 50) == ProjectPaneLayout.rowHeight * 15)
    #expect(ProjectPaneLayout.maxScrollHeight == 420)
    #expect(ProjectPaneLayout.maxContentHeight == ProjectPaneLayout.projectHeaderHeight + ProjectPaneLayout.maxScrollHeight)
    #expect(ProjectPaneLayout.listScrollHeight(rowCount: 50) == ProjectPaneLayout.maxScrollHeight)
    #expect(ProjectPaneLayout.listContentHeight(rowCount: 50) == ProjectPaneLayout.maxContentHeight)
}

@Test func testProjectPaneLayoutScrollHeightTracksVisibleRows() {
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 2) == ProjectPaneLayout.rowHeight * 2)
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 50) == ProjectPaneLayout.maxScrollHeight)
}

@Test func testProjectPaneLayoutDrillDownDoesNotShrinkBelowProjectList() {
    #expect(ProjectPaneLayout.drillDownRowCount(projectRowCount: 8, sessionRowCount: 2) == 8)
    #expect(ProjectPaneLayout.drillDownRowCount(projectRowCount: 2, sessionRowCount: 8) == 8)
}

@Test func testModelPaneLayoutUsesModelRowHeightAndCapsAtFifteen() {
    #expect(ModelPaneLayout.maxVisibleRows == 15)
    #expect(ModelPaneLayout.rowHeight == 28)
    #expect(ModelPaneLayout.listScrollHeight(rowCount: 6) == 168)
    #expect(ModelPaneLayout.listContentHeight(rowCount: 6) == 192)
    #expect(ModelPaneLayout.listScrollHeight(rowCount: 50) == 420)
    #expect(ModelPaneLayout.listContentHeight(rowCount: 50) == 444)
}
