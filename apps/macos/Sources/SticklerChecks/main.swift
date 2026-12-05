import AppKit
@testable import SticklerCore
@testable import SticklerKit

/// A tiny test runner: `swift run SticklerChecks`. (The Command Line Tools' Swift Testing
/// doesn't discover tests, so the suite runs as a plain executable.)

nonisolated(unsafe) var failures: [String] = []
nonisolated(unsafe) var currentCheck = ""

struct RequireError: Error {}

func expect(_ condition: @autoclosure () -> Bool, file: StaticString = #fileID, line: UInt = #line) {
    if !condition() { failures.append("\(currentCheck) — \(file):\(line)") }
}

func require<T>(_ value: T?, file: StaticString = #fileID, line: UInt = #line) throws -> T {
    guard let value else {
        failures.append("\(currentCheck) — required value was nil at \(file):\(line)")
        throw RequireError()
    }
    return value
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    // Images made by checks and snapshots go to a scratch folder, never the real one.
    let imageDir = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-checks-images-\(UUID().uuidString)")
    ImageStore.shared = ImageStore(directory: imageDir)
    // As is the stylesheet for PDF and HTML export.
    ExportStyles.stylesheetOverride = FileManager.default.temporaryDirectory
        .appendingPathComponent("stickler-checks-css-\(UUID().uuidString)/stickler-pdf.css")
    if CommandLine.arguments.dropFirst().first == "snapshot" {
        do {
            try Snapshots.run(directory: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "snapshots")
            exit(0)
        } catch {
            print("Snapshot failed: \(error)")
            exit(1)
        }
    }
    if CommandLine.arguments.dropFirst().first == "fixtures" {
        do {
            try FormatConformanceTests.regenerate()
            exit(0)
        } catch {
            print("Regenerating fixtures failed: \(error)")
            exit(1)
        }
    }
    if CommandLine.arguments.dropFirst().first == "sync-fixtures" {
        do {
            try SyncMappingTests.regenerate()
            exit(0)
        } catch {
            print("Regenerating sync fixtures failed: \(error)")
            exit(1)
        }
    }
    if CommandLine.arguments.dropFirst().first == "server-sync" {
        do { try ServerSyncCheck.run(Array(CommandLine.arguments.dropFirst(2))) } catch {
            print("Server sync failed: \(error)")
            exit(1)
        }
    }
    if CommandLine.arguments.dropFirst().first == "typing-perf" {
        exit(TypingPerf.run() ? 0 : 1)
    }
    if CommandLine.arguments.dropFirst().first == "live" {
        do {
            try Snapshots.runLive(directory: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "snapshots")
            exit(0)
        } catch {
            print("Live capture failed: \(error)")
            exit(1)
        }
    }
    let filter = CommandLine.arguments.dropFirst().first
    var ran = 0
    LinkChipTests.stubLookups()  // Checks never look pages up on the network.
    for (name, body) in allChecks + appChecks + featureChecks + linkChecks + imageChecks + cropChecks + dragChecks + widgetChecks + pasteChecks + foldChecks + tableChecks + tableFormattingChecks + tableImageChecks + tableLinkChecks + exportChecks + collapseChecks + hrChecks + quoteChecks + tagChecks + mathHelperChecks + highlightChecks + stampChecks + multiCursorChecks + tableMultiCursorChecks + headingLinkChecks + numlistChecks + smartChecklistChecks + formatChecks + tocChecks + bugs7Checks + auditChecks + tableWidgetChecks + backAndForthChecks + bugs8Checks + conformanceChecks + syncMappingChecks + syncEngineChecks + liveEditChecks + textEditChecks + indentationChecks + stickyHeadingChecks + readerLayoutChecks where filter.map({ name.contains($0) }) ?? true {
        currentCheck = name
        ran += 1
        do { try body() } catch { if !(error is RequireError) { failures.append("\(name) threw \(error)") } }
    }
    if failures.isEmpty {
        print("✓ \(ran) checks passed")
        exit(0)
    }
    print("✗ \(failures.count) failure(s) in \(ran) checks:")
    failures.forEach { print("  • \($0)") }
    exit(1)
}
