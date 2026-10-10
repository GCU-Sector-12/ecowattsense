import Foundation

/// Reads the plist output of `powermetrics` on Apple Silicon.
/// With several samples the output is plist documents separated by a NUL byte.
/// Only the keys we need are decoded. Other keys are ignored on purpose.
public enum PowerMetricsParser {
    public static func parseStream(_ data: Data) throws -> [PowerSample] {
        let samples = try parseAvailable(data)
        guard !samples.isEmpty else { throw PowerMetricsError.noSamples }
        return samples
    }

    /// Like `parseStream`, but an input without samples gives an empty array.
    public static func parseAvailable(_ data: Data) throws -> [PowerSample] {
        let chunks = data.split(separator: 0).filter { !$0.allSatisfy(isSeparator) }
        return try chunks.enumerated().map { try parseChunk(Data($1), index: $0) }
    }

    /// Parses one plist document. Leading NUL and whitespace are skipped.
    public static func parseChunk(_ chunk: Data, index: Int = 0) throws -> PowerSample {
        let document = Data(chunk.drop(while: isSeparator))
        guard let raw = try? PropertyListDecoder().decode(RawSample.self, from: document) else {
            throw PowerMetricsError.invalidSample(index: index)
        }
        guard raw.elapsedNs > 0 else {
            throw PowerMetricsError.invalidElapsedTime(index: index)
        }
        // GPU energy comes from the "gpu" dictionary. The copy in "processor"
        // is sometimes 0, and "combined_power" does not always include the GPU.
        return PowerSample(
            elapsedSeconds: raw.elapsedNs / 1_000_000_000,
            cpuMillijoules: raw.processor.cpuEnergy,
            gpuMillijoules: raw.gpu?.gpuEnergy ?? 0,
            aneMillijoules: raw.processor.aneEnergy ?? 0
        )
    }

    private static func isSeparator(_ byte: UInt8) -> Bool {
        byte == 0x00 || byte == 0x0A || byte == 0x0D || byte == 0x20
    }
}

private struct RawSample: Decodable {
    let elapsedNs: Double
    let processor: RawProcessor
    let gpu: RawGPU?

    enum CodingKeys: String, CodingKey {
        case elapsedNs = "elapsed_ns"
        case processor
        case gpu
    }
}

private struct RawProcessor: Decodable {
    let cpuEnergy: Double
    let aneEnergy: Double?

    enum CodingKeys: String, CodingKey {
        case cpuEnergy = "cpu_energy"
        case aneEnergy = "ane_energy"
    }
}

private struct RawGPU: Decodable {
    let gpuEnergy: Double

    enum CodingKeys: String, CodingKey {
        case gpuEnergy = "gpu_energy"
    }
}
