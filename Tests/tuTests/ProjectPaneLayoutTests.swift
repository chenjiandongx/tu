import Testing
@testable import tu

@Test func testProjectPaneLayoutAllowsMoreRowsThanOriginalCap() {
    let shortListHeight = ProjectPaneLayout.contentHeight(rowCount: 2, chromeHeight: ProjectPaneLayout.projectHeaderHeight)
    let longListHeight = ProjectPaneLayout.contentHeight(rowCount: 50, chromeHeight: ProjectPaneLayout.projectHeaderHeight)

    #expect(shortListHeight < ProjectPaneLayout.maxContentHeight)
    #expect(shortListHeight == ProjectPaneLayout.projectHeaderHeight + ProjectPaneLayout.rowHeight * 2)
    #expect(longListHeight == ProjectPaneLayout.maxContentHeight)
}

@Test func testProjectPaneLayoutCapsVisibleRowsAtFourteen() {
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 50) == ProjectPaneLayout.rowHeight * 14)
    #expect(ProjectPaneLayout.maxContentHeight == ProjectPaneLayout.projectHeaderHeight + ProjectPaneLayout.maxScrollHeight)
    #expect(ProjectPaneLayout.listScrollHeight(rowCount: 50) == ProjectPaneLayout.maxScrollHeight)
    #expect(ProjectPaneLayout.listContentHeight(rowCount: 50) == ProjectPaneLayout.maxContentHeight)
}

@Test func testProjectPaneLayoutScrollHeightTracksVisibleRows() {
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 2) == ProjectPaneLayout.rowHeight * 2)
    #expect(ProjectPaneLayout.scrollHeight(rowCount: 50) == ProjectPaneLayout.maxScrollHeight)
}

@Test func testProjectPaneLayoutDrillDownScrollHeightTracksVisibleRows() {
    #expect(ProjectPaneLayout.drillDownScrollHeight(rowCount: 2) == ProjectPaneLayout.rowHeight * 2)
    // At least one row tall (empty-state floor), capped at the drill-down budget.
    #expect(ProjectPaneLayout.drillDownScrollHeight(rowCount: 0) == ProjectPaneLayout.rowHeight)
    #expect(ProjectPaneLayout.drillDownScrollHeight(rowCount: 50) == ProjectPaneLayout.rowHeight * 10)
    #expect(ProjectPaneLayout.drillDownVisibleRows < ProjectPaneLayout.maxVisibleRows)
}

@Test func testModelPaneLayoutCapsScrollHeightAtMax() {
    let capped = ModelPaneLayout.listScrollHeight(rowCount: 50)
    #expect(ModelPaneLayout.maxVisibleRows == 13)
    #expect(capped == ModelPaneLayout.rowHeight * 13)
    #expect(capped == ModelPaneLayout.listScrollHeight(rowCount: ModelPaneLayout.maxVisibleRows))
    #expect(capped > ModelPaneLayout.listScrollHeight(rowCount: 6))
}

@Test func testModelAndProjectPaneLayoutsDiverge() {
    #expect(ProjectPaneLayout.maxVisibleRows == 14)
    #expect(ModelPaneLayout.maxVisibleRows == 13)
}
