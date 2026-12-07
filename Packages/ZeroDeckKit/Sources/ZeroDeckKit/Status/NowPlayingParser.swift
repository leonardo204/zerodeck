import Foundation

/// Music, Spotify가 보내는 재생 변경 분산 알림 해석(설계서 7절)
public enum NowPlayingParser {
    public static let musicNotification = "com.apple.Music.playerInfo"
    public static let spotifyNotification = "com.spotify.client.PlaybackStateChanged"

    public enum Source: String, Sendable {
        case music = "Music"
        case spotify = "Spotify"

        public var bundleId: String {
            switch self {
            case .music: "com.apple.Music"
            case .spotify: "com.spotify.client"
            }
        }
    }

    /// 알림 내용 → 재생 정보. 정지(Stopped)이거나 곡 이름이 없으면 nil
    public static func parse(source: Source, userInfo: [AnyHashable: Any]) -> NowPlayingPayload? {
        let state = (userInfo["Player State"] as? String) ?? ""
        guard state != "Stopped", let title = userInfo["Name"] as? String, !title.isEmpty else { return nil }
        return NowPlayingPayload(source: source.rawValue,
                                 title: title,
                                 artist: (userInfo["Artist"] as? String) ?? "",
                                 album: userInfo["Album"] as? String,
                                 isPlaying: state == "Playing")
    }
}
