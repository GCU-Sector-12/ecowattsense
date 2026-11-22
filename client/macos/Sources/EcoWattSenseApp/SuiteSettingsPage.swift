// SuiteSettingsPage.swift: the page the sidebar item "Settings" shows. A small placeholder: another piece
// writes the real page (read-only card style) and this file is replaced at the merge.
import SwiftUI

struct SuiteSettingsPage: View {
    init() {}

    var body: some View {
        Text("Settings")
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(Palette.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(EdgeInsets(top: 28, leading: 30, bottom: 24, trailing: 16))
    }
}
