import Foundation
import SwiftUI
import Network
import CoreImage.CIFilterBuiltins
import AVFoundation
import UIKit

/// 跨设备同步的传输格式。
///
/// 这里刻意不再直接编码 iOS 自己的 `Track` / `ImportedPlaylist`：
/// 两端的属性名并不一样（iOS `sourceID`、安卓 `sourceId`；iOS `savedCollections`、
/// 安卓 `collections`），直接 Codable 会让对方解出一堆空数组。
/// 这个文件里的 Wire 结构就是两端共用的 JSON 契约，字段名与安卓 `SyncData` 对齐。
struct SyncTrack: Codable {
    var id: String
    var title: String
    var artist: String
    var album: String?
    var duration: Int
    var artwork: String?
    var source: String?
    var sourceId: String?
    var isVip: Bool
    var videoId: String
    var isUnavailable: Bool
    var strictSource: Bool

    init(_ track: Track) {
        id = track.id
        title = track.title
        artist = track.artist
        album = track.album
        duration = track.duration
        artwork = track.artwork
        source = track.source
        sourceId = track.sourceID
        isVip = track.isVip
        videoId = track.videoId
        isUnavailable = track.isUnavailable
        strictSource = track.strictSource
    }

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, duration, artwork, source
        case sourceId
        case sourceID
        case isVip, videoId, isUnavailable, strictSource
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let videoId = try c.decodeIfPresent(String.self, forKey: .videoId) ?? ""
        let source = try c.decodeIfPresent(String.self, forKey: .source)
        let sourceId = try c.decodeIfPresent(String.self, forKey: .sourceId)
            ?? c.decodeIfPresent(String.self, forKey: .sourceID)
        self.videoId = videoId
        self.source = source
        self.sourceId = sourceId
        // 老 iOS 版本没有显式 id，按 Track.id 的同一规则补出来
        id = try c.decodeIfPresent(String.self, forKey: .id)
            ?? (videoId.isEmpty ? "\(source ?? ""):\(sourceId ?? "")" : videoId)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        album = try c.decodeIfPresent(String.self, forKey: .album)
        duration = try c.decodeIfPresent(Int.self, forKey: .duration) ?? 0
        artwork = try c.decodeIfPresent(String.self, forKey: .artwork)
        isVip = try c.decodeIfPresent(Bool.self, forKey: .isVip) ?? false
        isUnavailable = try c.decodeIfPresent(Bool.self, forKey: .isUnavailable) ?? false
        strictSource = try c.decodeIfPresent(Bool.self, forKey: .strictSource) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(artist, forKey: .artist)
        try c.encodeIfPresent(album, forKey: .album)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(artwork, forKey: .artwork)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(sourceId, forKey: .sourceId)
        try c.encode(isVip, forKey: .isVip)
        try c.encode(videoId, forKey: .videoId)
        try c.encode(isUnavailable, forKey: .isUnavailable)
        try c.encode(strictSource, forKey: .strictSource)
    }

    var track: Track {
        Track(
            videoId: videoId,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artwork: artwork,
            source: source,
            sourceID: sourceId,
            isVip: isVip,
            isUnavailable: isUnavailable,
            strictSource: strictSource
        )
    }
}

struct SyncCollection: Codable {
    var browseId: String
    var title: String
    var subtitle: String
    var artwork: String?
    var isRound: Bool

    enum CodingKeys: String, CodingKey {
        case browseId, title, subtitle, artwork, isRound
    }

    init(_ collection: MediaCollection) {
        browseId = collection.browseId
        title = collection.title
        subtitle = collection.subtitle
        artwork = collection.artwork
        isRound = collection.isRound
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        browseId = try c.decodeIfPresent(String.self, forKey: .browseId) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        artwork = try c.decodeIfPresent(String.self, forKey: .artwork)
        isRound = try c.decodeIfPresent(Bool.self, forKey: .isRound) ?? false
    }

    var collection: MediaCollection {
        MediaCollection(browseId: browseId, title: title, subtitle: subtitle, artwork: artwork, isRound: isRound)
    }
}

struct SyncPlaylist: Codable {
    var id: String
    var name: String
    var platform: String
    var cover: String?
    var totalCount: Int
    var sourceId: String
    var tracks: [SyncTrack]

