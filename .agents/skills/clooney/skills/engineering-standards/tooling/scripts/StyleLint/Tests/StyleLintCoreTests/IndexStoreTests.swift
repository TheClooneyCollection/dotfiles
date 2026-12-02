// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import StyleLintCore
import Testing

@Test func compiledReferencesDistinguishOwnFileTestsAndInference() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = """
    // stylelint:disable:next single-use-internal - Deliberate local fixture
    func localHelper() {}
    func testOnlyHelper() {}
    func sharedHelper() {}
    struct LocalType {}
    enum Inferred { case value }
    private struct Hidden { func hidden() {} }
    extension Hidden { func hiddenExtension() {} }
    protocol Requirement { func required() }
    struct Witness: Requirement { func required() {} }
    struct V: CustomStringConvertible { var description: String { "" } }
    struct LocalComputed { var localValue: Int { 1 } }
    @main struct Entry { static func main() {} }
    struct Service {
        typealias Action = () -> Void
        init(action: Action) { action() }
    }
    struct Payload { let retained: Int }
    func sameFile() { localHelper(); _ = LocalType() }
    """
    let caller = """
    func caller() {
        sharedHelper()
        let _: Inferred = .value
        _ = Service(action: {})
        _ = Payload(retained: 1)
    }
    """
    let test = "func fromTests() { testOnlyHelper() }"
    let texts = ["Library.swift": source, "Caller.swift": caller, "FeatureTests/Tests.swift": test]
    var sources: [String: String] = [:]
    for (name, text) in texts {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
        sources[url.path] = text
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process
        .arguments = [
            "swiftc",
            "-parse-as-library",
            "-emit-module",
            "-module-name",
            "Fixture",
            "-o",
            root.appendingPathComponent("Fixture.swiftmodule").path,
            "-index-store-path",
            root.appendingPathComponent("index").path,
        ] + sources
        .keys.sorted()
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let result = try indexStoreFindings(
        storePath: root.appendingPathComponent("index").path,
        sources: sources,
    )
    let messages = result.findings.map(\.message).joined(separator: "\n")
    #expect(messages.contains("localHelper"))
    #expect(messages.contains("LocalType"))
    #expect(messages.contains("localValue"))
    for name in [
        "testOnlyHelper",
        "sharedHelper",
        "Inferred",
        "hidden",
        "Action",
        "retained",
        "fromTests",
        "hiddenExtension",
        "required()",
        "description",
        "Entry",
        "main()",
    ] {
        #expect(!messages.contains(name), "Unexpected finding for \(name): \(messages)")
    }
    let filtered = lint(sources: sources, external: result)
    #expect(!filtered.contains { $0.message.contains("localHelper") })
    #expect(!filtered.contains { $0.rule == "unused-suppression" })
    let unindexed = root.appendingPathComponent("MissingTests/Test.swift").path
    #expect(throws: (any Error).self) {
        try indexStoreFindings(
            storePath: root.appendingPathComponent("index").path,
            sources: sources.merging([unindexed: ""]) { _, new in new },
        )
    }
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(120)],
        ofItemAtPath: root.appendingPathComponent("Library.swift").path,
    )
    #expect(throws: (any Error).self) {
        try indexStoreFindings(
            storePath: root.appendingPathComponent("index").path,
            sources: sources,
        )
    }
}

@Test func missingIndexIsAnErrorInsteadOfAnEmptySuccess() {
    #expect(throws: (any Error).self) {
        try indexStoreFindings(storePath: "/nonexistent/semantic-index", sources: [:])
    }
}

// An unusable index reports the affected path and tells the caller how to recover.
@Test(arguments: [
    IndexAnalysisError.missingStore("/missing/index"),
    IndexAnalysisError.unindexedFile("/sources/New.swift"),
    IndexAnalysisError.staleFile("/sources/Changed.swift"),
])
func unusableIndexExplainsHowToRebuild(error: IndexAnalysisError) {
    let message = "\(error)"
    #expect(message.contains("run scripts/style-check.sh, or set STYLE_INDEX_STORE"))
    switch error {
    case let .missingStore(path),
         let .unindexedFile(path),
         let .staleFile(path):
        #expect(message.contains(path))
    case .toolchainUnavailable:
        Issue.record("Expected an index error")
    }
}
