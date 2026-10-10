import Foundation

/// Turns the live byte stream of `powermetrics` into samples.
/// Bytes arrive in arbitrary pieces. A sample is complete at its closing
/// `</plist>` tag, so we do not wait for the NUL separator that comes later.
public struct PowerStreamDecoder {
    private static let endTag = Data("</plist>".utf8)
    private var buffer = Data()

    public init() {}

    public mutating func feed(_ data: Data) throws -> [PowerSample] {
        buffer.append(data)
        var samples: [PowerSample] = []
        while let end = buffer.range(of: Self.endTag) {
            let chunk = Data(buffer[buffer.startIndex..<end.upperBound])
            buffer = Data(buffer[end.upperBound...])
            samples.append(try PowerMetricsParser.parseChunk(chunk))
        }
        return samples
    }
}