    init(_ playlist: ImportedPlaylist) {
        id = playlist.id.uuidString
        name = playlist.name
        platform = playlist.platform.rawValue
        cover = playlist.cover
        totalCount = playlist.totalCount
        sourceId = playlist.sourceID
        tracks = playlist.tracks.map(SyncTrack.init)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, platform, cover, totalCount, sourceId, sourceID, tracks, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? PlaylistPlatform.netease.rawValue
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
        totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        sourceId = try c.decodeIfPresent(String.self, forKey: .sourceId)
            ?? c.decodeIfPresent(String.self, forKey: .sourceID)
            ?? ""
        tracks = try c.decodeIfPresent([SyncTrack].self, forKey: .tracks) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(platform, forKey: .platform)
        try c.encodeIfPresent(cover, forKey: .cover)
        try c.encode(totalCount, forKey: .totalCount)
        try c.encode(sourceId, forKey: .sourceId)
        try c.encode(tracks, forKey: .tracks)
    }

    var playlist: ImportedPlaylist? {
        guard let p = PlaylistPlatform(rawValue: platform.lowercased()) else { return nil }
        return ImportedPlaylist(
            id: UUID(uuidString: id) ?? UUID(),
            name: name,
            platform: p,
            cover: cover,
            tracks: tracks.map(\.track),
            totalCount: totalCount > 0 ? totalCount : tracks.count,
            sourceID: sourceId,
            createdAt: Date()
        )
    }
}

struct SyncGenre: Codable {
    var id: String
    var title: String
    var queries: [String]
    var isCustom: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, queries, isCustom
    }

    init(_ group: GenreGroup) {
        id = group.id
        title = group.title
        queries = group.queries
        isCustom = group.isCustom
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        queries = try c.decodeIfPresent([String].self, forKey: .queries) ?? []
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    var genre: GenreGroup {
        GenreGroup(id: id, title: title, queries: queries, isCustom: isCustom)
    }
}

/// 两端共用的同步载荷。
/// 解码时兼容 iOS 4.9.x 及以前的旧字段名，升级后旧二维码也还能用。
struct SyncPayload: Codable {
    var version: Int = 1
    var sender: String = ""
    var favorites: [SyncTrack] = []
    var recent: [SyncTrack] = []
    var collections: [SyncCollection] = []
    var artists: [String] = []
    var playlists: [SyncPlaylist] = []
    var genres: [SyncGenre] = []
    var enabled: [String: Bool] = [:]
    var order: [String] = []

    init() {}

    enum CodingKeys: String, CodingKey {
        case version
        case sender
        case senderName
        case favorites
        case recent
        case collections
        case savedCollections
        case artists
        case likedArtists
        case playlists
        case importedPlaylists
        case genres
        case customGenres
        case enabled
        case order
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        sender = try c.decodeIfPresent(String.self, forKey: .sender)
            ?? c.decodeIfPresent(String.self, forKey: .senderName)
            ?? ""
        favorites = try c.decodeIfPresent([SyncTrack].self, forKey: .favorites) ?? []
        recent = try c.decodeIfPresent([SyncTrack].self, forKey: .recent) ?? []
        collections = try c.decodeIfPresent([SyncCollection].self, forKey: .collections)
            ?? c.decodeIfPresent([SyncCollection].self, forKey: .savedCollections)
            ?? []
        artists = try c.decodeIfPresent([String].self, forKey: .artists)
            ?? c.decodeIfPresent([String].self, forKey: .likedArtists)
            ?? []
        playlists = try c.decodeIfPresent([SyncPlaylist].self, forKey: .playlists)
            ?? c.decodeIfPresent([SyncPlaylist].self, forKey: .importedPlaylists)
            ?? []
        genres = try c.decodeIfPresent([SyncGenre].self, forKey: .genres)
            ?? c.decodeIfPresent([SyncGenre].self, forKey: .customGenres)
            ?? []
        enabled = try c.decodeIfPresent([String: Bool].self, forKey: .enabled) ?? [:]
        order = try c.decodeIfPresent([String].self, forKey: .order) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(sender, forKey: .sender)
        // 空数组不要发。接收端把「字段存在」当成“要覆盖”，
        // 发一个空 favorites 会把对方原有收藏清空。
        if !favorites.isEmpty { try c.encode(favorites, forKey: .favorites) }
        if !recent.isEmpty { try c.encode(recent, forKey: .recent) }
        if !collections.isEmpty { try c.encode(collections, forKey: .collections) }
        if !artists.isEmpty { try c.encode(artists, forKey: .artists) }
        if !playlists.isEmpty { try c.encode(playlists, forKey: .playlists) }
        if !genres.isEmpty { try c.encode(genres, forKey: .genres) }
        if !enabled.isEmpty { try c.encode(enabled, forKey: .enabled) }
        if !order.isEmpty { try c.encode(order, forKey: .order) }
    }
}

