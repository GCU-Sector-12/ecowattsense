import Foundation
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

@Test func theServerPageComesBeforeAbout() {
    let pages = SettingsPage.allCases
    #expect(pages.firstIndex(of: .server) == pages.firstIndex(of: .about)! - 1)
    #expect(SettingsPage.server.title == "Server")
}

@Test func theWindowOpensOnTheSavedPage() {
    let defaults = UserDefaults.standard
    defaults.set(SettingsPage.chart.rawValue, forKey: SettingsPage.defaultsKey)
    defer { defaults.removeObject(forKey: SettingsPage.defaultsKey) }
    #expect(SettingsPage.atLaunch == .chart)
}
