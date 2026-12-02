// Sidebar.swift: the dark sidebar of the main window (the look of the Windows client): the name and subtitle on top,
// the two pages "This computer" and "Settings", and the slogan at the bottom. Width 210, margin 22 and 30.
// Used by ContentView, which keeps the selected page.
import SwiftUI

/// The pages of the main window.
enum WindowPage: String, CaseIterable, Identifiable {
    case computer
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .computer: "This computer"
        case .settings: "Settings"
        }
    }
}

struct SidebarView: View {
    static let width: CGFloat = 210

    @Binding var selection: WindowPage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            items.padding(.top, 36)
            Spacer(minLength: 16)
            footer
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 30)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sidebar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("EcoWattSense")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(Palette.sidebarText)
            Text("Computer Energy Monitor")
                .font(.system(size: 12))
                .foregroundStyle(Palette.sidebarSubtitle)
        }
    }

    private var items: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(WindowPage.allCases) { SidebarItem(page: $0, selection: $selection) }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Save Energy,")
                .fontWeight(.semibold)
                .foregroundStyle(Palette.sidebarText)
            Text("A Greener Tomorrow")
                .foregroundStyle(Palette.sidebarSubtitle)
        }
        .font(.system(size: 12))
    }
}

/// One item of the sidebar. The selected one has its own color.
private struct SidebarItem: View {
    let page: WindowPage
    @Binding var selection: WindowPage

    private var isSelected: Bool { selection == page }

    var body: some View {
        Button { selection = page } label: {
            Text(page.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.sidebarText)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isSelected ? Palette.sidebarSelected : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
