import Foundation
import Testing
@testable import GrantchCore

private func devinRequest(_ json: String, directory: String? = nil) throws -> ApprovalRequest {
    let input = try JSONDecoder().decode(DevinHookInput.self, from: Data(json.utf8))
    return try ApprovalRequest(devin: input, projectDirectory: directory, now: Date(timeIntervalSince1970: 100))
}

@Test func devinShowsTheCommandAndUsesTheProjectEnvironment() throws {
    let request = try devinRequest(#"""
        {"session_id":"s","prompt_id":"p","hook_event_name":"PermissionRequest","tool_name":"exec",
         "tool_input":{"command":"sudo rm -rf build","shell_id":"main","description":"Run tests"}}
        """#, directory: "/tmp/example")
    #expect(request.agent == "devin")
    #expect(request.sessionId == "s")
    #expect(request.turnId == "p")
    #expect(request.project == "example")
    #expect(request.cwd == "/tmp/example")
    #expect(request.command == "sudo rm -rf build  [shell: main]")
    #expect(request.detail == "Run tests")
    #expect(request.risk == .critical)
    #expect(request.expiresAt.timeIntervalSince(request.createdAt) == 300)
    #expect(request.sessionSuggestion == nil)
}

@Test func devinShowsFileTargetsAndFullMCPArguments() throws {
    let edit = try devinRequest(#"""
        {"session_id":"s","cwd":"/tmp/repo","hook_event_name":"PermissionRequest","tool_name":"edit",
         "tool_input":{"path":"~/.config/devin/config.json","new_string":"{}"}}
        """#)
    #expect(edit.project == "repo")
    #expect(edit.command == "edit ~/.config/devin/config.json")
    #expect(edit.risk == .critical)
    #expect(RiskAnalyzer.analyze(command: "write .devin/hooks.v1.json", cwd: "/").level == .critical)
    let mcp = try devinRequest(#"""
        {"session_id":"s","hook_event_name":"PermissionRequest","tool_name":"mcp__db__query",
         "tool_input":{"sql":"DROP TABLE orders","description":"List tables"}}
        """#)
    #expect(mcp.project == "Devin")
    #expect(mcp.command == #"mcp__db__query {"description":"List tables","sql":"DROP TABLE orders"}"#)
    #expect(mcp.risk == .critical)
}

@Test func devinReturnsTopLevelDecisionsOnlyForPermissionRequests() throws {
    let json = #"{"session_id":"s","hook_event_name":"PermissionRequest","tool_name":"exec","tool_input":{"command":"git status"}}"#
    let request = try devinRequest(json)
    for event in ["PreToolUse", "PostToolUse", "Stop", "SessionEnd"] {
        #expect(throws: GrantchError.self) {
            try devinRequest(json.replacingOccurrences(of: "PermissionRequest", with: event))
        }
    }
    let expectations: [(ApprovalDecision, String?)] = [
        (.allowOnce, "approve"), (.allowSession, "approve"), (.deny, "block"), (.denyAndStop, "block"), (.native, nil)
    ]
    for (decision, expected) in expectations {
        let response = ApprovalResponse(requestId: request.id, decision: decision)
        let data = try ClaudeOutput.data(for: response, request: request)
        let object = try JSONDecoder().decode([String: String].self, from: data)
        #expect(object["decision"] == expected)
        #expect(object["hookSpecificOutput"] == nil)
        if expected == nil { #expect(object.isEmpty) }
    }
}

@Test func devinCompletionUsesPromptAndSessionAndNeverCrossesAgents() throws {
    let json = #"{"session_id":"s","prompt_id":"turn-1","hook_event_name":"PermissionRequest","tool_name":"exec","tool_input":{"command":"git status"}}"#
    let request = try devinRequest(json)
    func completion(_ event: String, source: String = "devin") throws -> ApprovalCompletion {
        let data = Data(json.replacingOccurrences(of: "PermissionRequest", with: event).utf8)
        return try ApprovalCompletion(data: data, source: source)
    }
    let result = try completion("PostToolUse")
    #expect(result.matches(request))
    #expect(!result.matches(try devinRequest(json.replacingOccurrences(of: "turn-1", with: "turn-2"))))
    #expect(!result.matches(try devinRequest(json.replacingOccurrences(of: "git status", with: "git diff"))))
    #expect(!result.matches(try devinRequest(json.replacingOccurrences(of: #""s""#, with: #""other""#))))
    #expect(try !completion("Stop", source: "claude-code").matches(request))
    #expect(try completion("Stop").matches(request))
    let earlier = try devinRequest(json.replacingOccurrences(of: "turn-1", with: "earlier"))
    #expect(try !completion("Stop").matches(earlier))
    #expect(try completion("SessionEnd").matches(earlier))
    let end = try ApprovalCompletion(data: Data(#"{"session_id":"s","hook_event_name":"SessionEnd"}"#.utf8), source: "devin")
    #expect(end.matches(request))
}
