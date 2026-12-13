import Foundation
import AppIntents

// MARK: - 快捷指令 / Siri 动作
//
// 三个动作对应设置里能做的事：
//   1. 播放歌单 —— 已经在 App 内导入的歌单（PlaylistStore），直接起播
//   2. 打开专辑 —— 按 browseId 打开专辑详情页
//   3. 搜索 —— 打开搜索页并预填关键词
//
// 播放走 PlayerEngine 单例（App 已启动，openAppWhenRun = true 保证这点）；
// 打开专辑 / 搜索没法从外部 push 进旧式 NavigationView 栈，
// 所以投给 MeloRouter，由 RootView 切 Tab 或弹 sheet。
//
// 全部标 iOS 16+：AppIntents 框架 16.0 才有。iOS 15 设备不会看到这些动作。

@available(iOS 16.0, *)
struct MeloPlaylistEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "歌单"
    static var defaultQuery = MeloPlaylistQuery()

    /// 用 PlaylistStore 里那个 UUID 字符串，保证唯一
    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
    }

    private enum CodingKeys: String, CodingKey { case id, name }
}

@available(iOS 16.0, *)
struct MeloPlaylistQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [MeloPlaylistEntity] {
        PlaylistStore.shared.playlists
            .filter { identifiers.contains($0.id.uuidString) }
            .map { MeloPlaylistEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func suggestedEntities() async throws -> [MeloPlaylistEntity] {
        PlaylistStore.shared.playlists.map { MeloPlaylistEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func defaultResult() async -> MeloPlaylistEntity? {
        PlaylistStore.shared.playlists.first.map {
            MeloPlaylistEntity(id: $0.id.uuidString, name: $0.name)
        }
    }
}

// MARK: - 动作 1：播放歌单

@available(iOS 16.0, *)
struct MeloPlayPlaylistIntent: AppIntent {
    static var title: LocalizedStringResource = "播放歌单"
    static var description = IntentDescription("在 Melo 里播放一个已导入的歌单。")
    /// 播放必须前台（要持有音频会话、更新正在播放信息）
    static var openAppWhenRun: Bool = true

    @Parameter(title: "歌单")
    var playlist: MeloPlaylistEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let item = PlaylistStore.shared.playlists.first(where: { $0.id.uuidString == playlist.id })
                ?? PlaylistStore.shared.playlists.first(where: { $0.name == playlist.name }) else {
            throw $playlist.needsValueError("没找到这个歌单，先在 App 里导入它")
        }
        guard !item.tracks.isEmpty else {
            return .result(dialog: "「\(item.name)」里还没有可播放的曲子")
        }
        MeloRouter.shared.openTab(0)
        PlayerEngine.shared.play(tracks: item.tracks, startAt: 0)
        return .result(dialog: "正在播放「\(item.name)」")
    }
}

// MARK: - 动作 2：打开专辑

@available(iOS 16.0, *)
struct MeloOpenAlbumIntent: AppIntent {
    static var title: LocalizedStringResource = "打开专辑"
    static var description = IntentDescription("按 Apple Music / YouTube Music 的专辑地址（browseId）打开专辑页面。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "专辑 browseId", description: "形如 MPREb_xxx，或国内源 netease:album:123")
    var browseId: String

    @Parameter(title: "标题", description: "可选，用于加载时先显示标题")
    var title: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let id = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw $browseId.needsValueError("专辑地址不能为空")
        }
        MeloRouter.shared.openAlbum(browseId: id, title: title ?? "专辑")
        return .result(dialog: "正在打开专辑")
    }
}

// MARK: - 动作 3：搜索

@available(iOS 16.0, *)
struct MeloSearchIntent: AppIntent {
    static var title: LocalizedStringResource = "搜索"
    static var description = IntentDescription("打开 Melo 的搜索页并填入关键词。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "关键词")
    var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            throw $query.needsValueError("关键词不能为空")
        }
        MeloRouter.shared.openSearch(q)
        return .result(dialog: "正在搜索「\(q)」")
    }
}

// MARK: - 让这些动作出现在快捷指令的「App」分组里，且支持 Siri 短语

@available(iOS 16.0, *)
struct MeloAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MeloPlayPlaylistIntent(),
            phrases: [
                "用 \(.applicationName) 播放歌单",
                "在 \(.applicationName) 播放我的歌单"
            ],
            shortTitle: "播放歌单",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: MeloOpenAlbumIntent(),
            phrases: [
                "用 \(.applicationName) 打开专辑",
                "在 \(.applicationName) 打开专辑"
            ],
            shortTitle: "打开专辑",
            systemImageName: "square.stack"
        )
        AppShortcut(
            intent: MeloSearchIntent(),
            phrases: [
                "用 \(.applicationName) 搜索",
                "在 \(.applicationName) 里搜"
            ],
            shortTitle: "搜索",
            systemImageName: "magnifyingglass"
        )
    }
}
