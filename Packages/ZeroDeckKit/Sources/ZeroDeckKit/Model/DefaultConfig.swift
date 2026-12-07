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
            .button(DeckButton(title: "새 탭", icon: .symbol("plus.square.on.square"),
                               style: ButtonStyle(colorIndex: 1),
                               action: .hotkey(Hotkey(key: "t", modifiers: [.cmd],
                                                      target: ActionTarget(bundleId: "com.apple.Safari")))))
        ])
        let system = Page(name: "시스템", symbol: "gearshape", items: [
            .button(DeckButton(title: "음소거", icon: .symbol("speaker.slash.fill"),
                               style: ButtonStyle(colorIndex: 7), action: .volume(.toggleMute),
                               stateBinding: .muted)),
            .button(DeckButton(title: "볼륨 낮추기", icon: .symbol("speaker.wave.1.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.down(step: 6)))),
            .button(DeckButton(title: "볼륨 높이기", icon: .symbol("speaker.wave.3.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.up(step: 6)))),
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
                                   action: .hotkey(Hotkey(key: "m", modifiers: [.cmd]))))
            ]))
        ])
        let profile = Profile(name: "기본", pages: [media, apps, system])
        return DeckConfig(profiles: [profile, browserProfile(), developerProfile()], defaultProfileId: profile.id)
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
        return Profile(name: "브라우저",
                       bundleIds: ["com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac",
                                   "company.thebrowser.Browser", "com.naver.Whale"],
                       pages: [tabs])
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
