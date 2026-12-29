import Foundation

/// Devin supplies the project root in DEVIN_PROJECT_DIR and identifies a
/// turn by prompt_id. Neither cwd nor a tool call ID is guaranteed on stdin.
public struct DevinHookInput: Decodable, Sendable {
    public let sessionId: String
    public let promptId: String?
    public let cwd: String?
    public let hookEventName: String
    public let toolName: String
    public let toolInput: [String: JSONValue]
    public let toolUseId: String?
    public let agentId: String?

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case promptId = "prompt_id"
        case cwd
        case hookEventName = "hook_event_name"
        case toolName = "tool_name"
        case toolInput = "tool_input"
        case toolUseId = "tool_use_id"
        case agentId = "agent_id"
    }
}

public extension ApprovalRequest {
    init(devin input: DevinHookInput, projectDirectory: String? = nil, now: Date = Date()) throws {
        guard input.hookEventName == "PermissionRequest" else {
            throw GrantchError.unsupportedEvent(input.hookEventName)
        }
        guard !input.sessionId.isEmpty, !input.toolName.isEmpty else { throw GrantchError.invalidInput }
        // A malformed shell request must not become an empty approval row,
        // including while auto-approval is active.
        if input.toolName == "exec" {
            let command = ToolSummary.text(input.toolInput["command"]) ?? ToolSummary.text(input.toolInput["cmd"])
            guard let command, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw GrantchError.invalidInput
            }
        }
        let directory = [input.cwd, projectDirectory].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        let summary = ToolSummary.describe(toolName: input.toolName, input: input.toolInput, agent: "devin")
        let analysis = RiskAnalyzer.analyze(command: summary, cwd: directory)
        protocolVersion = 1
        id = UUID().uuidString
        agent = "devin"
        sessionId = input.sessionId
        cwd = directory
        project = directory.isEmpty ? "Devin" : URL(fileURLWithPath: directory).lastPathComponent
        toolName = input.toolName
        command = summary
        risk = analysis.level
        riskReasons = analysis.reasons
        createdAt = now
        expiresAt = now.addingTimeInterval(300)
        permissionSuggestions = nil
        toolUseId = input.toolUseId
        turnId = input.promptId
        detail = input.toolInput["description"]?.stringValue
        subagentId = input.agentId
    }
}

public enum DevinOutput {
    public static func payload(for decision: ApprovalDecision) -> [String: String] {
        switch decision {
        case .allowOnce, .allowSession:
            return ["decision": "approve"]
        case .deny, .denyAndStop:
            return ["decision": "block", "reason": "Denied by the user in Grantch"]
        case .native:
            return [:]
        }
    }
}
