import Foundation

/// MCP über Streamable HTTP, nur JSON-Antworten (kein SSE). Ein Tool: report_status.
public final class MCPHandler {
    public static let toolName = "report_status"

    static let instructions = """
    Report your working state with report_status: state=running when you start a task; \
    waiting when you wait for an answer or approval from the human; done when the task is \
    finished; error when you abort; ended when the session ends. name is a short project name, \
    path (optional) the absolute path of your working directory.
    """

    static let toolDefinition: [String: Any] = [
        "name": toolName,
        "description": "Reports your own working state to the status display on the desk.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "state": ["type": "string", "enum": AgentEvent.states,
                          "description": "running | waiting (for the human) | done | error | ended"],
                "name": ["type": "string", "description": "short project name"],
                "project": ["type": "string"],
                "detail": ["type": "string", "description": "one line, e.g. what you are waiting for"],
                "url": ["type": "string", "description": "link to the PR, issue or session"],
                "path": ["type": "string",
                         "description": "absolute path of the working directory, e.g. /Users/name/project"],
            ],
            "required": ["state", "name"],
        ] as [String: Any],
    ]

    /// Höchstzahl gleichzeitig gemerkter Sitzungen; älteste zuerst verdrängt.
    static let maxSessions = 256

    private let onEvent: (AgentEvent) -> Void
    /// Klienten je Sitzung, plus Einfügereihenfolge zur Verdrängung der ältesten Sitzung.
    private let clients = Locked<(byID: [String: String], order: [String])>(([:], []))

    public init(onEvent: @escaping (AgentEvent) -> Void) { self.onEvent = onEvent }

    public func handle(_ request: HTTPRequest) -> HTTPResponse {
        guard request.method == "POST" else { return .json(405, ["error": "POST only"]) }
        guard let message = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] else {
            return rpcError(id: NSNull(), code: -32700, "parse error")
        }
        guard let method = message["method"] as? String else {
            return rpcError(id: message["id"] ?? NSNull(), code: -32600, "invalid request")
        }
        guard let id = message["id"] else { return HTTPResponse(status: 202) } // Notification
        let params = message["params"] as? [String: Any] ?? [:]
        let session = request.headers["mcp-session-id"]

        switch method {
        case "initialize":
            let sessionID = UUID().uuidString
            let client = (params["clientInfo"] as? [String: Any])?["name"] as? String ?? "mcp"
            clients.mutate { state in
                state.byID[sessionID] = client
                state.order.append(sessionID)
                if state.order.count > Self.maxSessions {
                    let oldest = state.order.removeFirst()
                    state.byID.removeValue(forKey: oldest)
                }
            }
            var response = rpcResult(id: id, [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "status-display", "version": "1.0"],
                "instructions": Self.instructions,
            ])
            response.headers["Mcp-Session-Id"] = sessionID
            return response
        case "ping":
            return rpcResult(id: id, [:])
        case "tools/list":
            return rpcResult(id: id, ["tools": [Self.toolDefinition]])
        case "tools/call":
            guard params["name"] as? String == Self.toolName else {
                return rpcError(id: id, code: -32602, "unknown tool")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            let name = args["name"] as? String ?? ""
            let client = session.flatMap { s in clients.value.byID[s] } ?? "mcp"
            let event = AgentEvent(source: "mcp:\(client)", session: session ?? name,
                                   state: args["state"] as? String ?? "",
                                   name: name.isEmpty ? nil : name, project: args["project"] as? String,
                                   detail: args["detail"] as? String, url: args["url"] as? String,
                                   path: args["path"] as? String)
            do {
                try event.validate()
                onEvent(event)
                return rpcResult(id: id, ["content": [["type": "text", "text": "ok"]]])
            } catch {
                let text = (error as? AgentEventError)?.message ?? "\(error)"
                return rpcResult(id: id, ["content": [["type": "text", "text": text]], "isError": true])
            }
        default:
            return rpcError(id: id, code: -32601, "method not found: \(method)")
        }
    }

    private func rpcResult(id: Any, _ result: [String: Any]) -> HTTPResponse {
        .json(200, ["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func rpcError(id: Any, code: Int, _ message: String) -> HTTPResponse {
        .json(200, ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }
}
