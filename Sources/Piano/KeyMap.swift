import Carbon
import Foundation

/// Two "manuals" on the computer keyboard, by physical key position so it
/// works with any keyboard layout:
///
///   lower hand:  Z row = white keys, A row = black keys   (C … E, 17 notes)
///   upper hand:  Q row = white keys, number row = black   (C … G, 20 notes)
enum KeyMap {
    enum Manual { case lower, upper }

    /// keyCode → (manual, semitones above that manual's base C)
    static let notes: [UInt16: (Manual, Int)] = {
        var m: [UInt16: (Manual, Int)] = [:]
        let lower: [(UInt16, Int)] = [
            (6, 0), (1, 1), (7, 2), (2, 3), (8, 4), (9, 5), (5, 6), (11, 7), (4, 8), (45, 9),
            (38, 10), (46, 11), (43, 12), (37, 13), (47, 14), (41, 15), (44, 16),
        ]
        let upper: [(UInt16, Int)] = [
            (12, 0), (19, 1), (13, 2), (20, 3), (14, 4), (15, 5), (23, 6), (17, 7), (22, 8), (16, 9),
            (26, 10), (32, 11), (34, 12), (25, 13), (31, 14), (29, 15), (35, 16), (33, 17), (24, 18), (30, 19),
        ]
        for (k, o) in lower { m[k] = (.lower, o) }
        for (k, o) in upper { m[k] = (.upper, o) }
        return m
    }()

    enum Control: UInt16 {
        case space = 49, tab = 48, escape = 53, enter = 36, keypadEnter = 76
        case left = 123, right = 124, down = 125, up = 126
    }

    /// Characters printed on the user's physical keys (current input source).
    static func labels() -> [UInt16: String] {
        var out: [UInt16: String] = [:]
        for code in notes.keys { out[code] = label(for: code) ?? ansiFallback[code] ?? "?" }
        return out
    }

    private static func label(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { buf -> OSStatus in
            guard let layout = buf.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s.uppercased()
    }

    private static let ansiFallback: [UInt16: String] = [
        6: "Z", 1: "S", 7: "X", 2: "D", 8: "C", 9: "V", 5: "G", 11: "B", 4: "H", 45: "N", 38: "J",
        46: "M", 43: ",", 37: "L", 47: ".", 41: ";", 44: "/", 12: "Q", 19: "2", 13: "W", 20: "3",
        14: "E", 15: "R", 23: "5", 17: "T", 22: "6", 16: "Y", 26: "7", 32: "U", 34: "I", 25: "9",
        31: "O", 29: "0", 35: "P", 33: "[", 24: "=", 30: "]",
    ]
}
