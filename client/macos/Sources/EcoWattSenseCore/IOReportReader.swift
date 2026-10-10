import Foundation

public enum IOReportError: Error, Equatable, LocalizedError {
    case libraryMissing
    case functionMissing(String)
    case noEnergyChannels
    case notAnAppleSiliconMac
    case countersNotUpdating

    public var errorDescription: String? {
        switch self {
        case .libraryMissing:
            return "IOReport is not available on this Mac."
        case .functionMissing(let name):
            return "IOReport has no function \(name) on this Mac."
        case .noEnergyChannels:
            return "IOReport gives no energy channels on this Mac."
        case .notAnAppleSiliconMac:
            return "IOReport has no CPU energy channel. This is not an Apple Silicon Mac we know."
        case .countersNotUpdating:
            return "IOReport energy counters do not change on this Mac."
        }
    }
}

/// Energy since boot, in millijoules, of the parts of the chip.
public struct EnergyCounters: Equatable, Sendable {
    public var cpu = 0.0
    public var gpu = 0.0
    public var ane = 0.0
    /// DRAM, DCS and AMCC: the memory chips and their controllers.
    public var memory = 0.0
    /// DISP and DISPEXT: the display engine of the chip. Not the panel and its backlight.
    public var display = 0.0

    public init() {}
}

/// One channel of IOReport's "Energy Model" group.
public struct EnergyChannel: Equatable, Sendable {
    public let name: String
    /// "mJ", "uJ" or "nJ"
    public let unit: String
    public let value: Int64

    public init(name: String, unit: String, value: Int64) {
        self.name = name
        self.unit = unit
        self.value = value
    }
}

extension EnergyCounters {
    /// Adds up the channels we use. nil when there is no "CPU Energy" channel.
    /// Channel names were read on a MacBook Pro M4 Pro. A channel that is missing
    /// on another Mac simply counts as 0.
    public init?(channels: [EnergyChannel]) {
        self.init()
        var hasCPU = false
        for channel in channels {
            guard let part = Self.part(of: channel.name) else { continue }
            guard let millijoules = Self.millijoules(channel) else { continue }
            self[keyPath: part] += millijoules
            hasCPU = hasCPU || channel.name == "CPU Energy"
        }
        guard hasCPU else { return nil }
    }

    /// Does `EnergyCounters` use a channel of this name?
    static func isWanted(_ name: String) -> Bool {
        part(of: name) != nil
    }

    private static func part(of name: String) -> WritableKeyPath<EnergyCounters, Double>? {
        switch name {
        case "CPU Energy": return \.cpu
        case "GPU Energy": return \.gpu
        case "ANE": return \.ane
        case "DRAM", "DCS", "AMCC": return \.memory
        case "DISP", "DISPEXT": return \.display
        default: return nil
        }
    }

    private static func millijoules(_ channel: EnergyChannel) -> Double? {
        switch channel.unit {
        case "mJ": return Double(channel.value)
        case "uJ": return Double(channel.value) / 1_000
        case "nJ": return Double(channel.value) / 1_000_000
        default: return nil
        }
    }
}

/// Reads the Energy Model of IOReport. Needs no root and no password.
///
/// IOReport is a private Apple library. Its functions are looked up by name
/// when the app runs. On a MacBook Pro M4 Pro (macOS 27.2) the counters match
/// powermetrics: the same energy within 1.5% over a minute with a jumping load.
/// They are published late (about 0.15 s) and renewed every 0.4 s, which
/// `EnergySampler` copes with by using long enough windows.
public final class IOReportReader: @unchecked Sendable {
    private typealias CopyChannels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias CreateSubscription = @convention(c) (UnsafeRawPointer?, CFMutableDictionary?, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> UnsafeRawPointer?
    private typealias CreateSamples = @convention(c) (UnsafeRawPointer?, CFMutableDictionary?, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias ChannelText = @convention(c) (CFDictionary?) -> Unmanaged<CFString>?
    private typealias ChannelValue = @convention(c) (CFDictionary?, Int32) -> Int64

    private let createSamples: CreateSamples
    private let channelName: ChannelText
    private let channelUnit: ChannelText
    private let channelValue: ChannelValue
    private let subscription: UnsafeRawPointer
    private let subscribed: CFMutableDictionary
    private let lock = NSLock()

    public init() throws {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else {
            throw IOReportError.libraryMissing
        }
        let copyChannels: CopyChannels = try Self.load(library, "IOReportCopyChannelsInGroup")
        let createSubscription: CreateSubscription = try Self.load(library, "IOReportCreateSubscription")
        createSamples = try Self.load(library, "IOReportCreateSamples")
        channelName = try Self.load(library, "IOReportChannelGetChannelName")
        channelUnit = try Self.load(library, "IOReportChannelGetUnitLabel")
        channelValue = try Self.load(library, "IOReportSimpleGetIntegerValue")

        guard let allChannels = copyChannels("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else {
            throw IOReportError.noEnergyChannels
        }
        // Only the channels we add up. Measured: this alone saves about a fifth of the cost of
        // a reading. The rest is a fixed cost per call (about 5 ms), so readings are also rare.
        let channels = Self.onlyWantedChannels(in: allChannels, name: channelName)
        var subscribedChannels: Unmanaged<CFMutableDictionary>?
        guard let subscription = createSubscription(nil, channels, &subscribedChannels, 0, nil) else {
            throw IOReportError.noEnergyChannels
        }
        self.subscription = subscription
        self.subscribed = subscribedChannels?.takeRetainedValue() ?? channels

        // A Mac we do not understand is found now, not on the first reading.
        guard read() != nil else { throw IOReportError.notAnAppleSiliconMac }
    }

    /// The energy counters now. nil when IOReport gave no sample or no CPU channel.
    public func read() -> EnergyCounters? {
        lock.lock()
        defer { lock.unlock() }
        guard let sample = createSamples(subscription, subscribed, nil)?.takeRetainedValue() else { return nil }
        let items = (sample as NSDictionary)["IOReportChannels"] as? [NSDictionary] ?? []
        return EnergyCounters(channels: items.compactMap(channel))
    }

    /// A copy of the channel list with just the channels that `EnergyCounters` uses.
    private static func onlyWantedChannels(in all: CFMutableDictionary, name: ChannelText) -> CFMutableDictionary {
        let copy = NSMutableDictionary(dictionary: all as NSDictionary)
        let items = copy["IOReportChannels"] as? [NSDictionary] ?? []
        let wanted = items.filter { item in
            let channelName = name(item as CFDictionary)?.takeUnretainedValue() as String? ?? ""
            return EnergyCounters.isWanted(channelName)
        }
        // Nothing found: keep them all, so a Mac with other names still works.
        guard !wanted.isEmpty else { return all }
        copy["IOReportChannels"] = wanted
        return copy as CFMutableDictionary
    }

    private func channel(_ item: NSDictionary) -> EnergyChannel? {
        let dictionary = item as CFDictionary
        guard let name = channelName(dictionary)?.takeUnretainedValue() as String? else { return nil }
        guard let unit = channelUnit(dictionary)?.takeUnretainedValue() as String? else { return nil }
        return EnergyChannel(name: name, unit: unit, value: channelValue(dictionary, 0))
    }

    private static func load<T>(_ library: UnsafeMutableRawPointer, _ name: String) throws -> T {
        guard let pointer = dlsym(library, name) else { throw IOReportError.functionMissing(name) }
        return unsafeBitCast(pointer, to: T.self)
    }
}
