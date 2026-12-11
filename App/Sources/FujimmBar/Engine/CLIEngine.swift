import Foundation

/// Drives the fujimm binary.
///
/// The CLI's safety policy (the card is opened read-only, nothing is written
/// outside --dest, free space is checked, eject is refused while the card
/// holds uncopied content) lives in main.swift and is proven by the test
/// suite against the built binary. The app calls that same binary, the way
/// the tests do, so it inherits every guarantee and re-implements none.
struct CLIEngine: FujimmEngine {
    let executable: URL

    /// Where to find fujimm. A GUI app does not inherit the shell's PATH, so
    /// the usual install locations are probed explicitly.
    static func locate() -> URL? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let override = ProcessInfo.processInfo.environment["FUJIMM_PATH"] {
            candidates.append(override)
        }
        // The app bundle ships its own copy in Contents/MacOS
        // (scripts/bundle-app.sh), version-locked with the app.
        if let bundled = Bundle.main.url(forAuxiliaryExecutable: "fujimm") {
            candidates.append(bundled.path)
        }
        let home = fm.homeDirectoryForCurrentUser.path
        candidates += [
            "\(home)/.local/bin/fujimm",
            "/usr/local/bin/fujimm",
            "/opt/homebrew/bin/fujimm",
        ]
        return candidates
            .first { fm.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    func listCards() async throws -> [CardInfo] {
        let result = try await ProcessRunner.run(executable, ["--list", "--json"])
        // No card is exit 1 with {"status":"no-card","cards":[],...}: not an error here.
        guard result.status == 0 || result.status == 1 else {
            throw EngineError.cli(status: result.status, message: result.stderrText)
        }
        struct Payload: Decodable { var cards: [CardInfo]? }
        guard let line = result.lastJSONLine else {
            throw EngineError.unreadableOutput("fujimm --list --json")
        }
        return try JSONDecoder().decode(Payload.self, from: line).cards ?? []
    }

    func report(for card: CardInfo, destination: URL, deep: Bool) async throws -> RunSummary {
        var args = ["--dry-run", "--json", "--source", card.path, "--dest", destination.path]
        if deep { args.append("--verify") }
        let result = try await ProcessRunner.run(executable, args)
        // 0: clean. 3: finished, but something could not be read; the summary
        // still describes the rest of the card, so it is still a report.
        guard result.status == 0 || result.status == 3 else {
            throw EngineError.cli(status: result.status, message: result.stderrText)
        }
        guard let line = result.lastJSONLine else {
            throw EngineError.unreadableOutput("fujimm --dry-run --json")
        }
        return try JSONDecoder().decode(RunSummary.self, from: line)
    }

    func importCard(
        _ card: CardInfo,
        destination: URL,
        options: ImportOptions
    ) -> AsyncThrowingStream<ImportEvent, Error> {
        let executable = self.executable
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var args = ["--json", "--source", card.path, "--dest", destination.path]
                    if options.verify { args.append("--verify") }
                    if options.ejectWhenDone { args.append("--eject") }
                    if let day = options.day { args += ["--since", day, "--until", day] }
                    // Progress lines need the phase 1 flag. An older fujimm would
                    // reject an unknown option, so ask before using it; without
                    // it the app still gets the final summary.
                    if await Self.supportsProgress(executable) {
                        args += ["--progress", "ndjson"]
                    }
                    let result = try await ProcessRunner.run(executable, args) { line in
                        if let event = Self.decode(line: line) {
                            continuation.yield(event)
                        }
                    }
                    // 0 ok, 3 partial, 130 interrupted: all print a summary.
                    if [0, 3, 130].contains(result.status) {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: EngineError.cli(
                            status: result.status, message: result.stderrText))
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Phase 1 progress contract (see docs/menubar-app.md)

    private static func supportsProgress(_ executable: URL) async -> Bool {
        guard let help = try? await ProcessRunner.run(executable, ["--help"]) else { return false }
        return help.stdoutText.contains("--progress")
    }

    /// One stdout line → event. `{"event":"progress",...}` lines report
    /// progress; the final summary line (no `event`, or `"event":"summary"`)
    /// ends the run.
    static func decode(line: String) -> ImportEvent? {
        guard line.hasPrefix("{"), let data = line.data(using: .utf8) else { return nil }
        struct Probe: Decodable { var event: String? }
        guard let probe = try? JSONDecoder().decode(Probe.self, from: data) else { return nil }

        switch probe.event {
        case "progress":
            struct Line: Decodable {
                var index: Int
                var total: Int
                var file: String
                var bytesDone: Int64
                var bytesTotal: Int64
                var rate: Double?
                var eta: Double?
            }
            guard let p = try? JSONDecoder().decode(Line.self, from: data) else { return nil }
            return .progress(ImportProgress(
                index: p.index, total: p.total, file: p.file,
                bytesDone: p.bytesDone, bytesTotal: p.bytesTotal,
                bytesPerSecond: p.rate ?? 0, eta: p.eta
            ))
        case nil, "summary":
            guard let summary = try? JSONDecoder().decode(RunSummary.self, from: data) else { return nil }
            return .finished(summary)
        default:
            return nil
        }
    }
}
