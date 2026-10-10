import Testing
@testable import EcoWattSenseApp

@Test func theSidebarStartsWithGeneralAndEndsWithAbout() {
    #expect(SettingsPage.allCases.first == .general)
    #expect(SettingsPage.allCases.last == .about)
}

@Test func everyPageHasItsOwnTitleAndSymbol() {
    let titles = SettingsPage.allCases.map(\.title)
    let symbols = SettingsPage.allCases.map(\.symbol)
    #expect(Set(titles).count == titles.count)
    #expect(Set(symbols).count == symbols.count)
}

@Test func aSavedPageIsRestoredByItsName() {
    for page in SettingsPage.allCases {
        #expect(SettingsPage(stored: page.rawValue) == page)
    }
}

@Test func anUnknownSavedPageMeansGeneral() {
    #expect(SettingsPage(stored: "") == .general)
    #expect(SettingsPage(stored: "removed-page") == .general)
}
