//
//  AppName.swift
//  Cacao
//
//  Created by Alsey Coleman Miller on 12/13/26.
//

import Foundation

/// The app's name as people see it, in its menu and its windows' titles.
///
/// Asked in order:
/// 1. The main bundle's `CFBundleName`, as an app on Apple platforms has.
/// 2. The `name` in the manifest of the Linux app bundle it runs from, in
///    the folder its `run.sh` exports as `BUNDLE_PATH`.
/// 3. The program's name.
public enum AppName {

    /// The running app's name.
    public static let current: String = resolve(
        infoName: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
        environment: ProcessInfo.processInfo.environment,
        processName: ProcessInfo.processInfo.processName
    )

    static func resolve(infoName: String?, environment: [String: String], processName: String) -> String {
        if let infoName, !infoName.isEmpty {
            return infoName
        }
        if let bundle = environment["BUNDLE_PATH"], !bundle.isEmpty,
           let name = manifestName(at: URL(fileURLWithPath: bundle).appendingPathComponent("manifest.json")) {
            return name
        }
        return processName
    }

    /// The `name` of a bundle's `manifest.json`.
    static func manifestName(at file: URL) -> String? {
        guard let data = try? Data(contentsOf: file),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = manifest["name"] as? String
        else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
