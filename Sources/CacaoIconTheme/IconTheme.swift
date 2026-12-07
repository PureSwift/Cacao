//
//  IconTheme.swift
//  CacaoIconTheme
//
//  Icons by name, from the icon themes a Linux desktop has installed, as
//  the freedesktop Icon Theme Specification finds them: in the theme, then
//  in the themes it inherits from, then in hicolor, then among the icons
//  that belong to no theme.
//

import Foundation

/// An icon theme, with the themes it falls back on, read from the folders
/// icon themes are installed in.
public struct IconTheme: Sendable {

    /// A kind of picture file an icon can be.
    public enum Format: String, Sendable, CaseIterable {
        case png
        case svg
        case xpm
    }

    /// An icon's file, and what it was made for.
    public struct Icon: Equatable, Sendable {

        public var path: String

        public var format: Format

        /// The size in points the file was drawn for, or nil for an icon
        /// that belongs to no theme, whose size only the file says.
        public var size: Int?

        /// The pixels to the point the file was drawn for.
        public var scale: Int

        /// Whether the file can be drawn at any size.
        public var isScalable: Bool

        public init(path: String, format: Format, size: Int?, scale: Int, isScalable: Bool) {
            self.path = path
            self.format = format
            self.size = size
            self.scale = scale
            self.isScalable = isScalable
        }
    }

    /// The theme's name, as its folder is named.
    public let name: String

    /// The theme and those it falls back on, in the order they're asked.
    let themes: [Theme]

    /// The folders icon themes are in, in the order they're asked.
    let searchPaths: [String]

    /// The theme every other falls back on.
    public static let fallbackName = "hicolor"

    /// Reads a theme and the themes it inherits from. A theme that isn't
    /// installed is left out, so a name nothing has still gives hicolor's
    /// icons and those of no theme.
    ///
    /// - Parameters:
    ///   - name: The theme's name, as its folder is named.
    ///   - searchPaths: The folders themes are in. An app's own icons go
    ///     before `defaultSearchPaths`.
    public init(name: String, searchPaths: [String] = IconTheme.defaultSearchPaths) {
        self.name = name
        self.searchPaths = searchPaths
        var themes: [Theme] = []
        var seen: Set<String> = []
        var queue = [name]
        // Breadth first: a theme's own parents before theirs.
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard next != Self.fallbackName, seen.insert(next).inserted else { continue }
            guard let theme = Theme(name: next, searchPaths: searchPaths) else { continue }
            themes.append(theme)
            queue.append(contentsOf: theme.inherits)
        }
        if let fallback = Theme(name: Self.fallbackName, searchPaths: searchPaths) {
            themes.append(fallback)
        }
        self.themes = themes
    }

    /// The folders icon themes are installed in: the user's own, then the
    /// system's, then the folder for icons of no theme.
    public static var defaultSearchPaths: [String] {
        searchPaths(environment: ProcessInfo.processInfo.environment)
    }

    static func searchPaths(environment: [String: String]) -> [String] {
        var paths: [String] = []
        let home = environment["HOME"].flatMap { $0.isEmpty ? nil : $0 }
        if let home {
            paths.append(home + "/.icons")
        }
        if let data = environment["XDG_DATA_HOME"], !data.isEmpty {
            paths.append(data + "/icons")
        } else if let home {
            paths.append(home + "/.local/share/icons")
        }
        let dataDirectories = environment["XDG_DATA_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share"
        for directory in dataDirectories.split(separator: ":") where !directory.isEmpty {
            let trimmed = directory.hasSuffix("/") ? String(directory.dropLast()) : String(directory)
            paths.append(trimmed + "/icons")
        }
        paths.append("/usr/share/pixmaps")
        var seen: Set<String> = []
        return paths.filter { seen.insert($0).inserted }
    }

    /// Finds an icon by name.
    ///
    /// A name that starts with `/` is a file's path, as a desktop entry
    /// may give, and is found if the file is there. With `fallbacks`, a
    /// name nothing has is tried again without its last word, as
    /// `network-wireless-signal-good` falls back on `network-wireless`,
    /// with `-symbolic` kept at the end.
    ///
    /// - Parameters:
    ///   - name: The icon's name, without a file extension.
    ///   - size: The size it will be shown at, in points.
    ///   - scale: The screen's pixels to the point.
    ///   - formats: The kinds of file the caller can draw, the best first.
    ///   - fallbacks: Whether to try less specific names.
    public func icon(
        named name: String,
        size: Int,
        scale: Int = 1,
        formats: [Format] = [.png],
        fallbacks: Bool = true
    ) -> Icon? {
        guard !name.isEmpty, !formats.isEmpty else { return nil }
        if name.hasPrefix("/") {
            guard let format = formats.first(where: { name.lowercased().hasSuffix("." + $0.rawValue) }),
                  FileManager.default.fileExists(atPath: name) else { return nil }
            return Icon(path: name, format: format, size: nil, scale: 1, isScalable: format == .svg)
        }
        // A name is one path component: nothing reaches outside the themes.
        guard !name.contains("/") else { return nil }
        for candidate in fallbacks ? Self.names(for: name) : [name] {
            for theme in themes {
                if let icon = theme.icon(named: candidate, size: size, scale: scale, formats: formats) {
                    return icon
                }
            }
            // Icons of no theme, in the folders themselves.
            for path in searchPaths {
                for format in formats {
                    let file = path + "/" + candidate + "." + format.rawValue
                    if FileManager.default.fileExists(atPath: file) {
                        return Icon(path: file, format: format, size: nil, scale: 1, isScalable: format == .svg)
                    }
                }
            }
        }
        return nil
    }

    /// A name, then the same without its last words, one at a time.
    static func names(for name: String) -> [String] {
        let symbolic = "-symbolic"
        let isSymbolic = name.hasSuffix(symbolic) && name.count > symbolic.count
        var base = isSymbolic ? String(name.dropLast(symbolic.count)) : name
        var names = [name]
        while let dash = base.lastIndex(of: "-"), dash != base.startIndex {
            base = String(base[..<dash])
            names.append(isSymbolic ? base + symbolic : base)
        }
        return names
    }
}
