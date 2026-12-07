import Foundation

/// 유니코드 문자열 주입용 분할(설계서 6절 키 입력). 글자(Character) 경계를 지켜 한글 조합,
/// 이모지 같은 서로게이트 문자가 중간에서 잘리지 않게 합니다.
public enum TextChunker {
    public static let defaultMaxUTF16 = 16

    public static func chunks(_ text: String, maxUTF16: Int = defaultMaxUTF16) -> [[UInt16]] {
        var result: [[UInt16]] = []
        var current: [UInt16] = []
        for character in text {
            let units = Array(String(character).utf16)
            if !current.isEmpty, current.count + units.count > maxUTF16 {
                result.append(current)
                current = []
            }
            current.append(contentsOf: units)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
