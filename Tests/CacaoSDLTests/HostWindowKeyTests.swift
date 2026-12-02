import CacaoHost
import SDL3Swift
import Testing

@Suite struct HostWindowKeyTests {

    private func key(_ character: Unicode.Scalar, _ modifiers: KeyModifiers = [], typing: Bool) -> HostKey? {
        HostWindow.key(Keycode(rawValue: character.value), modifiers: modifiers, isTyping: typing)
    }

    @Test func plainKeysCountWithoutTextInput() {
        #expect(key("w", typing: false) == .character("w"))
        #expect(key("1", typing: false) == .character("1"))
        #expect(key(" ", typing: false) == .space)
        #expect(HostWindow.key(.space, modifiers: [], isTyping: false) == .space)
        #expect(HostWindow.key(.return, modifiers: [], isTyping: false) == .returnKey)
    }

    @Test func typingArrivesAsTextInput() {
        #expect(key("w", typing: true) == nil)
        #expect(key(" ", typing: true) == nil)
        #expect(HostWindow.key(.left, modifiers: [], isTyping: true) == .left)
    }

    @Test func shortcutsCountWhileTyping() {
        #expect(key("c", .leftControl, typing: true) == .character("c"))
        #expect(key("v", .leftGUI, typing: true) == .character("v"))
        #expect(key(" ", .leftControl, typing: true) == .space)
    }

    @Test func nonPrintableKeysAreIgnored() {
        #expect(HostWindow.key(Keycode(rawValue: 0x4000_003A), modifiers: [], isTyping: false) == nil)
    }
}
