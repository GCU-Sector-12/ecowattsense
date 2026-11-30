import Foundation
import Testing
@testable import EcoWattSenseCore

private let deviceID = UUID(uuidString: "5F0C1E7A-3B9D-4C1E-8A52-0D6E4F7B9A11")!

private func example(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/contract"))
    return try Data(contentsOf: url)
}

// MARK: - Cleaning the name

@Test func aNameIsTrimmed() {
    #expect(DeviceName.clean("  Lab 1 PC 03  ") == "Lab 1 PC 03")
}

@Test func nothingMeansNoName() {
    #expect(DeviceName.clean(nil) == nil)
    #expect(DeviceName.clean("") == nil)
    #expect(DeviceName.clean("   \n\t ") == nil)
}

@Test func lineBreaksAndOtherControlCharactersAreDropped() {
    #expect(DeviceName.clean("Lab\n1\tPC\u{0007} 03") == "Lab1PC 03")
}

@Test func lettersOfAnyLanguageStay() {
    #expect(DeviceName.clean("Pracownia 2, komputer 7 ąęł") == "Pracownia 2, komputer 7 ąęł")
}

@Test func aLongNameIsCutToSixtyCharacters() {
    let cut = DeviceName.clean(String(repeating: "a", count: 100))

    #expect(cut?.count == 60)
}

@Test func aCutDoesNotLeaveASpaceAtTheEnd() {
    let text = String(repeating: "a", count: 59) + " bbb"

    #expect(DeviceName.clean(text) == String(repeating: "a", count: 59))
}

// MARK: - The contract

@Test func aRegistrationIsWrittenExactlyAsTheContractExample() throws {
    let registration = DeviceRegistration(deviceName: "Lab 1 PC 03", os: "windows", deviceType: "desktop")

    let written = try #require(JSONSerialization.jsonObject(with: Wire.encoder().encode(registration)) as? NSDictionary)
    let expected = try #require(JSONSerialization.jsonObject(with: example("device-registration")) as? NSDictionary)

    #expect(written == expected)
}

@Test func noNameIsWrittenAsNullSoTheServerClearsTheOldOne() throws {
    let written = try #require(JSONSerialization.jsonObject(with: Wire.encoder().encode(DeviceRegistration(deviceName: nil))) as? [String: Any])

    #expect(written["device_name"] is NSNull)
    #expect(written["os"] as? String == "macos")
    #expect(written["device_type"] as? String == "laptop")
}

@Test func readsTheAnswerOfTheServer() throws {
    let answer = try Wire.decoder().decode(DeviceAnswer.self, from: example("device-answer"))

    #expect(answer.deviceID == deviceID)
    #expect(answer.deviceName == "Lab 1 PC 03")
    #expect(answer.created)
}

// MARK: - What the server confirmed

@Test func theConfirmedRegistrationSurvivesARestart() {
    let store = ClientFiles(directory: temporaryDirectory()).registrationStore

    #expect(store.load() == nil)
    store.save(AcknowledgedRegistration(name: "Lab 1 PC 03"))
    #expect(store.load() == AcknowledgedRegistration(name: "Lab 1 PC 03"))
}

@Test func aRegistrationWithoutANameIsNotTheSameAsNoRegistration() {
    let store = ClientFiles(directory: temporaryDirectory()).registrationStore

    store.save(AcknowledgedRegistration(name: nil))

    #expect(store.load() == AcknowledgedRegistration(name: nil))
}

@Test func forgettingTheRegistrationRemovesTheFile() {
    let files = ClientFiles(directory: temporaryDirectory())
    files.registrationStore.save(AcknowledgedRegistration(name: "x"))

    files.registrationStore.save(nil)

    #expect(files.registrationStore.load() == nil)
    #expect(!FileManager.default.fileExists(atPath: files.registration.path))
}

@Test func theNameIsKeptInTheSettingsInUseAndCleaned() {
    let box = SettingsBox()
    #expect(box.deviceName == nil)

    box.setDeviceName("  Lab 1  ")
    #expect(box.deviceName == "Lab 1")

    box.setDeviceName("")
    #expect(box.deviceName == nil)
}

@Test func theServerNeverChangesTheNameInTheSettingsInUse() {
    let box = SettingsBox()
    box.setDeviceName("Mine")

    box.update(server: ServerSettings.standard)

    #expect(box.deviceName == "Mine")
}
