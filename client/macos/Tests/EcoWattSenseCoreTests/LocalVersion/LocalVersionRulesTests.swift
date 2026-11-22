import Foundation
import Testing
@testable import EcoWattSenseCore

// Tests of the pure rules of the local version listener. No network. Every case of the Windows
// Test-LocalVersion.ps1 is here, plus the rules of LocalVersionRules.cs that the script does not name.

private let allowed = "https://dev.ecowattsense.co.uk"
private let allowedOrigins = [allowed, "http://localhost:5173", "http://127.0.0.1:5173"]

/// A request head as a browser would send it.
private func request(_ method: String, _ path: String, _ extra: String = "") -> String {
    "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1:47613\r\n\(extra)"
}

/// The whole reply for a request head, with the version 1.2.3.
private func reply(_ head: String?) -> String {
    LocalVersionRules.buildResponse(LocalVersionRules.parseHead(head), version: "1.2.3")
}

private func bytes(_ text: String) -> Data { Data(text.utf8) }

// MARK: - Constants

@Test func thePortAndTheLimitAreFixed() {
    #expect(LocalVersionRules.port == 47613)
    #expect(LocalVersionRules.maxHeadBytes == 8192)
}

// MARK: - GET /version

@Test func getVersionGivesTheVersionAsJSON() {
    let text = reply(request("GET", "/version"))

    #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
    #expect(text.hasSuffix("\r\n\r\n{\"version\":\"1.2.3\"}"))
    #expect(text.contains("Content-Type: application/json"))
    #expect(text.contains("Content-Length: 19"))
    #expect(text.contains("Connection: close"))
}

@Test func withoutAnOriginThereAreNoCorsHeaders() {
    #expect(!reply(request("GET", "/version")).contains("Access-Control-"))
}

// MARK: - CORS

@Test(arguments: allowedOrigins)
func anAllowedOriginGetsTheCorsHeaders(origin: String) {
    let text = reply(request("GET", "/version", "Origin: \(origin)\r\n"))

    #expect(text.contains("Access-Control-Allow-Origin: \(origin)\r\n"))
    #expect(text.contains("Vary: Origin\r\n"))
    #expect(text.contains("Access-Control-Allow-Methods: GET"))
    #expect(text.contains("Access-Control-Max-Age: 600"))
    #expect(!text.contains("Private-Network"))
}

@Test(arguments: [
    "https://evil.example", "https://dev.ecowattsense.co.uk.evil.example", "http://localhost:5174", "null",
    "HTTPS://dev.ecowattsense.co.uk", "https://dev.ecowattsense.co.uk/", "",
])
func anUnknownOriginGetsTheAnswerWithoutCorsHeaders(origin: String) {
    let text = reply(request("GET", "/version", "Origin: \(origin)\r\n"))

    #expect(text.hasPrefix("HTTP/1.1 200"))
    #expect(!text.contains("Access-Control-"))
    #expect(!text.contains("Vary:"))
}

@Test func theOriginHeaderNameAndSpacesAreTreatedLikeHTTPDoes() {
    let text = reply(request("GET", "/version", "origin:   \(allowed)  \r\n"))

    #expect(text.contains("Access-Control-Allow-Origin: \(allowed)\r\n"))
}

// MARK: - OPTIONS

@Test func optionsIs204WithTheOriginAllowedAndNoBody() {
    let text = reply(request("OPTIONS", "/version", "Origin: \(allowed)\r\nAccess-Control-Request-Method: GET\r\n"))

    #expect(text.hasPrefix("HTTP/1.1 204 No Content\r\n"))
    #expect(text.contains("Access-Control-Allow-Origin: \(allowed)"))
    #expect(!text.contains("Private-Network"))
    #expect(!text.contains("Content-Length"))
    #expect(!text.contains("Content-Type"))
    #expect(text.hasSuffix("\r\n\r\n"))
}

@Test func thePrivateNetworkHeaderIsAnsweredWhenAsked() {
    let text = reply(request("OPTIONS", "/version", "Origin: \(allowed)\r\naccess-control-request-private-network: true\r\n"))

    #expect(text.contains("Access-Control-Allow-Private-Network: true"))
}

@Test func thePrivateNetworkValueIsComparedWithoutCaseAndOnlyTrueCounts() {
    let upper = reply(request("OPTIONS", "/version", "Origin: \(allowed)\r\nAccess-Control-Request-Private-Network: TRUE\r\n"))
    let other = reply(request("OPTIONS", "/version", "Origin: \(allowed)\r\nAccess-Control-Request-Private-Network: yes\r\n"))

    #expect(upper.contains("Access-Control-Allow-Private-Network: true"))
    #expect(!other.contains("Private-Network"))
}

@Test func aPreflightFromAnUnknownOriginGetsNoCorsHeaders() {
    let text = reply(request("OPTIONS", "/version", "Access-Control-Request-Private-Network: true\r\n"))

    #expect(text.hasPrefix("HTTP/1.1 204"))
    #expect(!text.contains("Access-Control-"))
}

// MARK: - Everything else is an empty 404

@Test(arguments: [
    ("GET", "/", ""), ("GET", "/version/", ""), ("GET", "/version?x=1", ""), ("POST", "/version", ""),
    ("DELETE", "/version", ""), ("GET", "/status", "Origin: \(allowed)\r\n"), ("get", "/version", ""),
    ("HEAD", "/version", ""), ("GET", "/VERSION", ""),
])
func anythingElseIsAnEmpty404ThatLeaksNothing(method: String, path: String, extra: String) {
    let text = reply(request(method, path, extra))

    #expect(text.hasPrefix("HTTP/1.1 404 Not Found\r\n"))
    #expect(text.hasSuffix("\r\n\r\n"))
    #expect(text.contains("Content-Length: 0"))
    #expect(!text.contains("Access-Control-"))
    #expect(!text.contains("1.2.3"))
}

