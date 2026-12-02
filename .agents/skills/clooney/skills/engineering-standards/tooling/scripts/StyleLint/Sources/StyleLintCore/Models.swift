// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation

public enum Severity: String, Codable, Sendable { case error, advisory }

public struct Finding: Codable, Hashable, Sendable {
    public var path: String
    public var line: Int
    public var rule: String
    public var message: String
    public var severity: Severity = .error

    public init(
        path: String,
        line: Int,
        rule: String,
        message: String,
        severity: Severity = .error,
    ) {
        self.path = path
        self.line = line
        self.rule = rule
        self.message = message
        self.severity = severity
    }

    enum CodingKeys: String, CodingKey { case path, line, rule, message }
    public var formatted: String {
        "\(path):\(line): \(severity == .error ? "warning" : "note"): \(rule) \(message)"
    }
}

public struct ExternalFindings: Codable, Sendable {
    public var version: Int
    public var rules: [String: Severity]
    public var findings: [Finding]

    public init(version: Int = 1, rules: [String: Severity] = [:], findings: [Finding] = []) {
        self.version = version
        self.rules = rules
        self.findings = findings
    }

    public static func decode(data: Data) throws -> ExternalFindings {
        let result = try JSONDecoder().decode(Self.self, from: data)
        guard
            result.version == 1,
            result.findings.allSatisfy({ $0.line > 0 && result.rules[$0.rule] != nil })
        else {
            throw ValidationError.invalidExternal
        }

        return result
    }
}

public enum ValidationError: Error { case invalidExternal }

public struct Options: Sendable {
    public var testSuffix: String
    public init(testSuffix: String = "Tests") { self.testSuffix = testSuffix }
    public func isTest(path: String) -> Bool {
        path.split(separator: "/").dropLast().contains { $0.hasSuffix(testSuffix) }
    }
}
