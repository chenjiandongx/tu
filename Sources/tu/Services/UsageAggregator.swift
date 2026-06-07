import Foundation

struct UsageAggregator {
    func aggregate(messages: [AssistantMessage]) -> [String: DailyUsage] {
        var result = [String: DailyUsage]()

        for msg in messages {
            if result[msg.date] == nil {
                result[msg.date] = .empty(date: msg.date)
            }
            result[msg.date]?.merge(msg)
        }

        // Build per-agent breakdown
        var agentDataByDate = [String: [Agent: (msgs: [AssistantMessage], sessions: Set<String>)]]()
        for msg in messages {
            if agentDataByDate[msg.date] == nil {
                agentDataByDate[msg.date] = [:]
            }
            if agentDataByDate[msg.date]?[msg.agent] == nil {
                agentDataByDate[msg.date]?[msg.agent] = (msgs: [], sessions: [])
            }
            agentDataByDate[msg.date]?[msg.agent]?.msgs.append(msg)
            agentDataByDate[msg.date]?[msg.agent]?.sessions.insert(msg.sessionId)
        }

        for (date, agentData) in agentDataByDate {
            for (agent, data) in agentData {
                let usage = data.msgs.reduce(DailyUsage.AgentDayUsage(
                    inputTokens: 0, outputTokens: 0,
                    cacheCreationTokens: 0, cacheReadTokens: 0,
                    totalTokens: 0, sessionCount: 0, models: []
                )) { acc, msg in
                    DailyUsage.AgentDayUsage(
                        inputTokens: acc.inputTokens + msg.inputTokens,
                        outputTokens: acc.outputTokens + msg.outputTokens,
                        cacheCreationTokens: acc.cacheCreationTokens + msg.cacheCreationTokens,
                        cacheReadTokens: acc.cacheReadTokens + msg.cacheReadTokens,
                        totalTokens: acc.totalTokens + msg.inputTokens + msg.outputTokens + msg.cacheCreationTokens + msg.cacheReadTokens,
                        sessionCount: 0,
                        models: acc.models.union([msg.model])
                    )
                }
                result[date]?.perAgentBreakdown[agent] = DailyUsage.AgentDayUsage(
                    inputTokens: usage.inputTokens,
                    outputTokens: usage.outputTokens,
                    cacheCreationTokens: usage.cacheCreationTokens,
                    cacheReadTokens: usage.cacheReadTokens,
                    totalTokens: usage.totalTokens,
                    sessionCount: data.sessions.count,
                    models: usage.models
                )
            }
        }

        return result
    }

    func aggregateByProject(messages: [AssistantMessage]) -> [String: ProjectUsage] {
        var result = [String: ProjectUsage]()

        for msg in messages {
            guard !msg.projectPath.isEmpty else { continue }
            if result[msg.projectPath] == nil {
                result[msg.projectPath] = .empty(path: msg.projectPath)
            }
            result[msg.projectPath]?.merge(msg)
        }

        return result
    }
}
