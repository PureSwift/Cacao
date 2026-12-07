import Foundation
import Testing
@testable import CacaoIconTheme

/// Icon themes written to a folder of the tests' own, which goes when the
/// test is done.
private final class Themes {

    let root: String

    init() throws {
        root = NSTemporaryDirectory() + "cacao-icon-theme-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(atPath: root)
    }

    /// The folders themes are looked for in: a user's, then the system's.
    var searchPaths: [String] { [root + "/home", root + "/system"] }

    func write(_ text: String, to path: String) throws {
        let file = root + "/" + path
        try FileManager.default.createDirectory(
            atPath: (file as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: URL(fileURLWithPath: file))
    }

    /// A file that stands for an icon.
    func icon(_ path: String) throws {
        try write("icon", to: path)
    }

    func path(_ path: String) -> String { root + "/" + path }
}

private let hicolor = """
[Icon Theme]
Name=Hicolor
Directories=16x16/apps,48x48/apps,48x48@2/apps,scalable/apps

[16x16/apps]
Size=16
Type=Fixed

[48x48/apps]
Size=48
Type=Threshold

[48x48@2/apps]
Size=48
Scale=2
Type=Threshold

[scalable/apps]
Size=64
MinSize=8
MaxSize=512
Type=Scalable
"""

private let ocean = """
# A theme of the tests' own.
[Icon Theme]
Name=Ocean
Name[de]=Ozean
Inherits=shore , missing
Directories=24/status,32/status

[24/status]
Size=24
Type=Fixed

[32/status]
Size=32
Type=Fixed
"""

private let shore = """
[Icon Theme]
Name=Shore
Inherits=ocean
Directories=22/status,../outside

[22/status]
Size=22
Type=Threshold
Threshold=4

[../outside]
Size=22
"""

@Suite struct IconThemeTests {

    @Test func indexFilesAreRead() {
        let groups = IconTheme.Theme.parse(ocean)
        #expect(groups["Icon Theme"]?["Name"] == "Ocean")
        #expect(groups["Icon Theme"]?["Name[de]"] == nil)
        #expect(groups["24/status"]?["Size"] == "24")
        #expect(IconTheme.Theme.list(groups["Icon Theme"]?["Inherits"]) == ["shore", "missing"])
        #expect(IconTheme.Theme.list(nil) == [])
    }

    @Test func foldersSayWhichSizesTheyAreFor() {
        let fixed = IconTheme.Directory(path: "16", keys: ["Size": "16", "Type": "Fixed"])
        #expect(fixed?.matches(size: 16, scale: 1) == true)
        #expect(fixed?.matches(size: 17, scale: 1) == false)
        #expect(fixed?.matches(size: 16, scale: 2) == false)
        #expect(fixed?.distance(from: 24, scale: 1) == 8)
        // Threshold is the type of a folder that names none, two points
        // either way.
        let threshold = IconTheme.Directory(path: "48", keys: ["Size": "48"])
        #expect(threshold?.matches(size: 46, scale: 1) == true)
        #expect(threshold?.matches(size: 51, scale: 1) == false)
        #expect(threshold?.distance(from: 47, scale: 1) == 0)
        let scalable = IconTheme.Directory(path: "s", keys: ["Size": "64", "MinSize": "8", "MaxSize": "512", "Type": "Scalable"])
        #expect(scalable?.matches(size: 200, scale: 1) == true)
        #expect(scalable?.distance(from: 600, scale: 1) == 88)
        // A folder with no size, or outside the theme, isn't one.
        #expect(IconTheme.Directory(path: "none", keys: [:]) == nil)
        #expect(IconTheme.Directory(path: "../outside", keys: ["Size": "22"]) == nil)
        #expect(IconTheme.Directory(path: "/etc", keys: ["Size": "22"]) == nil)
    }

