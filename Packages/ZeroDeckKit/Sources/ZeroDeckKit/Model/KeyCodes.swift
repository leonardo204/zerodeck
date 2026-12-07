/// 키 이름 → macOS 가상 키코드(ANSI 배열 물리 키 기준). 출처: Carbon HIToolbox Events.h의 kVK_ 상수.
public enum KeyCodes {
    public static let table: [String: UInt16] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
        "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
        "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "=": 0x18,
        "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C, "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20,
        "[": 0x21, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28, ";": 0x29,
        "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F, "`": 0x32,
        "return": 0x24, "tab": 0x30, "space": 0x31, "delete": 0x33, "escape": 0x35,
        "forwarddelete": 0x75, "home": 0x73, "end": 0x77, "pageup": 0x74, "pagedown": 0x79,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61, "f7": 0x62,
        "f8": 0x64, "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F, "f13": 0x69, "f14": 0x6B,
        "f15": 0x71, "f16": 0x6A, "f17": 0x40, "f18": 0x4F, "f19": 0x50, "f20": 0x5A
    ]

    /// 실제 키보드가 fn 표시(secondary function)를 붙여 보내는 키: F1~F20과 방향, 이동 키.
    /// macOS 기본 단축키(예: 데스크톱 보기 F11)는 이 표시가 있어야 반응합니다.
    public static func carriesFunctionFlag(_ key: String) -> Bool {
        let k = key.lowercased()
        if k.count >= 2, k.first == "f", let n = Int(k.dropFirst()), (1...20).contains(n) { return true }
        return ["left", "right", "up", "down", "home", "end", "pageup", "pagedown", "forwarddelete"].contains(k)
    }

    public static func code(for key: String) -> UInt16? {
        table[key.lowercased()]
    }

    public static func displayName(for key: String) -> String {
        let special: [String: String] = [
            "return": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "escape": "⎋",
            "forwarddelete": "⌦", "left": "←", "right": "→", "up": "↑", "down": "↓",
            "pageup": "PgUp", "pagedown": "PgDn", "home": "Home", "end": "End"
        ]
        let k = key.lowercased()
        if let s = special[k] { return s }
        return k.uppercased()
    }
}
