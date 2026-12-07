import Foundation

/// 처음 실행할 때 만드는 기본 설정(미디어, 앱, 시스템 페이지). 미디어 페이지에는 미디어 버튼만, 볼륨 버튼은 시스템 페이지에 둡니다.
public enum DefaultConfig {
    public static func make() -> DeckConfig {
        let media = Page(name: "미디어", symbol: "play.circle", items: [
            .button(DeckButton(title: "재생/일시정지", icon: .symbol("playpause.fill"),
                               style: ButtonStyle(colorIndex: 3), action: .media(.playPause),
                               stateBinding: .playing)),
            .button(DeckButton(title: "이전 곡", icon: .symbol("backward.fill"),
                               style: ButtonStyle(colorIndex: 1), action: .media(.previous))),
            .button(DeckButton(title: "다음 곡", icon: .symbol("forward.fill"),
                               style: ButtonStyle(colorIndex: 1), action: .media(.next))),
            .button(DeckButton(title: "Music", icon: .appIcon(bundleId: "com.apple.Music"),
                               style: ButtonStyle(colorIndex: 8), action: .appOpen(bundleId: "com.apple.Music"))),
            .button(DeckButton(title: "Spotify", icon: .appIcon(bundleId: "com.spotify.client"),
                               style: ButtonStyle(colorIndex: 4), action: .appOpen(bundleId: "com.spotify.client")))
        ])
        let apps = Page(name: "앱", symbol: "square.grid.2x2", items: [
            .button(DeckButton(title: "Safari", icon: .appIcon(bundleId: "com.apple.Safari"),
                               style: ButtonStyle(colorIndex: 2), action: .appOpen(bundleId: "com.apple.Safari"))),
            .button(DeckButton(title: "Finder", icon: .appIcon(bundleId: "com.apple.finder"),
                               style: ButtonStyle(colorIndex: 2), action: .appOpen(bundleId: "com.apple.finder"))),
            .button(DeckButton(title: "터미널", icon: .appIcon(bundleId: "com.apple.Terminal"),
                               style: ButtonStyle(colorIndex: 11), action: .appOpen(bundleId: "com.apple.Terminal"))),
            .button(DeckButton(title: "메모", icon: .appIcon(bundleId: "com.apple.Notes"),
                               style: ButtonStyle(colorIndex: 5), action: .appOpen(bundleId: "com.apple.Notes"))),
            .button(DeckButton(title: "다운로드", icon: .symbol("arrow.down.circle.fill"),
                               style: ButtonStyle(colorIndex: 9), action: .openPath("~/Downloads"))),
            .button(DeckButton(title: "GitHub", icon: .symbol("globe"),
                               style: ButtonStyle(colorIndex: 0), action: .openURL("https://github.com"))),
            .button(DeckButton(title: "브라우저", icon: .appIcon(bundleId: ActionTarget.defaultBrowser),
                               style: ButtonStyle(colorIndex: 2), action: .appOpen(bundleId: ActionTarget.defaultBrowser))),
            .button(DeckButton(title: "새 탭", icon: .symbol("plus.square.on.square"),
                               style: ButtonStyle(colorIndex: 1),
                               action: .hotkey(Hotkey(key: "t", modifiers: [.cmd],
                                                      target: ActionTarget(bundleId: ActionTarget.defaultBrowser)))))
        ])
        let system = Page(name: "시스템", symbol: "gearshape", items: [
            .button(DeckButton(title: "음소거", icon: .symbol("speaker.slash.fill"),
                               style: ButtonStyle(colorIndex: 7), action: .volume(.toggleMute),
                               stateBinding: .muted)),
            .button(DeckButton(title: "볼륨 낮추기", icon: .symbol("speaker.wave.1.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.down(step: 6)))),
            .button(DeckButton(title: "볼륨 높이기", icon: .symbol("speaker.wave.3.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.up(step: 6)))),
            .button(micToggleButton()),
            .button(DeckButton(title: "화면 잠금", icon: .symbol("lock.fill"),
                               style: ButtonStyle(colorIndex: 10), action: .system(.lockScreen))),
            .button(DeckButton(title: "스크린샷", icon: .symbol("camera.viewfinder"),
                               style: ButtonStyle(colorIndex: 1), action: .system(.screenshot))),
            .button(DeckButton(title: "Mission Control", icon: .symbol("rectangle.3.group"),
                               style: ButtonStyle(colorIndex: 1), action: .system(.missionControl))),
            .button(DeckButton(title: "데스크톱 보기", icon: .symbol("menubar.dock.rectangle"),
                               style: ButtonStyle(colorIndex: 1), action: .system(.showDesktop))),
            .button(DeckButton(title: "화면 끄기", icon: .symbol("moon.fill"),
                               style: ButtonStyle(colorIndex: 11), action: .system(.sleepDisplay))),
            .folder(Folder(title: "창 관리", icon: .symbol("macwindow.on.rectangle"),
                           style: ButtonStyle(colorIndex: 9), items: [
                .button(DeckButton(title: "창 닫기", icon: .symbol("xmark.square"),
                                   action: .hotkey(Hotkey(key: "w", modifiers: [.cmd])))),
                .button(DeckButton(title: "앱 전환", icon: .symbol("arrow.left.arrow.right.square"),
                                   action: .hotkey(Hotkey(key: "tab", modifiers: [.cmd])))),
                .button(DeckButton(title: "최소화", icon: .symbol("minus.square"),
                                   action: .hotkey(Hotkey(key: "m", modifiers: [.cmd])))),
            ] + windowTileButtons()))
        ])
        let profile = Profile(name: "기본", pages: [system, media, apps, aiPage(), meetingPage(), macroPage()])
        return DeckConfig(profiles: [profile] + exampleProfiles(), defaultProfileId: profile.id, pinned: defaultPins())
    }

    // MARK: 기본 제공 버튼 세트(스트림덱 사용 사례 반영: 마이크, 회의, 창 배치, 매크로, 고정 버튼)

    /// 맥 기본 마이크 입력을 끄고 켭니다(입력 음량 0 ↔ 75). 다른 앱을 제어하지 않아 자동화 권한 창이 뜨지 않습니다.
    public static let micToggleScript = """
    set s to (get volume settings)
    if input volume of s > 0 then
        set volume input volume 0
        return "마이크를 껐습니다."
    else
        set volume input volume 75
        return "마이크를 켰습니다."
    end if
    """

    public static func micToggleButton() -> DeckButton {
        DeckButton(title: "마이크 끄기/켜기", icon: .symbol("mic.slash.fill"), style: ButtonStyle(colorIndex: 7),
                   action: .appleScript(source: micToggleScript))
    }

    /// macOS 15 창 배치 단축키(fn + control + 방향, F, C)
    public static func windowTileButtons() -> [DeckItem] {
        [
            .button(DeckButton(title: "왼쪽 절반", icon: .symbol("rectangle.lefthalf.filled"), style: ButtonStyle(colorIndex: 2),
                               action: .hotkey(Hotkey(key: "left", modifiers: [.control, .fn])))),
            .button(DeckButton(title: "오른쪽 절반", icon: .symbol("rectangle.righthalf.filled"), style: ButtonStyle(colorIndex: 2),
                               action: .hotkey(Hotkey(key: "right", modifiers: [.control, .fn])))),
            .button(DeckButton(title: "화면 채우기", icon: .symbol("rectangle.inset.filled"), style: ButtonStyle(colorIndex: 2),
                               action: .hotkey(Hotkey(key: "f", modifiers: [.control, .fn])))),
            .button(DeckButton(title: "가운데", icon: .symbol("rectangle.center.inset.filled"), style: ButtonStyle(colorIndex: 2),
                               action: .hotkey(Hotkey(key: "c", modifiers: [.control, .fn])))),
        ]
    }

    private static func meetKey(_ title: String, _ symbol: String, _ color: Int, _ key: String,
                                _ mods: [KeyModifier], _ app: String) -> DeckItem {
        .button(DeckButton(title: title, icon: .symbol(symbol), style: ButtonStyle(colorIndex: color),
                           action: .hotkey(Hotkey(key: key, modifiers: mods,
                                                  target: ActionTarget(bundleId: app, returnToPrevious: true)))))
    }

    /// 회의 페이지: 회의 앱의 마이크, 카메라 단축키(앱을 앞으로 불러와 보낸 뒤 원래 앱으로 복귀)
    public static func meetingPage() -> Page {
        Page(name: "회의", symbol: "video", items: [
            .button(micToggleButton()),
            meetKey("Zoom 마이크", "mic.fill", 2, "a", [.cmd, .shift], "us.zoom.xos"),
            meetKey("Zoom 카메라", "video.fill", 2, "v", [.cmd, .shift], "us.zoom.xos"),
            meetKey("Teams 마이크", "mic.fill", 1, "m", [.cmd, .shift], "com.microsoft.teams2"),
            meetKey("Teams 카메라", "video.fill", 1, "o", [.cmd, .shift], "com.microsoft.teams2"),
            meetKey("Meet 마이크", "mic.fill", 4, "d", [.cmd], ActionTarget.defaultBrowser),
            meetKey("Meet 카메라", "video.fill", 4, "e", [.cmd], ActionTarget.defaultBrowser),
            .button(DeckButton(title: "화면 녹화·캡처 도구", icon: .symbol("record.circle"), style: ButtonStyle(colorIndex: 7),
                               action: .system(.screenshot))),
        ])
    }

    /// 매크로 페이지: 여러 동작을 이어서 실행하는 예시
    public static func macroPage() -> Page {
        Page(name: "매크로", symbol: "square.stack.3d.up", items: [
            .button(DeckButton(title: "업무 시작", icon: .symbol("sunrise.fill"), style: ButtonStyle(colorIndex: 6),
                               action: .sequence([
                                   SequenceStep(action: .appOpen(bundleId: "com.apple.iCal")),
                                   SequenceStep(action: .appOpen(bundleId: ActionTarget.defaultBrowser), delayMs: 500),
                                   SequenceStep(action: .volume(.set(value: 30)), delayMs: 200),
                               ]))),
            .button(DeckButton(title: "회의 준비", icon: .symbol("person.2.wave.2.fill"), style: ButtonStyle(colorIndex: 2),
                               action: .sequence([
                                   SequenceStep(action: .volume(.set(value: 50))),
                                   SequenceStep(action: .appOpen(bundleId: "com.apple.iCal"), delayMs: 200),
                               ]))),
            .button(DeckButton(title: "자리 비움", icon: .symbol("figure.walk.departure"), style: ButtonStyle(colorIndex: 9),
                               action: .sequence([
                                   SequenceStep(action: .appleScript(source: "set volume input volume 0")),
                                   SequenceStep(action: .system(.lockScreen), delayMs: 300),
                               ]))),
            .button(DeckButton(title: "화면 정리", icon: .symbol("macwindow.on.rectangle"), style: ButtonStyle(colorIndex: 3),
                               action: .system(.showDesktop))),
            .button(DeckButton(title: "집중 음악", icon: .symbol("headphones"), style: ButtonStyle(colorIndex: 8),
                               action: .sequence([
                                   SequenceStep(action: .appOpen(bundleId: "com.apple.Music")),
                                   SequenceStep(action: .media(.playPause), delayMs: 1200),
                               ]))),
        ])
    }

    /// 기본 고정 버튼(화면 아래에 늘 보임)
    public static func defaultPins() -> [DeckButton] {
        [
            DeckButton(title: "재생/일시정지", icon: .symbol("playpause.fill"), style: ButtonStyle(colorIndex: 3),
                       action: .media(.playPause), stateBinding: .playing),
            DeckButton(title: "음소거", icon: .symbol("speaker.slash.fill"), style: ButtonStyle(colorIndex: 7),
                       action: .volume(.toggleMute), stateBinding: .muted),
            DeckButton(title: "볼륨 낮추기", icon: .symbol("speaker.wave.1.fill"), style: ButtonStyle(colorIndex: 0),
                       action: .volume(.down(step: 6))),
            DeckButton(title: "볼륨 높이기", icon: .symbol("speaker.wave.3.fill"), style: ButtonStyle(colorIndex: 0),
                       action: .volume(.up(step: 6))),
            micToggleButton(),
            DeckButton(title: "스크린샷", icon: .symbol("camera.viewfinder"), style: ButtonStyle(colorIndex: 2),
                       action: .system(.screenshot)),
        ]
    }


    /// 예시 프로필(앞에 있는 맥 앱에 맞춰 자동 전환)
    public static func exampleProfiles() -> [Profile] {
        [browserProfile(), developerProfile(), officeProfile(), messengerProfile()]
    }

    public static let browserBundleIds = [
        "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "company.thebrowser.Browser",
        "com.naver.Whale", "org.mozilla.firefox", "com.brave.Browser", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.google.Chrome.canary", "com.apple.SafariTechnologyPreview",
    ]

    // MARK: AI 페이지

    /// 선택한 글자를 복사(⌘C)한 뒤, 그 내용을 넣은 주소를 기본 브라우저로 엽니다.
    /// 글자를 주소에 넣을 때는 맥 기본 도구(perl)로 퍼센트 인코딩합니다.
    static func askWithSelection(url: String, prefix: String = "") -> Action {
        let shell = """
        t=$(/usr/bin/pbpaste); [ -z "$t" ] && exit 0
        q=$(printf '%s%s' '\(prefix)' "$t" | /usr/bin/perl -0777 -pe 's/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord($1))/seg')
        /usr/bin/open "\(url)$q"
        """
        return .sequence([
            SequenceStep(action: .hotkey(Hotkey(key: "c", modifiers: [.cmd]))),
            SequenceStep(action: .shell(command: shell, timeoutSec: 10), delayMs: 300),
        ])
    }

    private static func web(_ title: String, _ symbol: String, _ color: Int, _ url: String) -> DeckItem {
        .button(DeckButton(title: title, icon: .symbol(symbol), style: ButtonStyle(colorIndex: color), action: .openURL(url)))
    }

    /// AI 페이지: AI 서비스 열기, 선택한 글자를 AI에 묻기, 요약, 번역
    public static func aiPage() -> Page {
        Page(name: "AI", symbol: "sparkles", items: [
            web("ChatGPT", "bubble.left.and.text.bubble.right.fill", 3, "https://chatgpt.com/"),
            web("Claude", "sparkles", 6, "https://claude.ai/new"),
            web("Gemini", "wand.and.stars", 2, "https://gemini.google.com/app"),
            web("Perplexity", "magnifyingglass.circle.fill", 1, "https://www.perplexity.ai/"),
            .button(DeckButton(title: "선택 글자 ChatGPT에 묻기", icon: .symbol("text.bubble.fill"),
                               style: ButtonStyle(colorIndex: 3),
                               action: askWithSelection(url: "https://chatgpt.com/?q="))),
            .button(DeckButton(title: "선택 글자 요약", icon: .symbol("text.append"),
                               style: ButtonStyle(colorIndex: 6),
                               action: askWithSelection(url: "https://claude.ai/new?q=",
                                                        prefix: "다음 내용을 한국어로 세 줄로 요약해 주세요: "))),
            .button(DeckButton(title: "선택 글자 한국어로 번역", icon: .symbol("character.bubble.fill"),
                               style: ButtonStyle(colorIndex: 4),
                               action: askWithSelection(url: "https://translate.google.com/?sl=auto&tl=ko&op=translate&text="))),
            .button(DeckButton(title: "선택 글자 영어로 번역", icon: .symbol("globe"),
                               style: ButtonStyle(colorIndex: 2),
                               action: askWithSelection(url: "https://translate.google.com/?sl=auto&tl=en&op=translate&text="))),
            .button(DeckButton(title: "이모지와 기호", icon: .symbol("face.smiling"),
                               style: ButtonStyle(colorIndex: 5),
                               action: .hotkey(Hotkey(key: "space", modifiers: [.control, .cmd])))),
        ])
    }

    private static func key(_ title: String, _ symbol: String, _ color: Int, _ k: String,
                            _ mods: [KeyModifier]) -> DeckItem {
        .button(DeckButton(title: title, icon: .symbol(symbol), style: ButtonStyle(colorIndex: color),
                           action: .hotkey(Hotkey(key: k, modifiers: mods))))
    }

    /// 예시 프로필: 브라우저가 앞에 오면 자동 전환(지금 앞에 있는 앱에 단축키 전송)
    static func browserProfile() -> Profile {
        let tabs = Page(name: "탭", symbol: "globe", items: [
            key("새 탭", "plus.square.on.square", 2, "t", [.cmd]),
            key("탭 닫기", "xmark.square", 7, "w", [.cmd]),
            key("닫은 탭 열기", "arrow.uturn.backward.square", 1, "t", [.cmd, .shift]),
            key("새로고침", "arrow.clockwise", 0, "r", [.cmd]),
            key("이전 탭", "chevron.left.square", 1, "[", [.cmd, .shift]),
            key("다음 탭", "chevron.right.square", 1, "]", [.cmd, .shift]),
            key("뒤로", "arrow.backward", 0, "[", [.cmd]),
            key("앞으로", "arrow.forward", 0, "]", [.cmd]),
            key("주소창", "magnifyingglass", 3, "l", [.cmd]),
            key("확대", "plus.magnifyingglass", 0, "=", [.cmd]),
            key("축소", "minus.magnifyingglass", 0, "-", [.cmd]),
            key("전체 화면", "arrow.up.left.and.arrow.down.right", 9, "f", [.cmd, .control])
        ])
        return Profile(name: "브라우저", bundleIds: browserBundleIds, pages: [tabs])
    }

    /// 예시 프로필: 오피스 문서 앱이 앞에 오면 자동 전환
    static func officeProfile() -> Profile {
        let doc = Page(name: "문서", symbol: "doc.text", items: [
            key("저장", "square.and.arrow.down", 3, "s", [.cmd]),
            key("실행 취소", "arrow.uturn.backward", 0, "z", [.cmd]),
            key("다시 실행", "arrow.uturn.forward", 0, "z", [.cmd, .shift]),
            key("복사", "doc.on.doc", 1, "c", [.cmd]),
            key("붙여넣기", "doc.on.clipboard", 1, "v", [.cmd]),
            key("찾기", "magnifyingglass", 2, "f", [.cmd]),
            key("굵게", "bold", 0, "b", [.cmd]),
            key("기울임", "italic", 0, "i", [.cmd]),
            key("밑줄", "underline", 0, "u", [.cmd]),
            key("새 문서", "doc.badge.plus", 2, "n", [.cmd]),
            key("인쇄", "printer", 9, "p", [.cmd]),
            key("창 닫기", "xmark.square", 7, "w", [.cmd]),
        ])
        return Profile(name: "오피스",
                       bundleIds: ["com.microsoft.Excel", "com.microsoft.Word", "com.microsoft.Powerpoint",
                                   "com.microsoft.Outlook", "com.apple.iWork.Keynote", "com.apple.iWork.Pages",
                                   "com.apple.iWork.Numbers"],
                       pages: [doc])
    }

    /// 예시 프로필: 메신저가 앞에 오면 자동 전환
    static func messengerProfile() -> Profile {
        let chat = Page(name: "메신저", symbol: "bubble.left.and.bubble.right", items: [
            key("찾기", "magnifyingglass", 2, "f", [.cmd]),
            key("복사", "doc.on.doc", 1, "c", [.cmd]),
            key("붙여넣기", "doc.on.clipboard", 1, "v", [.cmd]),
            key("이모지", "face.smiling", 5, "space", [.control, .cmd]),
            .button(DeckButton(title: "스크린샷", icon: .symbol("camera.viewfinder"),
                               style: ButtonStyle(colorIndex: 1), action: .system(.screenshot))),
            key("창 닫기", "xmark.square", 7, "w", [.cmd]),
        ])
        return Profile(name: "메신저",
                       bundleIds: ["com.kakao.KakaoTalkMac", "com.tinyspeck.slackmacgap", "com.microsoft.teams2",
                                   "com.hnc.Discord", "com.apple.MobileSMS", "ru.keepcoder.Telegram"],
                       pages: [chat])
    }

    /// 예시 프로필: 코드 편집기가 앞에 오면 자동 전환
    static func developerProfile() -> Profile {
        let edit = Page(name: "편집", symbol: "chevron.left.forwardslash.chevron.right", items: [
            key("저장", "square.and.arrow.down", 3, "s", [.cmd]),
            key("실행 취소", "arrow.uturn.backward", 0, "z", [.cmd]),
            key("다시 실행", "arrow.uturn.forward", 0, "z", [.cmd, .shift]),
            key("찾기", "magnifyingglass", 1, "f", [.cmd]),
            key("전체에서 찾기", "doc.text.magnifyingglass", 1, "f", [.cmd, .shift]),
            key("주석", "number", 9, "/", [.cmd]),
            key("파일 열기", "doc.badge.plus", 2, "p", [.cmd]),
            key("명령 팔레트", "command", 2, "p", [.cmd, .shift]),
            .button(DeckButton(title: "터미널", icon: .appIcon(bundleId: "com.apple.Terminal"),
                               style: ButtonStyle(colorIndex: 11), action: .appOpen(bundleId: "com.apple.Terminal")))
        ])
        return Profile(name: "개발",
                       bundleIds: ["com.microsoft.VSCode", "com.apple.dt.Xcode", "com.todesktop.230313mzl4w4u92",
                                   "com.jetbrains.intellij"],
                       pages: [edit])
    }
}
