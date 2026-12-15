//
//  WindowColors.swift
//  CacaoTokens
//
//  Created by Alsey Coleman Miller on 11/23/26.
//

import CacaoRender

public extension StyleTokens {

    /// Windows: their background, border and shadow.
    struct WindowColors: Hashable, Sendable {

        /// What the window's content sits on.
        public var background: ResolvedColor

        /// The background of documents, lists, text views and fields.
        public var contentBackground: ResolvedColor

        /// The line around the window, inside its shadow, so windows stay
        /// apart where shadows are off.
        public var border: ResolvedColor

        /// The shadow of the focused window.
        public var shadow: Shadow

        /// The shadow of other windows: closer and lighter, so the focused
        /// window stands above them.
        public var inactiveShadow: Shadow

        init(_ resolver: Resolver) {
            background = resolver.windowBackground
            contentBackground = resolver.contentBackground
            border = resolver.pick(light: Palette.black.opacity(0.2), dark: Palette.black.opacity(0.7), highLight: Palette.black.opacity(0.7), highDark: Palette.white.opacity(0.6))
            shadow = Shadow(color: Palette.black.opacity(resolver.pick(light: 0.22, dark: 0.5)), radius: 20, offsetY: 6)
            inactiveShadow = Shadow(color: Palette.black.opacity(resolver.pick(light: 0.14, dark: 0.36)), radius: 10, offsetY: 3)
        }
    }

    /// The title bar, with the window buttons on its leading side.
    struct TitleBarColors: Hashable, Sendable {

        /// The title bar of the focused window: shaded a step darker toward
        /// the bottom.
        public var background: Gradient

        /// The title bar of other windows: flat, the window's background.
        public var inactiveBackground: Gradient

        /// The title of the focused window.
        public var text: ResolvedColor

        /// The title of other windows.
        public var inactiveText: ResolvedColor

        /// The line along the bottom, between the title bar and content.
        public var separator: ResolvedColor

        /// The close, minimize and zoom buttons.
        public var windowButton: WindowButtonColors

        init(_ resolver: Resolver) {
            background = resolver.pick(
                light: resolver.shaded(top: Palette.neutral100, bottom: Palette.neutral150),
                dark: resolver.shaded(top: Palette.neutral750, bottom: Palette.neutral800)
            )
            inactiveBackground = Gradient(resolver.windowBackground)
            text = resolver.primaryText
            inactiveText = resolver.pick(light: Palette.neutral500, dark: Palette.neutral500, highLight: Palette.neutral600, highDark: Palette.neutral300)
            separator = resolver.separator
            windowButton = WindowButtonColors(resolver)
        }
    }

    /// The close, minimize and zoom buttons: red, yellow and green circles,
    /// gray in windows that aren't focused, with their glyphs while the
    /// pointer is over any of them. At high contrast they're neutral
    /// circles that always have a glyph, so nothing is told by color alone.
    ///
    /// `face(of:isActive:isGroupHovered:isHovered:isPressed:)` says which of
    /// these a button has.
    struct WindowButtonColors: Hashable, Sendable {

        /// A button's circle.
        public var fill: ResolvedColor

        /// A hovered button's circle.
        public var hoverFill: ResolvedColor

        /// A pressed button's circle.
        public var pressedFill: ResolvedColor

        /// A button's glyph.
        public var glyph: ResolvedColor

        /// The close button's circle while hovered or pressed: red, the one
        /// warning on the title bar.
        public var closeHoverFill: ResolvedColor

        /// The close button's glyph while hovered or pressed.
        public var closeHoverGlyph: ResolvedColor

        /// Whether the buttons have colors, and hide their glyphs.
        public var isColored: Bool

        /// The close button's circle, where the buttons have colors.
        public var closeFill: ResolvedColor

        /// The minimize button's.
        public var minimizeFill: ResolvedColor

        /// The maximize button's.
        public var maximizeFill: ResolvedColor

        /// Every button's circle in a window that isn't focused.
        public var inactiveFill: ResolvedColor

        /// A glyph on a colored circle.
        public var coloredGlyph: ResolvedColor

        /// What darkens a colored circle while it's pressed.
        public var pressedShade: ResolvedColor