    @Test func namesFallBackOnShorterOnes() {
        #expect(IconTheme.names(for: "network-wireless-signal-good") == [
            "network-wireless-signal-good", "network-wireless-signal", "network-wireless", "network"
        ])
        #expect(IconTheme.names(for: "audio-volume-high-symbolic") == [
            "audio-volume-high-symbolic", "audio-volume-symbolic", "audio-symbolic"
        ])
        #expect(IconTheme.names(for: "firefox") == ["firefox"])
    }

    @Test func searchPathsComeFromTheEnvironment() {
        #expect(IconTheme.searchPaths(environment: ["HOME": "/home/me"]) == [
            "/home/me/.icons", "/home/me/.local/share/icons", "/usr/local/share/icons", "/usr/share/icons", "/usr/share/pixmaps"
        ])
        #expect(IconTheme.searchPaths(environment: [
            "HOME": "/home/me", "XDG_DATA_HOME": "/data", "XDG_DATA_DIRS": "/opt/share/:/usr/share"
        ]) == ["/home/me/.icons", "/data/icons", "/opt/share/icons", "/usr/share/icons", "/usr/share/pixmaps"])
        #expect(IconTheme.searchPaths(environment: [:]) == ["/usr/local/share/icons", "/usr/share/icons", "/usr/share/pixmaps"])
    }

    @Test func iconsAreFoundBySize() throws {
        let themes = try Themes()
        try themes.write(hicolor, to: "system/hicolor/index.theme")
        try themes.icon("system/hicolor/16x16/apps/editor.png")
        try themes.icon("system/hicolor/48x48/apps/editor.png")
        try themes.icon("system/hicolor/48x48@2/apps/editor.png")
        try themes.icon("system/hicolor/scalable/apps/editor.svg")
        let theme = IconTheme(name: "hicolor", searchPaths: themes.searchPaths)
        // The folder made for the size.
        let small = theme.icon(named: "editor", size: 16)
        #expect(small?.path == themes.path("system/hicolor/16x16/apps/editor.png"))
        #expect(small?.size == 16)
        #expect(small?.scale == 1)
        #expect(small?.isScalable == false)
        #expect(theme.icon(named: "editor", size: 48, scale: 2)?.path == themes.path("system/hicolor/48x48@2/apps/editor.png"))
        // Or else the closest: 22 points is nearer 16 than 48.
        #expect(theme.icon(named: "editor", size: 22)?.path == themes.path("system/hicolor/16x16/apps/editor.png"))
        #expect(theme.icon(named: "editor", size: 40)?.path == themes.path("system/hicolor/48x48/apps/editor.png"))
        // A drawing that scales is found by one who can draw it.
        #expect(theme.icon(named: "editor", size: 128) != nil)
        let drawing = theme.icon(named: "editor", size: 128, formats: [.svg, .png])
        #expect(drawing?.path == themes.path("system/hicolor/scalable/apps/editor.svg"))
        #expect(drawing?.isScalable == true)
        #expect(theme.icon(named: "nothing", size: 16) == nil)
        #expect(theme.icon(named: "", size: 16) == nil)
        #expect(theme.icon(named: "editor", size: 16, formats: []) == nil)
    }

    @Test func themesFallBackOnThoseTheyInherit() throws {
        let themes = try Themes()
        try themes.write(hicolor, to: "system/hicolor/index.theme")
        try themes.write(ocean, to: "system/ocean/index.theme")
        try themes.write(shore, to: "system/shore/index.theme")
        try themes.icon("system/ocean/24/status/battery.png")
        try themes.icon("system/shore/22/status/battery.png")
        try themes.icon("system/shore/22/status/network-wireless.png")
        try themes.icon("system/hicolor/48x48/apps/editor.png")
        try themes.icon("system/outside/secret.png")
        let theme = IconTheme(name: "ocean", searchPaths: themes.searchPaths)
        // Each theme once, though they inherit from each other, with one
        // that isn't installed left out and hicolor last.
        #expect(theme.themes.map(\.name) == ["ocean", "shore", "hicolor"])
        // The theme's own icon, though a parent has one made for the size.
        #expect(theme.icon(named: "battery", size: 22)?.path == themes.path("system/ocean/24/status/battery.png"))
        // A parent's, with a less specific name.
        #expect(theme.icon(named: "network-wireless-signal-good", size: 22)?.path
            == themes.path("system/shore/22/status/network-wireless.png"))
        #expect(theme.icon(named: "network-wireless-signal-good", size: 22, fallbacks: false) == nil)
        #expect(theme.icon(named: "editor", size: 48)?.path == themes.path("system/hicolor/48x48/apps/editor.png"))
        // Nothing is found outside the themes.
        #expect(theme.icon(named: "secret", size: 22) == nil)
        #expect(theme.icon(named: "../outside/secret", size: 22) == nil)
        // A theme that isn't installed still has hicolor's icons.
        let missing = IconTheme(name: "missing", searchPaths: themes.searchPaths)
        #expect(missing.themes.map(\.name) == ["hicolor"])
        #expect(missing.icon(named: "editor", size: 48) != nil)
    }

    @Test func aUsersIconsComeFirst() throws {
        let themes = try Themes()
        try themes.write(hicolor, to: "system/hicolor/index.theme")
        try themes.icon("system/hicolor/48x48/apps/editor.png")
        // The user's folder has icons for the theme, and no index.
        try themes.icon("home/hicolor/48x48/apps/editor.png")
        try themes.icon("home/hicolor/48x48/apps/notes.png")
        let theme = IconTheme(name: "hicolor", searchPaths: themes.searchPaths)
        #expect(theme.icon(named: "editor", size: 48)?.path == themes.path("home/hicolor/48x48/apps/editor.png"))
        #expect(theme.icon(named: "notes", size: 48)?.path == themes.path("home/hicolor/48x48/apps/notes.png"))
    }

    @Test func iconsOfNoThemeAndPaths() throws {
        let themes = try Themes()
        try themes.icon("system/legacy.png")
        try themes.icon("system/legacy.xpm")
        try themes.icon("elsewhere/app.png")
        // With no theme installed at all.
        let theme = IconTheme(name: "hicolor", searchPaths: themes.searchPaths)
        #expect(theme.themes.isEmpty)
        let legacy = theme.icon(named: "legacy", size: 32)
        #expect(legacy?.path == themes.path("system/legacy.png"))
        #expect(legacy?.size == nil)
        #expect(theme.icon(named: "legacy", size: 32, formats: [.xpm])?.format == .xpm)
        // A path is found where it is, in a format asked for.
        #expect(theme.icon(named: themes.path("elsewhere/app.png"), size: 32)?.path == themes.path("elsewhere/app.png"))
        #expect(theme.icon(named: themes.path("elsewhere/app.png"), size: 32, formats: [.svg]) == nil)
        #expect(theme.icon(named: themes.path("elsewhere/gone.png"), size: 32) == nil)
    }
}
