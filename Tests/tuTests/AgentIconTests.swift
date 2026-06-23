import Testing
@testable import tu

@Suite struct AgentIconTests {
    @Test func everyAgentHasLoadedSVG() {
        // Bundle.module must contain Icons/<name>.svg for each agent; a missing
        // file silently falls back to an SF Symbol in the UI, which is what the
        // Bundle.main → Bundle.module fix in loadSVG guards against.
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
