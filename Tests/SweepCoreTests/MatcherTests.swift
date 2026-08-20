import Testing
@testable import SweepCore

@Suite("LeftoverMatcher")
struct MatcherTests {

    let target = MatchTarget(
        bundleID: "com.example.Widget",
        names: ["Widget Pro"],
        teamID: "AB12CD34EF",
        helperLabels: ["com.example.Widget.Helper"]
    )

    @Test("exact identifier matches")
    func exactIdentifiers() {
        #expect(LeftoverMatcher.match(entryName: "com.example.Widget",
                                      scheme: .bundleID, target: target)?.confidence == .exact)
        #expect(LeftoverMatcher.match(entryName: "com.example.Widget.XPC",
                                      scheme: .bundleID, target: target)?.confidence == .exact)
        #expect(LeftoverMatcher.match(entryName: "com.example.Widget.plist",
                                      scheme: .bundleIDWithSuffix(".plist"), target: target)?.confidence == .exact)
    }

    @Test("a different app with a shared prefix does not match")
    func siblingIdentifiers() {
        // "com.example.WidgetOther" shares a prefix but is a different app.
        #expect(LeftoverMatcher.match(entryName: "com.example.WidgetOther",
                                      scheme: .bundleID, target: target) == nil)
    }

    @Test("group containers grade by evidence")
    func groupContainers() {
        #expect(LeftoverMatcher.match(entryName: "AB12CD34EF.com.example.Widget",
                                      scheme: .teamPrefixed, target: target)?.confidence == .exact)
        // Same team, unknown group — could belong to the vendor's other apps.
        #expect(LeftoverMatcher.match(entryName: "AB12CD34EF.shared",
                                      scheme: .teamPrefixed, target: target)?.confidence == .likely)
        #expect(LeftoverMatcher.match(entryName: "ZZ99ZZ99ZZ.other",
                                      scheme: .teamPrefixed, target: target) == nil)
    }

    @Test("name matching never reaches exact and skips vendor folders")
    func freeformMatching() {
        #expect(LeftoverMatcher.match(entryName: "Widget Pro",
                                      scheme: .freeform, target: target)?.confidence == .likely)
        #expect(LeftoverMatcher.match(entryName: "WidgetPro",
                                      scheme: .freeform, target: target)?.confidence == .likely)
        // Vendor-wide folders belong to more than the app being removed.
        let adobe = MatchTarget(bundleID: "com.adobe.Photoshop", names: ["Adobe"])
        #expect(LeftoverMatcher.match(entryName: "Adobe", scheme: .freeform, target: adobe) == nil)
    }

    @Test("declared privileged helpers are matched exactly")
    func helperLabels() {
        #expect(LeftoverMatcher.match(entryName: "com.example.Widget.Helper.plist",
                                      scheme: .launchdPlist, target: target)?.confidence == .exact)
    }
}
