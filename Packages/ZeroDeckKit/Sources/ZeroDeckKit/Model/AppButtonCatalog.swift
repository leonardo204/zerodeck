import Foundation

/// 앱별 기본 버튼 묶음("현재 앱" 탭)
///
/// 설정에 그 앱의 프로필이 없을 때, 기본 단축키 12개 대신 이 묶음을 씁니다.
/// 단축키는 각 앱의 메뉴 막대에 적힌 값(2026-12 확인)만 넣습니다. 메뉴에 없는 단축키는
/// 앱 소스에서 확인한 것만 넣습니다(Naby).
public enum AppButtonCatalog {
    /// 이 앱에 맞춘 버튼 묶음. 등록되지 않은 앱이면 nil
    /// 앱 버튼 뒤에 공통 창 제어 버튼을 붙입니다. 앱 버튼과 같은 단축키인 창 제어 버튼은 뺍니다.
    public static func buttons(for bundleId: String) -> [DeckItem]? {
        guard let make = entries[bundleId] else { return nil }
        let builder = Builder(bundleId: bundleId)
        let own = make(builder)
        let used = Set(own.compactMap(hotkeySignature))
        return own + windowControls(builder).filter { item in
            guard let sig = hotkeySignature(item) else { return true }
            return !used.contains(sig)
        }
    }

    /// 모든 앱 묶음에 공통으로 붙는 창 제어 버튼(기본 프로필 "창 관리" 폴더와 같은 단축키)
    static func windowControls(_ b: Builder) -> [DeckItem] {
        [
            b.key("창 닫기", "xmark.square", 0, "w"),
            b.key("최소화", "minus.square", 0, "m"),
            b.key("앱 전환", "arrow.left.arrow.right.square", 0, "tab"),
            b.key("왼쪽 절반", "rectangle.lefthalf.filled", 2, "left", [.control, .fn]),
            b.key("오른쪽 절반", "rectangle.righthalf.filled", 2, "right", [.control, .fn]),
            b.key("화면 채우기", "rectangle.inset.filled", 2, "f", [.control, .fn]),
            b.key("가운데", "rectangle.center.inset.filled", 2, "c", [.control, .fn]),
        ]
    }

    static func hotkeySignature(_ item: DeckItem) -> String? {
        guard case .button(let b) = item, case .hotkey(let h) = b.action else { return nil }
        return h.key.lowercased() + ":" + h.modifiers.map(\.rawValue).sorted().joined(separator: "+")
    }

    /// 묶음이 등록된 앱의 번들 ID
    public static var bundleIds: [String] { Array(entries.keys) }

    struct Builder: Sendable {
        let bundleId: String

        func key(_ title: String, _ symbol: String, _ color: Int, _ k: String, _ mods: [KeyModifier] = [.cmd]) -> DeckItem {
            .button(DeckButton(id: Personalizer.stableId("catalog:\(bundleId):\(title)"), title: title,
                               icon: .symbol(symbol), style: ButtonStyle(colorIndex: color),
                               action: .hotkey(Hotkey(key: k, modifiers: mods))))
        }

        func action(_ title: String, _ symbol: String, _ color: Int, _ action: Action) -> DeckItem {
            .button(DeckButton(id: Personalizer.stableId("catalog:\(bundleId):\(title)"), title: title,
                               icon: .symbol(symbol), style: ButtonStyle(colorIndex: color), action: action))
        }
    }

