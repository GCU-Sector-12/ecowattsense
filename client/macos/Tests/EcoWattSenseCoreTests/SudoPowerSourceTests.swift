import Testing
@testable import EcoWattSenseCore

@Test func theArgumentsAreExactlyWhatTheSudoersRuleAllows() {
    // Scripts/install-passwordless-powermetrics.sh allows exactly this command line.
    // If this changes, the script and every installed rule must change with it.
    #expect(SudoPowerSource.arguments == [
        "-n", "/usr/bin/powermetrics",
        "--samplers", "cpu_power,gpu_power,ane_power",
        "--format", "plist", "-i", "1000",
    ])
}

@Test func theInstallScriptAllowsTheSameArguments() throws {
    let path = #filePath
    let root = String(path.dropLast("Tests/EcoWattSenseCoreTests/SudoPowerSourceTests.swift".count))
    let script = try String(contentsOfFile: root + "Scripts/install-passwordless-powermetrics.sh", encoding: .utf8)
    // The script writes the commas with a backslash, as sudoers needs.
    #expect(script.contains(#"--samplers cpu_power\,gpu_power\,ane_power --format plist -i 1000"#))
}

@Test func sudoSayingItNeedsAPasswordMeansTheRuleIsNotInstalled() {
    #expect(SudoPowerSource.failure(status: 1, message: "sudo: a password is required\n") == .passwordlessNotSet)
    #expect(SudoPowerSource.failure(status: 1, message: "sudo: a terminal is required to read the password") == .passwordlessNotSet)
}

@Test func otherFailuresKeepTheirMessage() {
    let error = SudoPowerSource.failure(status: 70, message: "boom")
    #expect(error == .powermetricsFailed(status: 70, message: "boom"))
}

@Test func successIsNotAFailure() {
    #expect(SudoPowerSource.failure(status: 0, message: "") == nil)
}