// MARK: - Bad heads

@Test(arguments: [
    "GARBAGE", "GET /version", "GET /version HTTP/2 extra", "GET version HTTP/1.1", " /version HTTP/1.1",
    "GET /version FTP/1.0", "", "GET  /version HTTP/1.1", "GET /version HTTP/2.0", "GET /version HTTP/1.1 ",
])
func aBadRequestLineIsRefusedAndAnswered404(bad: String) {
    #expect(LocalVersionRules.parseHead(bad) == nil)
    #expect(reply(bad).hasPrefix("HTTP/1.1 404"))
}

@Test func aNilHeadIsRefused() {
    #expect(LocalVersionRules.parseHead(nil) == nil)
    #expect(reply(nil).hasPrefix("HTTP/1.1 404"))
}

@Test func anOversizedHeadIsRefused() {
    let big = "GET /version HTTP/1.1\r\nX: " + String(repeating: "a", count: 9000)

    #expect(LocalVersionRules.parseHead(big) == nil)
}

@Test func theLimitIsInBytesAndTheEdgeIsAllowed() {
    let prefix = "GET /version HTTP/1.1\r\nX: "
    let atLimit = prefix + String(repeating: "a", count: LocalVersionRules.maxHeadBytes - prefix.unicodeScalars.count)
    let over = atLimit + "a"

    #expect(LocalVersionRules.parseHead(atLimit) != nil)
    #expect(LocalVersionRules.parseHead(over) == nil)
}

@Test func aGoodHeadIsParsedWithItsOriginAndPrivateNetworkFlag() {
    let head = request("OPTIONS", "/version", "Origin: \(allowed)\r\nAccess-Control-Request-Private-Network: true\r\n")

    let parsed = LocalVersionRules.parseHead(head)

    #expect(parsed == LocalVersionRequest(method: "OPTIONS", path: "/version", origin: allowed, privateNetwork: true))
}

@Test func aHeadWithoutOriginHasNoOrigin() {
    let parsed = LocalVersionRules.parseHead(request("GET", "/version"))

    #expect(parsed == LocalVersionRequest(method: "GET", path: "/version", origin: nil, privateNetwork: false))
}

@Test func aHeaderLineWithoutAColonIsIgnored() {
    let parsed = LocalVersionRules.parseHead(request("GET", "/version", "nonsense\r\nOrigin: \(allowed)\r\n"))

    #expect(parsed?.origin == allowed)
}

@Test func theFirstOriginHeaderWins() {
    let parsed = LocalVersionRules.parseHead(request("GET", "/version", "Origin: http://localhost:5173\r\nOrigin: \(allowed)\r\n"))

    #expect(parsed?.origin == "http://localhost:5173")
}

@Test func theHeadMayEndWithTheEmptyLine() {
    #expect(LocalVersionRules.parseHead("GET /version HTTP/1.1\r\n\r\n")?.path == "/version")
}

// MARK: - Finding the end of the head

@Test func theEndOfTheHeadIsFound() {
    #expect(LocalVersionRules.headComplete(bytes("GET / HTTP/1.1\r\n\r\n")))
    #expect(!LocalVersionRules.headComplete(bytes("GET / HTTP/1.1\r\n")))
    #expect(!LocalVersionRules.headComplete(Data()))
}

@Test func theHeadTextEndsBeforeTheEmptyLine() {
    let data = bytes("GET /version HTTP/1.1\r\nHost: x\r\n\r\nbody")

    #expect(LocalVersionRules.headText(data) == "GET /version HTTP/1.1\r\nHost: x")
}

@Test func withoutTheEmptyLineThereIsNoHeadText() {
    #expect(LocalVersionRules.headText(bytes("GET /version HTTP/1.1\r\nHost: x\r\n")) == nil)
}

@Test func headBytesAreReadAsLatin1SoAnyByteIsAccepted() {
    var data = bytes("GET /version HTTP/1.1\r\nX: ")
    data.append(contentsOf: [0xE9, 0xFF, 0x80])
    data.append(bytes("\r\n\r\n"))

    let text = LocalVersionRules.headText(data)

    #expect(text != nil)
    #expect(LocalVersionRules.parseHead(text)?.path == "/version")
}

// MARK: - The version text

@Test func aBuildSuffixIsCutOffTheVersion() {
    #expect(LocalVersionRules.cleanVersion("1.2.3+abc123") == "1.2.3")
    #expect(LocalVersionRules.cleanVersion("1.2.3") == "1.2.3")
    #expect(LocalVersionRules.cleanVersion("  1.2.3  ") == "1.2.3")
}

@Test func theVersionIsWrittenAsJSONSoQuotesCannotBreakTheBody() {
    let text = LocalVersionRules.buildResponse(
        LocalVersionRules.parseHead(request("GET", "/version")), version: "1\"2\\3")

    #expect(text.hasSuffix("{\"version\":\"1\\\"2\\\\3\"}"))
}

@Test func theLengthIsTheNumberOfUTF8BytesOfTheBody() {
    let text = LocalVersionRules.buildResponse(
        LocalVersionRules.parseHead(request("GET", "/version")), version: "1.0-é")
    let body = text.components(separatedBy: "\r\n\r\n").last ?? ""

    #expect(text.contains("Content-Length: \(Data(body.utf8).count)\r\n"))
}
