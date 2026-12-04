import Testing
@testable import tu

struct QuotaAgentTests {
    @Test(arguments: [
        (QuotaAgent.codex, "prolite", "ChatGPT (Pro)"),
        (.codex, "ProLite", "ChatGPT (Pro)"),
        (.codex, "pro", "ChatGPT (Pro)"),
        (.codex, "plus", "ChatGPT (Plus)"),
        (.codex, "unknown_plan", "ChatGPT (Unknown_Plan)"),
        (.codex, "prolite_future", "ChatGPT (Prolite_Future)"),
        (.codex, "", "ChatGPT"),
        (.codex, nil, "ChatGPT"),
        (.glm, "prolite", "GLM (Prolite)"),
        (.glm, "max", "GLM (Max)")
    ] as [(QuotaAgent, String?, String)])
    func formatsPlanLabel(agent: QuotaAgent, plan: String?, expected: String) {
        #expect(agent.displayName(plan: plan) == expected)
    }
}
