// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import StyleLintCore

struct UsageError: Error, CustomStringConvertible {
    let description: String
}

func run(arguments: [String]) throws -> Int32 {
    var paths: [String] = []
    var externalPath: String?
    var indexStorePath: String?
    var options = Options()
    var fix = false
    var checkFormat = false
    var index = 0
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--fix": fix = true

        case "--check-format": checkFormat = true

        case "--index-store",
             "--external",
             "--test-suffix",
             "--periphery":
            index += 1
            guard index < arguments.count
            else {
                throw UsageError(description: "Missing value for \(argument).")
            }

            switch argument {
            case "--index-store": indexStorePath = arguments[index]

            case "--external": externalPath = arguments[index]

            case "--test-suffix":
                guard !arguments[index].isEmpty
                else {
                    throw UsageError(description: "Test suffix must not be empty.")
                }

                options.testSuffix = arguments[index]

            default: throw UsageError(description: "--periphery: not implemented")
            }

        case "--": paths += arguments.dropFirst(index + 1); index = arguments.count

        default:
            guard !argument.hasPrefix("-")
            else {
                throw UsageError(description: "Unknown option: \(argument).")
            }

            paths.append(argument)
        }
        index += 1
    }
    guard !paths.isEmpty
    else {
        throw UsageError(
            description: "Usage: style-lint-syntax [--external FILE|-] [--index-store PATH] [--test-suffix Tests] PATH...",
        )
    }

    var external = ExternalFindings()
    if let path = externalPath {
        let data = try path == "-" ? FileHandle.standardInput
            .readToEnd() ?? Data() : Data(contentsOf: URL(fileURLWithPath: path))
        external = try ExternalFindings.decode(data: data)
    }
    var sources: [String: String] = [:]
    func read(path: String) throws {
        let url = URL(fileURLWithPath: path)
        let values = try url.resourceValues(forKeys: [
            .isSymbolicLinkKey,
            .isDirectoryKey,
            .isRegularFileKey,
        ])
        if values.isSymbolicLink == true {
            return
        }
        if values.isDirectory == true {
            let name = url.lastPathComponent
            if ["build", ".build", ".git"].contains(name) || name.hasSuffix(".xcodeproj") {
                return
            }
            for child in try FileManager.default.contentsOfDirectory(atPath: path).sorted() {
                try read(path: path.hasSuffix("/") ? path + child : path + "/" + child)
            }
        } else if values.isRegularFile == true, path.hasSuffix(".swift") {
            sources[path] = try String(contentsOf: url, encoding: .utf8)
        }
    }
    for path in paths {
        try read(path: path)
    }
    if fix || checkFormat {
        var changed = false
        for path in sources.keys.sorted() {
            let source = sources[path]!
            let result = format(source: source, path: path)
            if result != source {
                changed = true
                if fix {
                    try result.write(toFile: path, atomically: true, encoding: .utf8)
                }
                print(fix ? "Formatted \(path)" :
                    "\(path):1: warning: style-format syntax formatting needed")
            }
        }
        return checkFormat && changed ? 1 : 0
    }
    if let indexStorePath {
        let indexed = try indexStoreFindings(
            storePath: indexStorePath,
            sources: sources,
            options: options,
        )
        external.rules.merge(indexed.rules) { _, new in new }
        external.findings += indexed.findings
    }
    let findings = lint(sources: sources, external: external, options: options)
    for finding in findings {
        print(finding.formatted)
    }
    return findings.contains { $0.severity == .error } ? 1 : 0
}

do {
    try exit(run(arguments: Array(CommandLine.arguments.dropFirst())))
} catch {
    FileHandle.standardError.write(Data("style-lint-syntax: \(error)\n".utf8))
    exit(2)
}
