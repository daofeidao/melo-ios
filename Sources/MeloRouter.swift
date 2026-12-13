import SwiftUI
import Combine

/// 跨 Tab 的「外部请求」总线：快捷指令 / Siri / URL Scheme 都往这里投递，
/// RootView 统一消费（切 Tab、弹专辑、预填搜索）。
///
/// 为什么不用 Router/NavigationPath：这个 App 的 Search / Library 用的是
/// `NavigationLink(destination:)` 的旧式栈，没有可写入的 path，
/// 从外部 push 不进去。所以专辑走 sheet 呈现，搜索走「切 Tab + 预填关键词」。
final class MeloRouter: ObservableObject {
    static let shared = MeloRouter()

    /// 要打开的专辑（browseId + 标题兜底），RootView 用 sheet 呈现
    struct CollectionTarget: Identifiable {
        let id = UUID()
        let browseId: String
        let title: String
    }

    /// 待处理的请求；被消费后立刻清空，避免重复触发
    @Published var pendingCollection: CollectionTarget?
    @Published var pendingSearch: String?
    @Published var requestedTab: Int?

    private init() {}

    /// 切到某个 Tab（0 现在就听 / 1 排行榜 / 2 资料库 / 3 搜索）
    func openTab(_ index: Int) {
        requestedTab = index
    }

    func openSearch(_ query: String) {
        requestedTab = 3
        pendingSearch = query
    }

    func openAlbum(browseId: String, title: String) {
        pendingCollection = CollectionTarget(browseId: browseId, title: title)
    }

    func consumeTab() -> Int? {
        defer { requestedTab = nil }
        return requestedTab
    }

    func consumeSearch() -> String? {
        defer { pendingSearch = nil }
        return pendingSearch
    }

    func consumeCollection() -> CollectionTarget? {
        defer { pendingCollection = nil }
        return pendingCollection
    }

    /// 判断这串是 browseId 还是用户随手写的专辑名
    ///
    /// 真 browseId 的形态：
    ///   · YouTube Music 专辑 `MPREb_xxx`，频道 `UCxxx`，歌单 `VL...`
    ///   · 国内源 `netease:album:123` / `qq:album:abc`
    static func looksLikeBrowseId(_ s: String) -> Bool {
        if s.contains(":") { return true }               // 国内源前缀式
        let upper = s.uppercased()
        // MPREb_ / MPRE / VL / UC / RD / OL 这些开头基本可以确定是 ID
        for p in ["MPRE", "VL", "UC", "RD", "OL", "PL"] where upper.hasPrefix(p) {
            return true
        }
        // 纯 ASCII 且长度较长、无空格 → 大概率是 ID（中文名、带空格的一律当标题）
        if s.count >= 12, s.rangeOfCharacter(from: .whitespaces) == nil,
           s.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return true
        }
        return false
    }

    /// 按专辑名搜索并打开第一个专辑结果
    func openAlbum(byTitle title: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let results = try await InnerTube.shared.search(query: title)
                let album = results.collections.first { $0.browseId.lowercased().contains("album") }
                    ?? results.collections.first
                guard let found = album else {
                    Diagnostics.mark("deep link album not found: \(title)")
                    return
                }
                await MainActor.run {
                    self.openAlbum(browseId: found.browseId, title: found.title)
                }
            } catch {
                Diagnostics.mark("deep link album search failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - 深链（melo://）

    /// 和 Apple Music 的 `music://` 同一套路：URL 进 App，内部路由决定去哪一页。
    ///
    /// 支持两种写法，都会认：
    ///   melo://album/<browseId>        或  melo://album?id=<browseId>
    ///   melo://playlist/<uuid>         或  melo://playlist?id=<uuid>
    ///   melo://search?q=<关键词>       或  melo://search/<关键词>
    @discardableResult
    func handle(url: URL) -> Bool {
        guard url.scheme?.lowercased() == "melo" else { return false }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = (url.host ?? "").lowercased()
        let item = comps?.queryItems?.first { $0.name == "id" }?.value
        // 路径式：melo://album/MPREb_xxx
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        switch host {
        case "album":
            let raw = (item ?? path).trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { return false }
            let titleHint = comps?.queryItems?.first { $0.name == "title" }?.value
            if Self.looksLikeBrowseId(raw) {
                openAlbum(browseId: raw, title: titleHint ?? "专辑")
            } else {
                // 填的是专辑名（比如「太阳之子」）：先搜，取第一个专辑结果再打开。
                // 之前直接把名字当 browseId 去拉，永远拉不到东西 —— 表现就是
                // 「App 打开了，但专辑页是空的」。
                openAlbum(byTitle: raw)
            }
            return true

        case "playlist":
            let id = (item ?? path).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return false }
            openTab(0)
            if let pl = PlaylistStore.shared.playlists.first(where: { $0.id.uuidString == id })
                ?? PlaylistStore.shared.playlists.first(where: { $0.name == id }) {
                PlayerEngine.shared.play(tracks: pl.tracks, startAt: 0)
            }
            return true

        case "search":
            let q = comps?.queryItems?.first { $0.name == "q" }?.value ?? path
            guard !q.isEmpty else { return false }
            openSearch(q.removingPercentEncoding ?? q)
            return true

        default:
            return false
        }
    }
}
