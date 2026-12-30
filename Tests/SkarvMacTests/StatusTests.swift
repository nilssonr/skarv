import SkarvCore
import Testing

@testable import SkarvMac

struct StatusTests {
    @Test func namesWindowsThatAreNotUnderControl() {
        var windows = WindowTable()
        let frame = Rect(x: 0, y: 0, width: 1800, height: 88)
        windows.update([
            ListedWindow(id: 7, app: 1, appName: "Mail", frame: frame, isOnScreen: true),
            ListedWindow(id: 8, app: 1, appName: "Mail", frame: frame, isOnScreen: true),
        ])
        windows.gainedControl(of: [8: WindowTraits(isStandard: true, isResizable: true)])
        windows.failed([7], .timedOut)
        var config = LoadedConfig()
        config.take(.success(Config()))
        #expect(
            Status(permission: .full, config: config, problems: ["A shortcut"], windows: windows, macOS: "27.3").text == """
                skarv \(skarvVersion) is running
                macOS: 27.3
                Permission: full access
                Config: in use, with 0 shortcuts
                Problem: A shortcut
                Arranging windows: yes
                Windows on screen: 2
                Not under control: 1
                  Mail, window 7, 1800x88: the app doesn't answer
                """)
    }

    @Test func saysWhichSettingsAreUsedAfterAMistake() {
        var config = LoadedConfig()
        config.take(.failure(.unreadable(path: "skarv.toml", reason: "no")))
        #expect(Status(permission: .none, config: config).text.contains("Config: using the default settings, because the file has a problem"))
        #expect(config.problem == "skarv.toml can't be read: no. Correct it and save the file. Until then skarv uses the default settings.")
        config.take(.success(Config()))
        config.take(.failure(.unreadable(path: "skarv.toml", reason: "no")))
        let text = Status(permission: .none, config: config).text
        #expect(text.contains("Config: using the settings from before, because the file has a problem"))
    }
}
