import Foundation
import Testing
@testable import EcoWattSenseCore

private func fixture() throws -> Data {
    let url = try #require(
        Bundle.module.url(
            forResource: "powermetrics-mac16-8", withExtension: "plist", subdirectory: "Fixtures"
        )
    )
    return try Data(contentsOf: url)
}

/// Feeds the data in small pieces, the way a pipe delivers it.
private func decode(_ data: Data, pieceSize: Int) throws -> [PowerSample] {
    var decoder = PowerStreamDecoder()
    var samples: [PowerSample] = []
    var start = data.startIndex
    while start < data.endIndex {
        let end = min(start + pieceSize, data.endIndex)
        samples += try decoder.feed(data[start..<end])
        start = end
    }
    return samples
}

@Test func decoderGivesSameSamplesAsParserForSmallPieces() throws {
    let data = try fixture()
    let expected = try PowerMetricsParser.parseStream(data)
    #expect(try decode(data, pieceSize: 997) == expected)
}

@Test func decoderWorksWithOneByteAtATime() throws {
    let data = try fixture()
    let expected = try PowerMetricsParser.parseStream(data)
    #expect(try decode(data, pieceSize: 1) == expected)
}

@Test func decoderWaitsForTheEndOfASample() throws {
    let data = try fixture()
    var decoder = PowerStreamDecoder()
    let half = data.prefix(data.count / 10)
    #expect(try decoder.feed(half).isEmpty)
}

@Test func decoderRejectsGarbageInsideAPlist() {
    var decoder = PowerStreamDecoder()
    #expect(throws: PowerMetricsError.invalidSample(index: 0)) {
        try decoder.feed(Data("<plist>nonsense</plist>".utf8))
    }
}

@Test func continuousArgumentsHaveNoSampleCount() {
    let args = PowerMetricsRunner.arguments(sampleCount: nil, intervalMilliseconds: 1000)
    #expect(!args.contains("-n"))
}
