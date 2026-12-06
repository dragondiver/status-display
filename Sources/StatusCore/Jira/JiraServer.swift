import Foundation

public struct JiraServer: Codable, Equatable, Identifiable {
    public var domain: String
    /// Das Token liegt im Speicher, aber nicht in den UserDefaults, sondern im Schlüsselbund
    /// (siehe `JiraTokenStore`, status-display#65).
    public var token: String
    public var email: String

    public var id: String { domain }

    public init(domain: String, email: String, token: String) {
        self.domain = domain; self.email = email; self.token = token
    }

    /// `userInfo`-Schlüssel für den Encoder: Menge der Domains, deren Token ausnahmsweise
    /// mitgeschrieben wird (Rückfall, wenn der Schlüsselbund nicht schreibbar war).
    static let includeTokenKey = CodingUserInfoKey(rawValue: "jiraIncludeTokenDomains")!

    private enum CodingKeys: String, CodingKey { case domain, email, token }

    // Alte Einstellungen enthalten `token` noch; das Dekodieren liest es für die Migration.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domain = try c.decode(String.self, forKey: .domain)
        email = try c.decode(String.self, forKey: .email)
        token = try c.decodeIfPresent(String.self, forKey: .token) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(domain, forKey: .domain)
        try c.encode(email, forKey: .email)
        if let domains = encoder.userInfo[Self.includeTokenKey] as? Set<String>, domains.contains(domain) {
            try c.encode(token, forKey: .token)
        }
    }
}
