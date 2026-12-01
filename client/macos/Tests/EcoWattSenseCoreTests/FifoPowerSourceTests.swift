import Foundation
import Testing
@testable import EcoWattSenseCore

private func fixturePath() throws -> String {
    let url = try #require(
        Bundle.module.url(
            forResource: "powermetrics-mac16-8", withExtension: "plist", subdirectory: "Fixtures"
        )
    )
    return url.path
}

/// Same shape as the real source: osascript starts a background writer that
/// opens the pipe. Without a reader already open, this hangs forever
/// (osascript waits for the writer's shell, the shell waits for a reader).
/// `cat` stands in for powermetrics, so no root is needed.
@Test(.timeLimit(.minutes(1)))
func readsFromBackgroundWriterWithoutDeadlock() async throws {
    let path = try fixturePath()
    let source = FifoPowerSource { fifo in
        let shell = "/bin/cat '\(path)' > '\(fifo.path)' 2>/dev/null < /dev/null &"
        try AppleScriptShell.run(shell, asAdministrator: false)
    }

    var samples: [PowerSample] = []
    for try await sample in source.samples() {
        samples.append(sample)
        if samples.count == 3 { break }
    }
    #expect(samples.count == 3)
    #expect(samples[0].cpuMillijoules == 3037)
}

@Test(.timeLimit(.minutes(1)))
func reportsAFailedWriterStart() async {
    let source = FifoPowerSource { _ in
        try AppleScriptShell.run("exit 3", asAdministrator: false)
    }

    var thrown: Error?
    do {
        for try await _ in source.samples() {}
    } catch {
        thrown = error
    }
    #expect(thrown is PowerMetricsError)
}
