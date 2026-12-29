import Testing

@testable import SkarvCore

struct FloatingAppsTests {
    @Test func anAppIsFoundByNameOrBundleIdentifier() {
        let floating = FloatingApps(["Calculator", "com.example.player"])
        #expect(floating.contains(name: "Calculator", bundle: "com.apple.calculator"))
        #expect(floating.contains(name: "Player", bundle: "com.example.player"))
        #expect(!floating.contains(name: "Terminal", bundle: ""))
    }

    @Test func systemSettingsFloatsInEveryLanguage() {
        #expect(FloatingApps().contains(name: "Systeminställningar", bundle: "com.apple.systempreferences"))
    }

    @Test func dialogsAndFixedSizesAreNotTiled() {
        #expect(WindowTraits(isStandard: true, isResizable: true).canBeTiled)
        #expect(!WindowTraits(isStandard: false, isResizable: true).canBeTiled)
        #expect(!WindowTraits(isStandard: true, isResizable: false).canBeTiled)
    }
}