/// 大屏（iPad / Mac）上的接收端：
/// 起一个局域网 HTTP 服务，把地址与一次性配对码做成二维码，手机扫码后把载荷 POST 过来。
final class PairingServer: ObservableObject {
    static let shared = PairingServer()

    @Published private(set) var running = false
    @Published private(set) var address: String?
    @Published private(set) var token: String = ""
    @Published private(set) var lastMessage: String?
    @Published var shown = false
    /// 待确认的载荷：接收端已有数据、需要用户确认是否覆盖时才非空
    @Published var pendingOverwrite: SyncPayload?
    @Published var confirmRequested = false

    private var listener: NWListener?

    private init() {}

    var payloadURL: String {
        guard let address = address else { return "" }
        return "http://\(address)/sync?t=\(token)"
    }

    /// 启动监听；端口由系统分配，避免和别的 App 抢固定端口
    func start() {
        guard listener == nil else { return }
        token = String(format: "%06d", Int.random(in: 0...999999))
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: .any)
            listener.newConnectionHandler = { [weak self] conn in
                self?.handle(conn)
            }
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.running = true
                        if let port = listener.port?.rawValue {
                            self?.address = "\(Self.localIPv4() ?? "127.0.0.1"):\(port)"
                        }
                    case .failed, .cancelled:
                        self?.running = false
                    default:
                        break
                    }
                }
            }
            listener.start(queue: .global(qos: .userInitiated))
            self.listener = listener
        } catch {
            lastMessage = "无法启动接收端：\(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
        address = nil
    }

    /// 取本机局域网 IPv4（Wi-Fi 那个），给二维码用
    private static func localIPv4() -> String? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var candidate: String?
        var ptr = first
        while true {
            let ifa = ptr.pointee
            if ifa.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(ifa.ifa_addr, socklen_t(ifa.ifa_addr.pointee.sa_len),
                               &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if name == "en0" || name == "en1" { return ip }
                    if candidate == nil, ip != "127.0.0.1" { candidate = ip }
                }
            }
            guard let next = ifa.ifa_next else { break }
            ptr = next
        }
        return candidate
    }

    // MARK: 连接处理（够用的 HTTP）

    private func handle(_ conn: NWConnection) {
        conn.start(queue: .global(qos: .userInitiated))
        readRequest(conn, buffer: Data())
    }

    private func readRequest(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            var buf = buffer
            if let data = data { buf.append(data) }
            if error != nil { conn.cancel(); return }

            // 头尾分开：空行之后是 body
            if let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(decoding: buf[..<headerEnd.lowerBound], as: UTF8.self)
                let body = buf[headerEnd.upperBound...]
                let contentLength = Self.contentLength(in: headerText)
                if body.count >= contentLength, contentLength > 0 {
                    self.handleRequest(conn, header: headerText, body: Data(body.prefix(contentLength)))
                    return
                }
            }
            if isComplete { conn.cancel(); return }
            self.readRequest(conn, buffer: buf)
        }
    }

    private static func contentLength(in header: String) -> Int {
        for line in header.split(separator: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].lowercased() == "content-length" else { continue }
            return Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    private func handleRequest(_ conn: NWConnection, header: String, body: Data) {
        let firstLine = header.split(separator: "\r\n").first.map(String.init) ?? ""
        let isSync = firstLine.contains("/sync")
        let tokenOK = firstLine.contains("t=\(token)")

        guard isSync, tokenOK else {
            respond(conn, status: "403 Forbidden", json: ["ok": false, "error": "配对码不对"])
            return
        }
        do {
            let payload = try JSONDecoder().decode(SyncPayload.self, from: body)
            // 在接收端主线程真正落地后，把导入结果回给发送端。
            // 以前先回固定成功、再异步导入，发送端永远看不到对方到底收了多少。
            Task { @MainActor in
                let message = self.applyOrConfirmMessage(payload)
                self.respond(conn, status: "200 OK", json: ["ok": true, "message": message])
            }
        } catch {
            respond(conn, status: "400 Bad Request", json: ["ok": false, "message": "decode failed"])
        }
    }

    /// 判断是否会造成覆盖：接收端已有非空数据时，先暂存等用户确认；否则直接应用。
    /// 返回值直接作为 HTTP 响应里的 message，发送端能看到真实导入结果。
    @MainActor
    private func applyOrConfirmMessage(_ payload: SyncPayload) -> String {
        let willOverwrite =
            (!payload.favorites.isEmpty && !Library.shared.favorites.isEmpty) ||
            (!payload.collections.isEmpty && !Library.shared.savedCollections.isEmpty) ||
            (!payload.artists.isEmpty && !Library.shared.likedArtists.isEmpty) ||
            (!payload.playlists.isEmpty && !PlaylistStore.shared.playlists.isEmpty) ||
            (!payload.genres.isEmpty && !CustomGenres.shared.groups.isEmpty)
        if willOverwrite {
            pendingOverwrite = payload
            confirmRequested = true
            let msg = "已收到，请在接收端确认是否覆盖"
            lastMessage = msg
            return msg
        }
        SyncApplier.apply(payload)
        let msg = "已同步：收藏 \(payload.favorites.count) 首 · 歌单 \(payload.playlists.count) 个 · 分类 \(payload.genres.count) 个"
        lastMessage = msg
        return msg
    }

    /// 用户确认覆盖后调用
    @MainActor
    func confirmOverwrite() {
        guard let payload = pendingOverwrite else { return }
        SyncApplier.apply(payload)
        pendingOverwrite = nil
        confirmRequested = false
        lastMessage = "已覆盖：收藏 \(payload.favorites.count) 首 · 歌单 \(payload.playlists.count) 个 · 分类 \(payload.genres.count) 个"
    }

    /// 用户取消覆盖
    @MainActor
    func cancelOverwrite() {
        pendingOverwrite = nil
        confirmRequested = false
        lastMessage = "已取消，未覆盖"
    }

    private func respond(_ conn: NWConnection, status: String, json: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
        var response = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        response += String(decoding: data, as: UTF8.self)
        conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

/// 把收到的载荷落到本地各 store
enum SyncApplier {
    @MainActor
    static func apply(_ payload: SyncPayload) {
        for (id, on) in payload.enabled {
            SourcePrefs.shared.setEnabled(id, on)
        }
        if !payload.order.isEmpty {
            SourcePrefs.shared.setOrder(payload.order)
        }
        if !payload.favorites.isEmpty || !payload.recent.isEmpty || !payload.collections.isEmpty {
            Library.shared.replace(
                favorites: payload.favorites.isEmpty ? Library.shared.favorites : payload.favorites.map(\.track),
                recent: payload.recent.isEmpty ? Library.shared.recent : payload.recent.map(\.track),
                collections: payload.collections.isEmpty
                    ? Library.shared.savedCollections
                    : payload.collections.map(\.collection)
            )
        }
        if !payload.artists.isEmpty {
            Library.shared.replaceLikedArtists(payload.artists)
        }
        if !payload.playlists.isEmpty {
            PlaylistStore.shared.replaceAll(payload.playlists.compactMap(\.playlist))
        }
        if !payload.genres.isEmpty {
            // 安卓的 genres 同时含预置分类和自建分类；预置走 GenreSettings 覆盖，
            // 自建才进 CustomGenres，不能一股脑塞进自建导致「年代 / 中医」重复。
            CustomGenres.shared.replaceAll(payload.genres.filter(\.isCustom).map(\.genre))
            for group in payload.genres where !group.isCustom {
                GenreSettings.shared.update(group.genre)
            }
        }
        Diagnostics.mark("pair sync applied: fav=\(payload.favorites.count) playlists=\(payload.playlists.count) genres=\(payload.genres.count)")
    }
}

/// 把配对地址做成二维码
struct PairingQRCodeView: View {
    let text: String

    var body: some View {
        Group {
            if let image = Self.makeQR(text) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(14)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text("二维码生成失败").foregroundColor(Theme.secondaryLabel)
            }
        }
    }

    static func makeQR(_ text: String) -> UIImage? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// 接收端界面：显示二维码 + 地址 + 结果
struct PairingReceiveView: View {
    @ObservedObject private var server = PairingServer.shared
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            VStack(spacing: 18) {
                Text("在手机上打开 Melo → 设置 → 跨设备同步 → 扫这个码")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.secondaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                PairingQRCodeView(text: server.payloadURL)

                if let address = server.address {
                    Text(address)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(Theme.secondaryLabel)
                    Text("配对码 \(server.token)")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(Theme.secondaryLabel)
                } else {
                    ProgressView().padding(.top, 8)
                }

                if let msg = server.lastMessage {
                    Text(msg)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.accent)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("跨设备同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear { server.start() }
        .alert("覆盖这台设备的设置？", isPresented: Binding(
            get: { server.confirmRequested },
            set: { if !$0 { server.cancelOverwrite() } }
        )) {
            Button("覆盖", role: .destructive) { server.confirmOverwrite() }
            Button("取消", role: .cancel) { server.cancelOverwrite() }
        } message: {
            Text("收到的新数据会覆盖当前设备上的音源设置、收藏、歌单与自建分类。是否继续？")
        }
    }
}

// MARK: - 发送端（手机扫码 → 把设置/收藏推给车机/大屏）

/// 把本机「设置 + 收藏 + 自建分类」打成 SyncPayload（必须在主线程调用）
@MainActor
/// 「同步哪些项目」的可选范围（设置 → 个人）。
/// 默认全开，保证升级后行为和以前一致；用户关掉哪项就不发哪项。
enum SyncScope {
    static let playlistsKey = "melo.sync.playlists"
    static let albumsKey = "melo.sync.albums"
    static let recentKey = "melo.sync.recent"
    static let favoritesKey = "melo.sync.favorites"
    static let artistsKey = "melo.sync.artists"
    static let importedKey = "melo.sync.imported"
    static let genresKey = "melo.sync.genres"

    nonisolated static func enabled(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

func buildSyncPayload() -> SyncPayload {
    var p = SyncPayload()
    p.sender = UIDevice.current.name
    p.enabled = SourcePrefs.shared.enabled
    p.order = SourcePrefs.shared.order

    if SyncScope.enabled(SyncScope.favoritesKey) {
        p.favorites = Library.shared.favorites.map(SyncTrack.init)
    }
    // 收藏的歌单 / 专辑按 browseId 区分：带 "album" 的算专辑，其余算歌单
    let allCollections = Library.shared.savedCollections
    var collections: [MediaCollection] = []
    if SyncScope.enabled(SyncScope.playlistsKey) {
        collections += allCollections.filter { !$0.browseId.lowercased().contains("album") }
    }
    if SyncScope.enabled(SyncScope.albumsKey) {
        collections += allCollections.filter { $0.browseId.lowercased().contains("album") }
    }
    p.collections = collections.map(SyncCollection.init)
    if SyncScope.enabled(SyncScope.recentKey) {
        p.recent = Library.shared.recent.map(SyncTrack.init)
    }
    if SyncScope.enabled(SyncScope.artistsKey) {
        p.artists = Library.shared.likedArtists
    }
    if SyncScope.enabled(SyncScope.importedKey) {
        p.playlists = PlaylistStore.shared.playlists.map(SyncPlaylist.init)
    }
    if SyncScope.enabled(SyncScope.genresKey) {
        // 预置分类 + 自建分类一起发；预置带上用户的改名 / 改词（effective）
        let presets = GenreGroup.presets.map { GenreSettings.shared.effective($0) }
        p.genres = (presets + CustomGenres.shared.groups).map(SyncGenre.init)
    }
    return p
}

struct SyncSendResult {
    let favorites: Int
    let message: String?
}

/// 发送端：把载荷 POST 到接收端地址。urlString 是扫码得到的完整 URL（含 ip:port 与 t=token）。
@MainActor
func sendSyncPayload(to urlString: String, completion: @escaping (Result<SyncSendResult, Error>) -> Void) {
    let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: clean.hasPrefix("http") ? clean : "http://\(clean)"),
          var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
        completion(.failure(NSError(domain: "Pairing", code: -1, userInfo: [NSLocalizedDescriptionKey: "二维码地址无效"])))
        return
    }
    // 确保路径是 /sync（有些码只给了 ip:port，没有 /sync 和 t）
    if comps.path.isEmpty || comps.path == "/" { comps.path = "/sync" }

    do {
        let payload = buildSyncPayload()
        let data = try JSONEncoder().encode(payload)
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        URLSession.shared.dataTask(with: req) { data, resp, err in
            DispatchQueue.main.async {
                if let err = err {
                    completion(.failure(err))
                    return
                }
                let http = resp as? HTTPURLResponse
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let ok = (json?["ok"] as? Bool) ?? (http.map { (200..<300).contains($0.statusCode) } ?? true)
                let message = (json?["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ok {
                    completion(.failure(NSError(
                        domain: "Pairing",
                        code: http?.statusCode ?? -1,
                        userInfo: [NSLocalizedDescriptionKey: message?.isEmpty == false ? message! : "接收端没有导入数据"]
                    )))
                    return
                }
                completion(.success(SyncSendResult(favorites: payload.favorites.count, message: message)))
            }
        }.resume()
    } catch {
        completion(.failure(error))
    }
}

// MARK: - 扫一扫（AVFoundation，无第三方依赖）

/// 相机扫码视图：扫到二维码自动解析并发送，全程无需手动输入。
@MainActor
struct PairingScanView: View {
    @Environment(\.presentationMode) private var presentationMode
    @State private var status: String = "对准车机/大屏上的二维码"
    @State private var lastResult: String? = nil
    @State private var sending = false
    @State private var cameraError: String?

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                ZStack {
                    QRScannerView(
                        onCode: { code in
                            guard lastResult != code else { return }  // 避免重复触发
                            lastResult = code
                            handle(code: code)
                        },
                        onError: { message in
                            cameraError = message
                            status = message
                            sending = false
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .cornerRadius(16)

                    if let cameraError {
                        VStack(spacing: 12) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.white.opacity(0.85))
                            Text(cameraError)
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                            Button("打开系统设置") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.accent)
                        }
                        .padding(24)
                        .background(Color.black.opacity(0.72))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(24)
                    }
                }
                .padding(.horizontal)

                Text(status)
                    .font(.system(size: 14))
                    .foregroundColor(sending ? Theme.secondaryLabel : Theme.accent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                if sending {
                    ProgressView().padding(.bottom, 8)
                }
            }
            .padding(.top, 12)
            .navigationTitle("扫一扫")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func handle(code: String) {
        sending = true
        status = "正在发送..."
        sendSyncPayload(to: code) { result in
            sending = false
            switch result {
            case .success(let sent):
                status = sent.message ?? "已发送：收藏 \(sent.favorites) 首"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    presentationMode.wrappedValue.dismiss()
                }
            case .failure(let err):
                status = "发送失败：\(err.localizedDescription)"
                lastResult = nil  // 允许重扫
            }
        }
    }
}

/// AVFoundation 相机扫码封装（UIViewRepresentable）。
///
/// 黑屏的两个根因都在这里：
/// 1. previewLayer 只在 makeUIView 时按当时的 bounds 设了一次 frame，那时视图通常还是 0×0；
/// 2. 没等相机权限结果就 startRunning，权限被拒 / 未授权时只剩一层黑底。
/// 现在用 PreviewView 的 layoutSubviews 持续同步 frame，并显式请求权限、把失败原因回传。
struct QRScannerView: UIViewRepresentable {
    var onCode: (String) -> Void
    var onError: (String) -> Void = { _ in }

    final class PreviewView: UIView {
        let previewLayer: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            backgroundColor = .black
            previewLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(previewLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            previewLayer.frame = bounds
        }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let parent: QRScannerView
        let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "melo.qr.session")
        private var configured = false
        var lastScanned: String?
        var lastScanTime: Date = .distantPast

        init(_ parent: QRScannerView) { self.parent = parent }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput metadataObjects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue else { return }
            // 去抖：同一码 1.5s 内只触发一次
            let now = Date()
            if code == lastScanned, now.timeIntervalSince(lastScanTime) < 1.5 { return }
            lastScanned = code
            lastScanTime = now
            DispatchQueue.main.async { self.parent.onCode(code) }
        }

        func configure(on view: PreviewView) {
            guard !configured else { return }
            configured = true
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                setup(on: view)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self, weak view] granted in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        guard let view else { return }
                        if granted {
                            self.setup(on: view)
                        } else {
                            self.fail("相机权限被拒绝。请到「设置 → Melo → 相机」打开后重试。")
                        }
                    }
                }
            case .denied, .restricted:
                fail("相机权限已关闭。请到「设置 → Melo → 相机」打开后重试。")
            @unknown default:
                fail("无法访问相机。")
            }
        }

        private func setup(on view: PreviewView) {
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.sessionPreset = .high

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                fail("没有可用的后置相机。")
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                fail("相机初始化失败（无法添加扫码输出）。")
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]

            view.previewLayer.session = session
            view.previewLayer.videoGravity = .resizeAspectFill
            sessionQueue.async { [weak self] in
                guard let self, !self.session.isRunning else { return }
                self.session.startRunning()
            }
        }

        private func fail(_ message: String) {
            DispatchQueue.main.async { self.parent.onError(message) }
        }

        func stop() {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.session.isRunning { self.session.stopRunning() }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView(session: context.coordinator.session)
        context.coordinator.configure(on: view)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.frame = uiView.bounds
    }

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }
}
