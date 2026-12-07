import Foundation

/// 처음 실행할 때 만드는 기본 설정(미디어, 앱, 시스템 페이지)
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
            .button(DeckButton(title: "음소거", icon: .symbol("speaker.slash.fill"),
                               style: ButtonStyle(colorIndex: 7), action: .volume(.toggleMute),
                               stateBinding: .muted)),
            .button(DeckButton(title: "볼륨 낮추기", icon: .symbol("speaker.wave.1.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.down(step: 6)))),
            .button(DeckButton(title: "볼륨 높이기", icon: .symbol("speaker.wave.3.fill"),
                               style: ButtonStyle(colorIndex: 0), action: .volume(.up(step: 6)))),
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
        return DeckConfig(profiles: [profile], defaultProfileId: profile.id)
    }
}
