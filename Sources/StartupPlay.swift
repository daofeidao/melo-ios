import Foundation
import SwiftUI

/// 打开 App 时自动播放。
///
/// 只在**冷启动**（进程从无到有）后的第一次进界面触发；从后台切回来不会重播。
///
/// 起播一律 `openPlayer: false` —— 不推全屏播放页。
/// 一进 App 就渲染播放页（模糊大图 + 封面）会明显拖慢启动，用户也不需要。
enum StartupPlay {
    struct Config: Codable, Equatable {
        var enabled: Bool = false
        var kind: Kind = .favorites
        /// 指定歌单：PlaylistStore 的 UUID 或名字；指定专辑：browseId 或专辑名
        var targetId: String = ""
        /// 仅用于界面显示
        var title: String = ""

        enum Kind: String, Codable, CaseIterable {
            case favorites          // 我的收藏（全部）
            case recent             // 最近播放（全部）
            case savedAlbums        // 收藏的专辑（第一张）
            case savedPlaylists     // 收藏的歌单（第一个）
            case importedPlaylist   // 指定歌单（App 里导入的）
            case album              // 指定专辑（名字或 browseId）

            var label: String {
                switch self {
                case .favorites: return "我的收藏"
                case .recent: return "最近播放"
                case .savedAlbums: return "收藏的专辑"
                case .savedPlaylists: return "收藏的歌单"
                case .importedPlaylist: return "指定歌单"
                case .album: return "指定专辑"
                }
            }

            /// 需要再选一个具体对象吗
            var needsTarget: Bool {
                self == .importedPlaylist || self == .album
            }
        }
    }

    private static let key = "melo.startupPlay"
    /// 本次进程是否已经尝试过，保证一个进程只触发一次
    private static var firedThisLaunch = false

    static func load() -> Config {
        guard let data = UserDefaults.standard.data(forKey: key),
              let cfg = try? JSONDecoder().decode(Config.self, from: data) else {
            return Config()
        }
        return cfg
    }

    static func save(_ cfg: Config) {
        if let data = try? JSONEncoder().encode(cfg) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// App 界面就绪后调用（RootView 的 .task）
    @MainActor
    static func fireIfNeeded() {
        guard !firedThisLaunch else { return }
        firedThisLaunch = true

        let cfg = load()
        guard cfg.enabled else { return }

        switch cfg.kind {
        case .favorites:
            let tracks = Library.shared.favorites
            guard !tracks.isEmpty else {
                Diagnostics.mark("startupPlay: favorites empty")
                return
            }
            PlayerEngine.shared.play(tracks: tracks, startAt: 0, openPlayer: false)
            Diagnostics.mark("startupPlay: favorites \(tracks.count) 首")

        case .recent:
            let tracks = Library.shared.recent
            guard !tracks.isEmpty else {
                Diagnostics.mark("startupPlay: recent empty")
                return
            }
            PlayerEngine.shared.play(tracks: tracks, startAt: 0, openPlayer: false)
            Diagnostics.mark("startupPlay: recent \(tracks.count) 首")

        case .savedAlbums:
            let album = Library.shared.savedCollections.first {
                $0.browseId.lowercased().contains("album")
            }
            guard let album else {
                Diagnostics.mark("startupPlay: no saved album")
                return
            }
            MeloRouter.shared.openAlbum(browseId: album.browseId, title: album.title)
            Diagnostics.mark("startupPlay: saved album \(album.title)")

        case .savedPlaylists:
            let pl = Library.shared.savedCollections.first {
                !$0.browseId.lowercased().contains("album")
            }
            guard let pl else {
                Diagnostics.mark("startupPlay: no saved playlist")
                return
            }
            MeloRouter.shared.openAlbum(browseId: pl.browseId, title: pl.title)
            Diagnostics.mark("startupPlay: saved playlist \(pl.title)")

        case .importedPlaylist:
            guard !cfg.targetId.isEmpty else { return }
            guard let pl = PlaylistStore.shared.playlists.first(where: { $0.id.uuidString == cfg.targetId })
                    ?? PlaylistStore.shared.playlists.first(where: { $0.name == cfg.targetId }) else {
                Diagnostics.mark("startupPlay: playlist not found \(cfg.targetId)")
                return
            }
            guard !pl.tracks.isEmpty else { return }
            PlayerEngine.shared.play(tracks: pl.tracks, startAt: 0, openPlayer: false)
            Diagnostics.mark("startupPlay: playlist \(pl.name)")

        case .album:
            guard !cfg.targetId.isEmpty else { return }
            if MeloRouter.looksLikeBrowseId(cfg.targetId) {
                MeloRouter.shared.openAlbum(browseId: cfg.targetId, title: cfg.title)
            } else {
                MeloRouter.shared.openAlbum(byTitle: cfg.targetId)
            }
            Diagnostics.mark("startupPlay: album \(cfg.targetId)")
        }
    }
}
