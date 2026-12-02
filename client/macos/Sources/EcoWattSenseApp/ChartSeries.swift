import SwiftUI

/// A line that can be shown on the chart. The user picks them in Settings.
enum ChartSeries: String, CaseIterable, Identifiable {
    case wholeMac
    case wall
    case battery
    case cpu
    case gpu
    case ane
    case memory
    case display
    case rest

    var id: String { rawValue }

    /// Also the name in the chart legend.
    var title: String {
        switch self {
        case .wholeMac: "Whole Mac"
        case .wall: "From the wall"
        case .battery: "Battery"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .ane: "Neural Engine"
        case .memory: "Memory"
        case .display: "Display engine"
        case .rest: "Rest of the Mac"
        }
    }

    /// A short note for Settings.
    var hint: String? {
        switch self {
        case .wall: "Estimate, drawn dashed. 0 W on battery."
        case .battery: "Above 0 the battery charges, below 0 it gives power."
        case .rest: "Whole Mac minus the chip parts above, drawn dashed."
        case .memory: "Memory chips and their controllers (IOReport DRAM, DCS, AMCC)."
        case .display: "The display engine of the chip, not the panel and its backlight."
        case .cpu, .gpu, .ane: nil
        case .wholeMac: nil
        }
    }

    /// Lines that are an estimate or a difference, not a direct reading, are dashed.
    var isDerived: Bool {
        self == .wall || self == .rest
    }

    /// The green, amber and red of the status colors are not used here.
    var color: Color {
        switch self {
        case .wholeMac: Palette.chartLine
        case .wall: Color(light: 0x2F6FDE, dark: 0x6FA0FF)
        case .battery: Color(light: 0x8B5CF6, dark: 0xA78BFA)
        case .cpu: Color(light: 0x0E7C86, dark: 0x3CC4CF)
        case .gpu: Color(light: 0xC2418F, dark: 0xE879B9)
        case .ane: Color(light: 0x64748B, dark: 0x94A3B8)
        case .memory: Color(light: 0x4F46E5, dark: 0x818CF8)
        case .display: Color(light: 0xA21CAF, dark: 0xE879F9)
        case .rest: Color(light: 0x8B5E34, dark: 0xD4A373)
        }
    }
}
