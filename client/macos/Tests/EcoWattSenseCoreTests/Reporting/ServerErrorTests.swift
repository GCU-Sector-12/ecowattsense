import Foundation
import Testing
@testable import EcoWattSenseCore

private let json = "application/json"
private let body = Data("{}".utf8)

private func check(_ status: Int, type: String? = json, retryAfter: String? = nil) throws -> Data {
    try ServerResponse.check(status: status, contentType: type, retryAfter: retryAfter, body: body)
}

private func error(_ status: Int, type: String? = json, retryAfter: String? = nil) -> ServerError? {
    do {
        _ = try check(status, type: type, retryAfter: retryAfter)
        return nil
    } catch {
        return error as? ServerError
    }
}

// MARK: - The table of answers (the same table as in the API example README)

@Test func aGoodAnswerIsJSON() throws {
    #expect(try check(200) == body)
    #expect(try check(201, type: "application/json; charset=utf-8") == body)
}

@Test func aWebPageWithStatus200IsNotOurServer() {
    // A login page of a public Wi-Fi looks like this. The reports must NOT be marked as sent.
    #expect(error(200, type: "text/html; charset=utf-8") == .notOurServer)
    #expect(error(200, type: nil) == .notOurServer)
}

@Test func status401MeansTheKeyIsWrong() {
    #expect(error(401) == .wrongKey)
}

@Test func status422MeansTheServerRefusedTheData() {
    #expect(error(422) == .rejected)
}

@Test func status429AndStatus503AskUsToWait() {
    #expect(error(429, retryAfter: "10") == .tooManyRequests(retryAfter: 10))
    #expect(error(503, type: nil, retryAfter: "30") == .maintenance(retryAfter: 30))
    #expect(error(503, retryAfter: nil) == .maintenance(retryAfter: nil))
}

@Test func aRetryAfterThatIsADateIsNotUsed() {
    #expect(error(503, retryAfter: "Wed, 21 Oct 2026 07:28:00 GMT") == .maintenance(retryAfter: nil))
}

@Test func theTunnelBeingDownIsAServerProblem() {
    // Cloudflare answers 530 when the tunnel is not running, 502 and 504 when the server behind it is gone.
    for status in [500, 502, 504, 530] {
        #expect(error(status, type: "text/html") == .serverError(status: status))
    }
}

@Test func aWrongAddressIsNotOurServer() {
    #expect(error(404) == .notOurServer)
    #expect(error(405) == .notOurServer)
    #expect(error(302, type: "text/html") == .notOurServer)
}

// MARK: - The network failing

@Test func noWiFiMeansNoNetwork() {
    for code in [URLError.Code.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff] {
        #expect(ServerResponse.error(for: URLError(code)) == .noNetwork)
    }
}

@Test func aNetworkThatDoesNotReachTheServerMeansUnreachable() {
    for code in [URLError.Code.cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .timedOut, .networkConnectionLost] {
        #expect(ServerResponse.error(for: URLError(code)) == .unreachable)
    }
}

@Test func aCertificateProblemIsNeverSkipped() {
    for code in [URLError.Code.serverCertificateUntrusted, .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot] {
        #expect(ServerResponse.error(for: URLError(code)) == .secureConnectionFailed)
    }
}

@Test func everyErrorHasWordsForTheUser() {
    let errors: [ServerError] = [
        .noNetwork, .unreachable, .secureConnectionFailed, .notOurServer, .maintenance(retryAfter: nil),
        .wrongKey, .rejected, .tooManyRequests(retryAfter: nil), .serverError(status: 500),
    ]
    #expect(Set(errors.map(\.title)).count == errors.count)
    #expect(errors.allSatisfy { !$0.message.isEmpty })
}

// MARK: - The address

@Test func aServerAddressNeedsHTTPSExceptOnThisMac() {
    #expect(ServerAddress.parse("https://ews.example.com")?.absoluteString == "https://ews.example.com")
    #expect(ServerAddress.parse("ews.example.com")?.absoluteString == "https://ews.example.com")
    #expect(ServerAddress.parse("http://127.0.0.1:8000")?.absoluteString == "http://127.0.0.1:8000")
    #expect(ServerAddress.parse("http://localhost:8000")?.absoluteString == "http://localhost:8000")
    #expect(ServerAddress.parse("http://lab-server.local")?.absoluteString == "http://lab-server.local")
}

@Test func theKeyIsNeverSentOverPlainHTTPToTheInternet() {
    #expect(ServerAddress.parse("http://ews.example.com") == nil)
    #expect(ServerAddress.parse("http://192.0.2.10") == nil)
}

@Test func nonsenseIsNotAnAddress() {
    #expect(ServerAddress.parse("") == nil)
    #expect(ServerAddress.parse("   ") == nil)
    #expect(ServerAddress.parse("ftp://ews.example.com") == nil)
    #expect(ServerAddress.parse("https://") == nil)
}

@Test func trailingSlashesQueriesAndSpacesAreRemoved() {
    #expect(ServerAddress.parse("  https://ews.example.com/  ")?.absoluteString == "https://ews.example.com")
    #expect(ServerAddress.parse("https://ews.example.com/base/?x=1#top")?.absoluteString == "https://ews.example.com/base")
}
