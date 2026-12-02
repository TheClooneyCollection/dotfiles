// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import IndexStoreDB
import SwiftSyntax

/// Reads a fresh database per run so results never survive a changed build/index store.
public func indexStoreFindings(
    storePath: String,
    sources: [String: String],
    options: Options = .init(),
) throws -> ExternalFindings {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    process.arguments = ["--find", "swift"]
    process.standardOutput = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard
        process.terminationStatus == 0,
        let swift = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
        !swift.isEmpty
    else {
        throw IndexAnalysisError.toolchainUnavailable
    }

    let libraryPath = URL(fileURLWithPath: swift).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("lib/libIndexStore.dylib").path
    guard FileManager.default.fileExists(atPath: storePath) else {
        throw IndexAnalysisError.missingStore(storePath)
    }

    let database = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: database) }
    let index = try IndexStoreDB(
        storePath: URL(fileURLWithPath: storePath).resolvingSymlinksInPath().standardizedFileURL
            .path,
        databasePath: database.path,
        library: IndexStoreLibrary(dylibPath: libraryPath),
        waitUntilDoneInitializing: true,
    )
    index.pollForUnitChangesAndWait()
    // An incomplete index would misclassify test-only references as unused.
    for path in sources.keys {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let indexed = index.dateOfLatestUnitFor(filePath: url.path) else {
            throw IndexAnalysisError.unindexedFile(path)
        }

        if
            let modified = try url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate,
            modified > indexed
        {
            throw IndexAnalysisError.staleFile(path)
        }
    }
    var findings: [Finding] = []
    for (path, text) in sources.sorted(by: { $0.key < $1.key }) where !options.isTest(path: path) {
        let absolute = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        guard index.dateOfLatestUnitFor(filePath: absolute) != nil else {
            throw IndexAnalysisError.unindexedFile(path)
        }

        let file = Source(path: path, text: text)
        let visitor = RuleVisitor(file: file)
        visitor.walk(file.tree)
        let hiddenTypes = Set(visitor.types.filter(\.hidden)
            .map { $0.names.joined(separator: ".") })
        let occurrences = index.symbolOccurrences(inFilePath: absolute)
        for occurrence in occurrences where !occurrence.roles.intersection([
            .definition,
            .declaration,
        ]).isEmpty {
            guard
                occurrence.symbol.kind != .parameter,
                !occurrence.roles.contains(.implicit),
                // Accessors inherit the owning property's visibility and witness role.
                !occurrence.relations.contains(where: {
                    !$0.roles.intersection([.overrideOf, .accessorOf]).isEmpty
                }),
                let declaration = indexedDeclaration(file: file, occurrence: occurrence),
                isInternalDeclaration(node: declaration, hiddenTypes: hiddenTypes)
            else {
                continue
            }

            let uses = index.occurrences(ofUSR: occurrence.symbol.usr, roles: .reference)
            var references = Set(uses.map(\.location.path))
            // Types used in a callable signature must remain as visible as that callable.
            if occurrence.symbol.kind == .typealias {
                for use in uses
                    where URL(fileURLWithPath: use.location.path).resolvingSymlinksInPath()
                    .path == absolute
                {
                    guard let owner = indexedDeclaration(file: file, occurrence: use)
                    else {
                        continue
                    }

                    let body = owner.as(FunctionDeclSyntax.self)?.body ?? owner
                        .as(InitializerDeclSyntax.self)?.body
                    guard
                        let body, file.converter.position(
                            ofLine: use.location.line,
                            column: use.location.utf8Column,
                        ) < body.positionAfterSkippingLeadingTrivia
                    else {
                        continue
                    }

                    for callable in occurrences where !callable.roles.intersection([
                        .definition,
                        .declaration,
                    ]).isEmpty && callable.symbol.kind != .parameter {
                        if indexedDeclaration(file: file, occurrence: callable)?.id == owner.id {
                            references.formUnion(index.occurrences(
                                ofUSR: callable.symbol.usr,
                                roles: .reference,
                            ).map(\.location.path))
                        }
                    }
                }
            }
            // A synthesized memberwise initializer exposes its stored properties to callers.
            if
                let variable = declaration.as(VariableDeclSyntax.self),
                variable.bindings.allSatisfy({ $0.accessorBlock == nil }),
                let container = declaration.parent?.parent?.parent?.parent?
                    .as(StructDeclSyntax.self),
                !container.memberBlock.members
                    .contains(where: { $0.decl.is(InitializerDeclSyntax.self) })
            {
                let nominal = occurrences.first {
                    $0.symbol.kind == .struct && indexedDeclaration(file: file, occurrence: $0)?
                        .id == container.id
                }
                let constructors = nominal.map {
                    index.occurrences(relatedToUSR: $0.symbol.usr, roles: .childOf)
                } ?? []
                for constructor in constructors where constructor.symbol.kind == .constructor {
                    references.formUnion(index.occurrences(
                        ofUSR: constructor.symbol.usr,
                        roles: .reference,
                    ).map(\.location.path))
                }
            }
            // Inferred enum cases and synthesized initializers reference children, not the type
            // token.
            if
                declaration.is(StructDeclSyntax.self) || declaration
                    .is(EnumDeclSyntax.self) || declaration.is(ClassDeclSyntax.self)
            {
                for child in index.occurrences(
                    relatedToUSR: occurrence.symbol.usr,
                    roles: .childOf,
                ) {
                    references.formUnion(index.occurrences(
                        ofUSR: child.symbol.usr,
                        roles: .reference,
                    ).map(\.location.path))
                }
            }
            if
                references
                    .allSatisfy({
                        URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL
                            .path == absolute })
            {
                findings.append(Finding(
                    path: path,
                    line: file.line(node: declaration),
                    rule: "single-use-internal",
                    message: "Review visibility of \(occurrence.symbol.name); no other file references it.",
                    severity: .error,
                ))
            }
        }
    }
    return ExternalFindings(rules: ["single-use-internal": .error], findings: Array(Set(findings)))
}

