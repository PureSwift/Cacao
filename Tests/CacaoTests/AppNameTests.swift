import Foundation
import Testing
@testable import Cacao

struct AppNameTests {

    private func bundle(manifest: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppNameTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        return folder
    }

    @Test func infoPlistNameComesFirst() throws {
        let folder = try bundle(manifest: #"{"name": "Files", "executable": "files"}"#)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(AppName.resolve(infoName: "Finder", environment: ["BUNDLE_PATH": folder.path], processName: "files") == "Finder")
    }

    @Test func linuxBundleManifestNamesTheApp() throws {
        let folder = try bundle(manifest: #"{"name": "Files", "executable": "files"}"#)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(AppName.resolve(infoName: nil, environment: ["BUNDLE_PATH": folder.path], processName: "files") == "Files")
        #expect(AppName.resolve(infoName: "", environment: ["BUNDLE_PATH": folder.path], processName: "files") == "Files")
    }

    @Test func programNameWithoutABundle() throws {
        #expect(AppName.resolve(infoName: nil, environment: [:], processName: "files") == "files")
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("AppNameTests-missing-\(UUID().uuidString)")
        #expect(AppName.resolve(infoName: nil, environment: ["BUNDLE_PATH": missing.path], processName: "files") == "files")
        let blank = try bundle(manifest: #"{"name": "  "}"#)
        defer { try? FileManager.default.removeItem(at: blank) }
        #expect(AppName.resolve(infoName: nil, environment: ["BUNDLE_PATH": blank.path], processName: "files") == "files")
    }
}
