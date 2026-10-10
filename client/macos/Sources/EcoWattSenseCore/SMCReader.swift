import Foundation
import IOKit

/// Reads keys of the System Management Controller (SMC). No root needed.
///
/// The SMC is the chip that measures power on a Mac. Apple does not document
/// the way to talk to it, but every Mac monitor uses it and it has been stable
/// for many years. Each call sends an 80 byte structure to the `AppleSMC`
/// driver. The structure is built by hand here, so the offsets matter:
///
///     offset  0  key (4 bytes, the four letters as a number)
///     offset 28  data size (4 bytes)
///     offset 32  data type (4 bytes, for example "flt ")
///     offset 40  result (0 means OK)
///     offset 42  command (9 = describe the key, 5 = read the key)
///     offset 48  value (up to 32 bytes)
public final class SMCReader: @unchecked Sendable {
    private enum Layout {
        static let size = 80
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let value = 48
        static let describeKey: UInt8 = 9
        static let readKey: UInt8 = 5
        static let driverSelector: UInt32 = 2
    }

    public struct Value: Equatable, Sendable {
        public let type: String
        public let bytes: [UInt8]
    }

    private var connection: io_connect_t = 0
    private let lock = NSLock()
    /// Size and type of the keys we already asked about. They never change, so a key is
    /// described once and then read with one call instead of two.
    private var described: [String: (size: Int, type: String)] = [:]

    public init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SystemPowerError.unreadable }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else {
            throw SystemPowerError.unreadable
        }
    }

    deinit {
        IOServiceClose(connection)
    }

    // MARK: - Typed reads

    /// A number of type "flt " (32 bit float), for example power in watts.
    public func float(_ key: String) -> Double? {
        guard let value = read(key), value.type == "flt ", value.bytes.count == 4 else { return nil }
        let number = value.bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
        return number.isFinite ? Double(number) : nil
    }

    /// A signed 16 bit number, for example battery current in mA.
    public func signed16(_ key: String) -> Double? {
        guard let value = read(key), value.type == "si16", value.bytes.count == 2 else { return nil }
        return Double(value.bytes.withUnsafeBytes { $0.loadUnaligned(as: Int16.self) })
    }

    /// An unsigned 16 bit number, for example battery voltage in mV.
    public func unsigned16(_ key: String) -> Double? {
        guard let value = read(key), value.type == "ui16", value.bytes.count == 2 else { return nil }
        return Double(value.bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) })
    }

    // MARK: - Raw read

    public func read(_ key: String) -> Value? {
        lock.lock()
        defer { lock.unlock() }

        guard let info = info(of: key) else { return nil }
        guard let output = call(key: key, command: Layout.readKey, dataSize: UInt32(info.size)) else { return nil }
        return Value(type: info.type, bytes: Array(output[Layout.value..<(Layout.value + info.size)]))
    }

    /// The size and type of a key. Asks the SMC the first time only.
    private func info(of key: String) -> (size: Int, type: String)? {
        if let known = described[key] { return known }
        guard let description = call(key: key, command: Layout.describeKey, dataSize: 0) else { return nil }
        let size = Int(load32(description, at: Layout.dataSize))
        guard size > 0, size <= 32 else { return nil }
        let found = (size: size, type: text(load32(description, at: Layout.dataType)))
        described[key] = found
        return found
    }

    private func call(key: String, command: UInt8, dataSize: UInt32) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: Layout.size)
        store32(&input, at: 0, number(of: key))
        store32(&input, at: Layout.dataSize, dataSize)
        input[Layout.command] = command

        var output = [UInt8](repeating: 0, count: Layout.size)
        var outputSize = Layout.size
        let status = input.withUnsafeBytes { inputBytes in
            output.withUnsafeMutableBytes { outputBytes in
                IOConnectCallStructMethod(
                    connection, Layout.driverSelector,
                    inputBytes.baseAddress, Layout.size,
                    outputBytes.baseAddress, &outputSize
                )
            }
        }
        guard status == KERN_SUCCESS, output[Layout.result] == 0 else { return nil }
        return output
    }

    // MARK: - Four letter codes and bytes

    /// "PSTR" -> 0x50535452
    private func number(of code: String) -> UInt32 {
        code.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    /// 0x666c7420 -> "flt "
    private func text(_ number: UInt32) -> String {
        let letters = [24, 16, 8, 0].map { UInt8((number >> UInt32($0)) & 0xFF) }
        return String(decoding: letters, as: UTF8.self)
    }

    private func store32(_ buffer: inout [UInt8], at offset: Int, _ value: UInt32) {
        withUnsafeBytes(of: value) { buffer.replaceSubrange(offset..<(offset + 4), with: $0) }
    }

    private func load32(_ buffer: [UInt8], at offset: Int) -> UInt32 {
        buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}