public enum IndexAnalysisError: Error, CustomStringConvertible {
    case toolchainUnavailable
    case missingStore(String)
    case unindexedFile(String)
    case staleFile(String)

    public var description: String {
        let recovery = "Rebuild the index: run scripts/style-check.sh, or set STYLE_INDEX_STORE to a fresh index store."
        switch self {
        case .toolchainUnavailable:
            return "Swift toolchain unavailable."
        case let .missingStore(path):
            return "Index store missing at \(path). \(recovery)"
        case let .unindexedFile(path):
            return "File not indexed: \(path). \(recovery)"
        case let .staleFile(path):
            return "Index is stale for \(path). \(recovery)"
        }
    }
}

private func indexedDeclaration(file: Source, occurrence: SymbolOccurrence) -> Syntax? {
    // IndexStore columns are UTF-8 byte columns, as are SwiftSyntax source locations.
    guard
        let token = file.tree.tokens(viewMode: .sourceAccurate).first(where: {
            let location = file.converter.location(for: $0.positionAfterSkippingLeadingTrivia)
            return location.line == occurrence.location.line && location.column == occurrence
                .location
                .utf8Column
        })
    else {
        return nil
    }

    var parent = token.parent
    while let node = parent {
        if node.is(DeclSyntax.self) {
            return node
        }
        parent = node.parent
    }
    return nil
}

private func modifiers(node: Syntax) -> DeclModifierListSyntax? {
    if let value = node.as(StructDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(ClassDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(EnumDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(ActorDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(ProtocolDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(FunctionDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(InitializerDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(VariableDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(TypeAliasDeclSyntax.self) {
        return value.modifiers
    }
    if let value = node.as(ExtensionDeclSyntax.self) {
        return value.modifiers
    }
    return nil
}

private func isInternalDeclaration(node: Syntax, hiddenTypes: Set<String>) -> Bool {
    guard
        let own = modifiers(node: node), !node.is(ExtensionDeclSyntax.self),
        !own
            .contains(where: {
                ["private", "fileprivate", "public", "open", "package", "override"]
                    .contains($0.name.text) && $0.detail == nil
            })
    else {
        return false
    }

    // Runtime entry points and Objective-C exported declarations are not represented by Swift
    // references.
    if
        !attributes(node: node).isDisjoint(with: [
            "main",
            "objc",
            "objcMembers",
            "IBAction",
            "IBOutlet",
            "NSManaged",
        ])
    {
        return false
    }
    var parent = node.parent
    while let current = parent {
        let inherited = attributes(node: current)
        if
            inherited.contains("objcMembers") ||
            (inherited.contains("main") && node.as(FunctionDeclSyntax.self)?.name.text == "main")
        {
            return false
        }
        if
            let ext = current.as(ExtensionDeclSyntax.self),
            !own.contains(where: { $0.name.text == "internal" }),
            ext.modifiers
                .contains(where: { ["public", "open", "package"].contains($0.name.text) })
        {
            return false
        }
        if
            let ext = current.as(ExtensionDeclSyntax.self),
            hiddenTypes.contains(ext.extendedType.trimmedDescription)
        {
            return false
        }
        if
            current.is(ProtocolDeclSyntax.self) || current.is(FunctionDeclSyntax.self) || current
                .is(InitializerDeclSyntax.self) || current.is(ClosureExprSyntax.self)
        {
            return false
        }
        if
            let access = modifiers(node: current),
            access
                .contains(where: { ["private", "fileprivate"].contains($0.name.text) && $0.detail == nil
                })
        {
            return false
        }
        parent = current.parent
    }
    return true
}

private func attributes(node: Syntax) -> Set<String> {
    Set(node.children(viewMode: .sourceAccurate).compactMap { $0.as(AttributeListSyntax.self) }
        .flatMap { list in
            list.compactMap { $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription }
        })
}