        init(_ resolver: Resolver) {
            fill = resolver.ink(resolver.isHighContrast ? 0.16 : resolver.pick(light: 0.07, dark: 0.09))
            hoverFill = resolver.ink(resolver.isHighContrast ? 0.26 : resolver.pick(light: 0.13, dark: 0.16))
            pressedFill = resolver.ink(resolver.isHighContrast ? 0.36 : resolver.pick(light: 0.2, dark: 0.24))
            glyph = resolver.pick(light: Palette.neutral600, dark: Palette.neutral300, highLight: Palette.neutral900, highDark: Palette.light)
            closeHoverFill = Palette.destructive
            closeHoverGlyph = Palette.white
            isColored = !resolver.isHighContrast
            closeFill = Palette.windowClose
            minimizeFill = Palette.windowMinimize
            maximizeFill = Palette.windowMaximize
            inactiveFill = resolver.ink(resolver.pick(light: 0.16, dark: 0.2))
            coloredGlyph = Palette.black.opacity(0.6)
            pressedShade = Palette.black.opacity(0.2)
        }

        /// How a button is drawn: its circle, what's laid over the circle,
        /// and its glyph, if it shows one.
        public struct Face: Hashable, Sendable {

            public var fill: ResolvedColor

            public var shade: ResolvedColor?

            public var glyph: ResolvedColor?
        }

        /// How a button is drawn, in a focused window or another, with the
        /// pointer over any of the buttons, over this one, or holding it
        /// down.
        public func face(
            of button: WindowButtonLayout.Button,
            isActive: Bool,
            isGroupHovered: Bool,
            isHovered: Bool,
            isPressed: Bool
        ) -> Face {
            guard isColored else {
                if button == .close, isHovered || isPressed {
                    return Face(fill: closeHoverFill, glyph: closeHoverGlyph)
                }
                return Face(fill: isPressed ? pressedFill : isHovered ? hoverFill : fill, glyph: glyph)
            }
            // The buttons of a window behind work, and show it.
            let isLit = isGroupHovered || isHovered || isPressed
            guard isActive || isLit else {
                return Face(fill: inactiveFill)
            }
            let fill = switch button {
            case .close: closeFill
            case .minimize: minimizeFill
            case .maximize: maximizeFill
            }
            return Face(fill: fill, shade: isPressed ? pressedShade : nil, glyph: isLit ? coloredGlyph : nil)
        }
    }

    /// A toolbar, which continues the title bar as one surface.
    struct ToolbarColors: Hashable, Sendable {

        /// The toolbar of the focused window.
        public var background: Gradient

        /// The toolbar of other windows.
        public var inactiveBackground: Gradient

        /// The line along the bottom, between the toolbar and content.
        public var separator: ResolvedColor

        init(_ resolver: Resolver) {
            let titleBar = TitleBarColors(resolver)
            background = titleBar.background
            inactiveBackground = titleBar.inactiveBackground
            separator = titleBar.separator
        }
    }

    /// A window's source list, along its leading edge.
    struct SidebarColors: Hashable, Sendable {

        /// The sidebar: a step off the window's background.
        public var background: ResolvedColor

        /// A row's label.
        public var text: ResolvedColor

        /// Section headers and counts.
        public var secondaryText: ResolvedColor

        /// The selected row in the focused window: the sidebar tinted with
        /// the accent, so it reads as selected without the weight of a
        /// list's selection. At high contrast, the accent.
        public var selection: ResolvedColor

        /// The selected row's label in the focused window.
        public var selectionText: ResolvedColor

        /// The selected row in other windows: neutral.
        public var inactiveSelection: ResolvedColor

        /// The selected row's label in other windows.
        public var inactiveSelectionText: ResolvedColor

        /// The line between the sidebar and the content.
        public var separator: ResolvedColor

        init(_ resolver: Resolver) {
            let background = resolver.pick(light: Palette.neutral100, dark: Palette.neutral800)
            self.background = background
            text = resolver.primaryText
            secondaryText = resolver.secondaryText
            if resolver.isHighContrast {
                selection = resolver.accentFill
                selectionText = resolver.onAccent
            } else {
                selection = background.mixed(with: resolver.accent, by: resolver.pick(light: 0.22, dark: 0.34))
                selectionText = resolver.primaryText
            }
            inactiveSelection = resolver.inactiveSelection
            inactiveSelectionText = resolver.primaryText
            separator = resolver.separator
        }
    }
}
