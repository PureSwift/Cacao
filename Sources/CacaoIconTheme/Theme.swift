//
//  Theme.swift
//  CacaoIconTheme
//
//  One icon theme: its index.theme, and the folders it has in each of the
//  places themes are installed.
//

import Foundation

extension IconTheme {

    /// One theme, as its `index.theme` describes it.
    struct Theme: Sendable {

        let name: String

        /// The theme's folders, one in each place it's installed, in the
        /// order the places are asked.
        let roots: [String]

        /// The themes this one falls back on.
        let inherits: [String]

        /// The folders of icons in the theme, in the index's order.
        let directories: [Directory]

        /// Reads the theme from the first of its folders with an index, or
        /// gives nil for a theme that isn't installed.
        init?(name: String, searchPaths: [String]) {
            guard !name.isEmpty, !name.contains("/") else { return nil }
            let roots = searchPaths.map { $0 + "/" + name }.filter { path in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            }
            guard !roots.isEmpty else { return nil }
            var index: [String: [String: String]]?
            for root in roots {
                if let data = FileManager.default.contents(atPath: root + "/index.theme") {
                    index = Self.parse(String(decoding: data, as: UTF8.self))
                    break
                }
            }
            guard let index, let header = index["Icon Theme"] else { return nil }
            self.name = name
            self.roots = roots
            self.inherits = Self.list(header["Inherits"])
            let names = Self.list(header["Directories"]) + Self.list(header["ScaledDirectories"])
            self.directories = names.compactMap { path in
                index[path].flatMap { Directory(path: path, keys: $0) }
            }
        }

        /// The best file for a name at a size: one from a folder made for
        /// that size, or else from the folder whose size is closest.
        func icon(named name: String, size: Int, scale: Int, formats: [Format]) -> Icon? {
            var closest: (icon: Icon, distance: Int)?
            for directory in directories {
                let matches = directory.matches(size: size, scale: scale)
                let distance = matches ? 0 : directory.distance(from: size, scale: scale)
                if !matches, let closest, closest.distance <= distance { continue }
                guard let icon = file(named: name, in: directory, formats: formats) else { continue }
                if matches { return icon }
                closest = (icon, distance)
            }
            return closest?.icon
        }

        private func file(named name: String, in directory: Directory, formats: [Format]) -> Icon? {
            for root in roots {
                for format in formats {
                    let path = root + "/" + directory.path + "/" + name + "." + format.rawValue
                    if FileManager.default.fileExists(atPath: path) {
                        return Icon(
                            path: path,
                            format: format,
                            size: directory.size,
                            scale: directory.scale,
                            isScalable: directory.kind == .scalable || format == .svg
                        )
                    }
                }
            }
            return nil
        }

        /// A comma-separated list, as the index writes them.
        static func list(_ value: String?) -> [String] {
            (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }

        /// The groups of an index file, each with its keys. Comments, and
        /// keys in other languages, are left out.
        static func parse(_ text: String) -> [String: [String: String]] {
            var groups: [String: [String: String]] = [:]
            var group: String?
            for line in text.split(whereSeparator: \.isNewline) {
                let line = line.trimmingCharacters(in: .whitespaces)
                if line.isEmpty || line.hasPrefix("#") { continue }
                if line.hasPrefix("["), line.hasSuffix("]") {
                    let name = String(line.dropFirst().dropLast())
                    group = name
                    // The first of two groups with a name is the one read.
                    if groups[name] == nil { groups[name] = [:] }
                    continue
                }
                guard let group, let equals = line.firstIndex(of: "=") else { continue }
                let key = line[..<equals].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                if key.isEmpty || key.contains("[") || groups[group]?[key] != nil { continue }
                groups[group]?[key] = value
            }
            return groups
        }
    }

    /// A folder of icons in a theme, all drawn for one size.
    struct Directory: Equatable, Sendable {

        enum Kind: String, Sendable {
            /// Icons for exactly one size.
            case fixed = "Fixed"
            /// Icons that can be drawn at any size in a range.
            case scalable = "Scalable"
            /// Icons for sizes within a few points of one.
            case threshold = "Threshold"
        }

        /// The folder, under the theme's.
        let path: String

        let size: Int

        let scale: Int

        let kind: Kind

        let minimumSize: Int

        let maximumSize: Int

        let threshold: Int

        init?(path: String, keys: [String: String]) {
            guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains(".."),
                  let size = keys["Size"].flatMap({ Int($0) }), size > 0 else { return nil }
            self.path = path
            self.size = size
            self.scale = max(keys["Scale"].flatMap { Int($0) } ?? 1, 1)
            self.kind = keys["Type"].flatMap(Kind.init(rawValue:)) ?? .threshold
            self.minimumSize = keys["MinSize"].flatMap { Int($0) } ?? size
            self.maximumSize = keys["MaxSize"].flatMap { Int($0) } ?? size
            self.threshold = keys["Threshold"].flatMap { Int($0) } ?? 2
        }

        /// Whether the folder's icons were made for a size.
        func matches(size: Int, scale: Int) -> Bool {
            guard self.scale == scale else { return false }
            switch kind {
            case .fixed:
                return self.size == size
            case .scalable:
                return minimumSize <= size && size <= maximumSize
            case .threshold:
                return self.size - threshold <= size && size <= self.size + threshold
            }
        }

        /// How far the folder's icons are from a size, in pixels.
        func distance(from size: Int, scale: Int) -> Int {
            let wanted = size * scale
            switch kind {
            case .fixed:
                return abs(self.size * self.scale - wanted)
            case .scalable:
                if wanted < minimumSize * self.scale { return minimumSize * self.scale - wanted }
                if wanted > maximumSize * self.scale { return wanted - maximumSize * self.scale }
                return 0
            case .threshold:
                if wanted < (self.size - threshold) * self.scale { return minimumSize * self.scale - wanted }
                if wanted > (self.size + threshold) * self.scale { return wanted - maximumSize * self.scale }
                return 0
            }
        }
    }
}
