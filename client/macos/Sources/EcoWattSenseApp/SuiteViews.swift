// Small views of the Settings page of the main window (SuiteSettingsPage): the card, a labelled
// value and a note. The look is part A of the macOS window spec: card radius 16, padding 22,
// section title 19 semibold, label 14, note 12, no border in light mode. Colours come from Palette.
import SwiftUI

/// A white card with a title and its content. The gap to the next card is made by the page.
struct SuiteCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Palette.suiteText)
            content
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(border, lineWidth: 1))
    }

    /// Dark mode keeps the thin border of today's cards; light mode has none.
    private var border: Color {
        scheme == .dark ? Palette.border : .clear
    }
}

/// A muted label (14) with its value under it, both left-aligned.
struct SuiteField: View {
    let label: String
    let value: String
    /// True: the value row fills the card. False: only as wide as its text, so a button can sit next to it.
    var expands = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Palette.suiteMuted)
            Text(value)
                .font(.system(size: 14))
                .foregroundStyle(Palette.suiteText)
                .textSelection(.enabled)
                .frame(maxWidth: expands ? .infinity : nil, alignment: .leading)
        }
    }
}

/// A small note (12) under a value or a box.
struct SuiteNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Palette.suiteNote)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A field with a button next to its value ("Rename...").
struct SuiteFieldWithButton: View {
    let label: String
    let value: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            SuiteField(label: label, value: value, expands: false)
            Button(buttonTitle, action: action)
            Spacer(minLength: 0)
        }
    }
}