    static let entries: [String: @Sendable (Builder) -> [DeckItem]] = [
        // Naby: 앱 안 단축키(⌘T 새 탭, ⌘W 탭 닫기, ⌘1~⌘9 탭 이동, ⌘9는 마지막 탭, ⌘F 찾기)
        "dev.naby.app": { b in [
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("탭 닫기", "xmark.square", 7, "w"),
            b.key("1번 탭", "1.square", 1, "1"),
            b.key("2번 탭", "2.square", 1, "2"),
            b.key("3번 탭", "3.square", 1, "3"),
            b.key("마지막 탭", "chevron.right.2", 1, "9"),
            b.key("찾기", "magnifyingglass", 9, "f"),
            b.key("복사", "doc.on.doc", 3, "c"),
            b.key("붙여넣기", "doc.on.clipboard", 3, "v"),
            b.key("이모지", "face.smiling", 5, "space", [.control, .cmd]),
            b.key("확대", "plus.magnifyingglass", 0, "="),
            b.key("설정", "gearshape", 0, ","),
        ] },

        "com.apple.finder": { b in [
            b.key("새 윈도우", "macwindow.badge.plus", 2, "n"),
            b.key("새 폴더", "folder.badge.plus", 2, "n", [.cmd, .shift]),
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("정보 가져오기", "info.circle", 1, "i"),
            b.key("훑어보기", "eye", 1, "y"),
            b.key("복제", "plus.rectangle.on.rectangle", 1, "d"),
            b.key("휴지통으로 이동", "trash", 7, "delete"),
            b.key("뒤로", "arrow.backward", 0, "["),
            b.key("상위 폴더", "arrow.up", 0, "up"),
            b.key("폴더로 이동", "arrow.right.circle", 3, "g", [.cmd, .shift]),
            b.key("다운로드", "arrow.down.circle", 9, "l", [.cmd, .option]),
            b.key("찾기", "magnifyingglass", 9, "f"),
        ] },

        "com.apple.iCal": { b in [
            b.key("새 이벤트", "calendar.badge.plus", 2, "n"),
            b.key("오늘", "calendar.circle", 7, "t"),
            b.key("이전", "chevron.left", 0, "left"),
            b.key("다음", "chevron.right", 0, "right"),
            b.key("일별", "1.square", 1, "1"),
            b.key("주별", "2.square", 1, "2"),
            b.key("월별", "3.square", 1, "3"),
            b.key("연도별", "4.square", 1, "4"),
            b.key("날짜로 이동", "calendar", 3, "t", [.cmd, .shift]),
            b.key("새로 고침", "arrow.clockwise", 0, "r"),
        ] },

        "com.apple.Notes": { b in [
            b.key("새 메모", "square.and.pencil", 5, "n"),
            b.key("새 폴더", "folder.badge.plus", 5, "n", [.cmd, .shift]),
            b.key("체크리스트", "checklist", 4, "l", [.cmd, .shift]),
            b.key("제목", "textformat.size.larger", 1, "t", [.cmd, .shift]),
            b.key("소제목", "textformat.size", 1, "h", [.cmd, .shift]),
            b.key("본문", "textformat", 1, "b", [.cmd, .shift]),
            b.key("글머리 목록", "list.bullet", 9, "7", [.cmd, .shift]),
            b.key("번호 목록", "list.number", 9, "9", [.cmd, .shift]),
            b.key("표", "tablecells", 3, "t", [.cmd, .option]),
            b.key("찾기", "magnifyingglass", 2, "f"),
        ] },

        "com.coteditor.CotEditor": { b in [
            b.key("새 문서", "doc.badge.plus", 2, "n"),
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("열기", "folder", 2, "o"),
            b.key("저장", "square.and.arrow.down", 3, "s"),
            b.key("찾기", "magnifyingglass", 9, "f"),
            b.key("다음 찾기", "arrow.down.circle", 9, "g"),
            b.key("모두 찾기", "text.magnifyingglass", 9, "f", [.cmd, .shift]),
            b.key("줄 번호로 이동", "arrow.right.to.line", 1, "l"),
            b.key("빠른 동작", "command", 1, "k"),
            b.key("실행 취소", "arrow.uturn.backward", 0, "z"),
            b.key("다시 실행", "arrow.uturn.forward", 0, "z", [.cmd, .shift]),
            b.key("창 닫기", "xmark.square", 7, "w"),
        ] },

        "com.idmcomp.uex": { b in [
            b.key("새 파일", "doc.badge.plus", 2, "n"),
            b.key("빨리 열기", "folder", 2, "o", [.cmd, .shift]),
            b.key("저장", "square.and.arrow.down", 3, "s"),
            b.key("다음 찾기", "arrow.down.circle", 9, "g"),
            b.key("바꾸기", "arrow.left.arrow.right", 9, "r"),
            b.key("파일 내에서 찾기", "doc.text.magnifyingglass", 9, "f", [.cmd, .shift]),
            b.key("줄로 이동", "arrow.right.to.line", 1, "l"),
            b.key("열 모드", "rectangle.split.3x1", 1, "c", [.cmd, .shift]),
            b.key("자동 줄바꿈", "text.alignleft", 1, "w", [.cmd, .option]),
            b.key("실행 취소", "arrow.uturn.backward", 0, "z"),
            b.key("닫기", "xmark.square", 7, "w"),
        ] },

        "at.studio.AsideBrowser": { b in [
            b.key("Aside에 묻기", "sparkles", 6, "e"),
            b.key("새 태스크", "plus.bubble", 6, "e", [.cmd, .shift]),
            b.key("패널 표시", "sidebar.right", 6, "s"),
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("탭 닫기", "xmark.square", 7, "w"),
            b.key("닫은 탭 열기", "arrow.uturn.backward.square", 1, "t", [.cmd, .shift]),
            b.key("새로고침", "arrow.clockwise", 0, "r"),
            b.key("뒤로", "arrow.backward", 0, "["),
            b.key("앞으로", "arrow.forward", 0, "]"),
            b.key("주소창", "magnifyingglass", 3, "l"),
            b.key("링크 복사", "link", 3, "c", [.cmd, .shift]),
            b.key("탭 검색", "rectangle.and.text.magnifyingglass", 1, "a", [.cmd, .shift]),
        ] },

        "com.apple.Preview": { b in [
            b.key("열기", "folder", 2, "o"),
            b.key("저장", "square.and.arrow.down", 3, "s"),
            b.key("확대", "plus.magnifyingglass", 0, "="),
            b.key("축소", "minus.magnifyingglass", 0, "-"),
            b.key("실제 크기", "1.magnifyingglass", 0, "0"),
            b.key("크기에 맞게", "arrow.up.left.and.down.right.magnifyingglass", 0, "9"),
            b.key("사이드바", "sidebar.left", 1, "1", [.cmd, .option]),
            b.key("썸네일", "square.grid.2x2", 1, "2", [.cmd, .option]),
            b.key("마크업", "pencil.tip.crop.circle", 9, "a", [.cmd, .shift]),
            b.key("인스펙터", "info.circle", 1, "i"),
            b.key("페이지로 이동", "arrow.right.doc.on.clipboard", 3, "g", [.cmd, .option]),
            b.key("슬라이드쇼", "play.rectangle", 9, "f", [.cmd, .shift]),
        ] },

        "com.apple.Music": { b in [
            b.action("재생/일시정지", "playpause.fill", 8, .media(.playPause)),
            b.key("이전 트랙", "backward.fill", 1, "left"),
            b.key("다음 트랙", "forward.fill", 1, "right"),
            b.key("음량 높이기", "speaker.wave.3.fill", 0, "up"),
            b.key("음량 낮추기", "speaker.wave.1.fill", 0, "down"),
            b.key("현재 노래로 이동", "music.note", 8, "l"),
            b.key("재생 대기 보기", "list.bullet", 9, "u", [.cmd, .option]),
            b.key("가사 보기", "quote.bubble", 9, "u", [.cmd, .control]),
            b.key("정보 가져오기", "info.circle", 1, "i"),
            b.key("스트림 URL 열기", "antenna.radiowaves.left.and.right", 3, "u"),
            b.key("찾기", "magnifyingglass", 2, "f", [.cmd, .option]),
        ] },

        "com.zerolive.MarkdownEditor": { b in [
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("열기", "folder", 2, "o"),
            b.key("저장", "square.and.arrow.down", 3, "s"),
            b.key("굵게", "bold", 0, "b"),
            b.key("기울임", "italic", 0, "i"),
            b.key("취소선", "strikethrough", 0, "d", [.cmd, .shift]),
            b.key("링크 삽입", "link", 1, "k"),
            b.key("인라인 코드", "chevron.left.forwardslash.chevron.right", 1, "e"),
            b.key("아웃라인", "list.bullet.indent", 9, "o", [.cmd, .shift]),
            b.key("타자기 모드", "character.cursor.ibeam", 9, "t", [.cmd, .shift]),
            b.key("실행 취소", "arrow.uturn.backward", 0, "z"),
        ] },

        "com.superlogical.rex": { b in [
            b.key("새 세션", "plus.bubble", 2, "n"),
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("세션 바꾸기", "arrow.left.arrow.right.square", 1, "k"),
            b.key("명령 팔레트", "command", 1, "p", [.cmd, .shift]),
            b.key("디렉터리로 이동", "folder", 3, "g", [.cmd, .shift]),
            b.key("사이드바", "sidebar.left", 9, "/"),
            b.key("활동 보기", "waveform.path.ecg", 9, "."),
            b.key("세션 새로 고침", "arrow.clockwise", 0, "r"),
            b.key("탭 닫기", "xmark.square", 7, "w", [.cmd, .option]),
            b.key("글자 크게", "textformat.size.larger", 0, "="),
            b.key("글자 작게", "textformat.size.smaller", 0, "-"),
        ] },

        "com.googlecode.iterm2": { b in [
            b.key("새 탭", "plus.square.on.square", 2, "t"),
            b.key("새 윈도우", "macwindow.badge.plus", 2, "n"),
            b.key("세로 분할", "rectangle.split.2x1", 1, "d"),
            b.key("가로 분할", "rectangle.split.1x2", 1, "d", [.cmd, .shift]),
            b.key("패널 최대화", "arrow.up.left.and.arrow.down.right", 1, "return", [.cmd, .shift]),
            b.key("빨리 열기", "magnifyingglass", 9, "o", [.cmd, .shift]),
            b.key("명령 기록", "clock.arrow.circlepath", 9, ";", [.cmd, .shift]),
            b.key("붙여넣기 기록", "doc.on.clipboard", 9, "h", [.cmd, .shift]),
            b.key("최근 디렉터리", "folder", 3, "/", [.cmd, .option]),
            b.key("커서 찾기", "cursorarrow.rays", 0, "/"),
            b.key("글자 크게", "textformat.size.larger", 0, "="),
            b.key("닫기", "xmark.square", 7, "w"),
        ] },

        "com.anthropic.claudefordesktop": { b in [
            b.key("새 채팅", "plus.bubble", 6, "n"),
            b.key("검색", "magnifyingglass", 6, "k", [.cmd, .shift]),
            b.key("명령 팔레트", "command", 1, "k"),
            b.key("사이드바", "sidebar.left", 9, "b"),
            b.key("이전 채팅", "chevron.up", 0, "[", [.cmd, .shift]),
            b.key("다음 채팅", "chevron.down", 0, "]", [.cmd, .shift]),
            b.key("터미널 보기", "terminal", 1, "j"),
            b.key("파일 보기", "doc.text", 1, "f", [.cmd, .shift]),
            b.key("변경 사항 보기", "plusminus", 1, "d", [.cmd, .shift]),
            b.key("브라우저 보기", "globe", 1, "b", [.cmd, .shift]),
            b.key("사이드 채팅", "bubble.left.and.bubble.right", 3, ";"),
            b.key("패널 닫기", "xmark.square", 7, "\\"),
        ] },

        "com.google.GeminiMacOS": { b in [
            b.key("새 채팅", "plus.bubble", 2, "n"),
            b.key("새 임시 채팅", "bubble.left.and.text.bubble.right", 2, "n", [.cmd, .shift]),
            b.key("최근 채팅", "clock", 1, "1"),
            b.key("검색", "magnifyingglass", 9, "f", [.cmd, .shift]),
            b.key("사이드바", "sidebar.left", 9, "s", [.cmd, .control]),
            b.key("미니 채팅", "rectangle.inset.bottomright.filled", 3, "\\"),
            b.key("새로고침", "arrow.clockwise", 0, "r"),
            b.key("텍스트 확대", "textformat.size.larger", 0, "="),
            b.key("텍스트 축소", "textformat.size.smaller", 0, "-"),
            b.key("닫기", "xmark.square", 7, "w"),
        ] },

        "com.cmuxterm.app": { b in [
            b.key("새 작업 공간", "plus.square.on.square", 2, "n"),
            b.key("작업 공간으로 이동", "arrow.right.circle", 2, "p"),
            b.key("명령어 팔레트", "command", 1, "p", [.cmd, .shift]),
            b.key("오른쪽으로 분할", "rectangle.split.2x1", 1, "d"),
            b.key("아래로 분할", "rectangle.split.1x2", 1, "d", [.cmd, .shift]),
            b.key("이전 작업 공간", "chevron.up", 0, "[", [.cmd, .control]),
            b.key("다음 작업 공간", "chevron.down", 0, "]", [.cmd, .control]),
            b.key("다음 화면", "chevron.right.square", 0, "]", [.cmd, .shift]),
            b.key("왼쪽 사이드바", "sidebar.left", 9, "b"),
            b.key("알림 표시", "bell", 5, "i"),
            b.key("닫은 탭 다시 열기", "arrow.uturn.backward.square", 3, "t", [.cmd, .shift]),
            b.key("탭 닫기", "xmark.square", 7, "w"),
        ] },
    ]
}
