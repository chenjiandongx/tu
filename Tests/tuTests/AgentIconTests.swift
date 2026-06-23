import Testing
@testable import tu

@Suite struct AgentIconTests {
    @Test func everyAgentHasLoadedSVG() {
        // A missing SVG silently falls back to an SF Symbol in the UI; guard
        // the whole agent matrix against resource-bundle regressions.
        for agent in Agent.allCases {
            #expect(AgentIcon.images[agent] != nil, "missing SVG for \(agent.displayName) (iconName: \(agent.iconName))")
        }
    }

    @Test func everyQuotaAgentHasLoadedSVG() {
        for agent in QuotaAgent.allCases {
            #expect(AgentIcon.quotaImages[agent] != nil, "missing SVG for \(agent.displayName) (iconName: \(agent.iconName))")
        }
    }
}
