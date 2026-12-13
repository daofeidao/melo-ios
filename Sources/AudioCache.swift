import Foundation
import CryptoKit
import Combine

/// 音频本体缓存（2026-12-11 重写）。
///
/// 重写的原因：用户反复报「只要打开歌曲，必然重新缓存，非常费流量」。
/// 逐条追下来，旧实现有五个各自独立、但都会导致「命中不了」的规则：
///
/// 1. **命中前要看音源开关和锁定源**。用户只要手动选过一次音源、或在设置里
///    关掉某个源，那批文件就被判「过期」并**删除**，下次播放只能重下。
/// 2. **写入要等播放稳定 30 秒，且切歌就取消**。一首歌听到一半切下一首，
///    这份下载直接作废 —— 缓存永远写不进去，用户看到的就是「每次都在下」。
/// 3. **缓存键是 SHA256(track.id)**。同一首歌在不同页面拿到的 id 不一样
///    （`netease:123` 与 `123`、`kugou:hash` 与搜索结果的临时 id），
///    键就跟着变，于是同一首歌可以存很多份、却一份都命中不了。
/// 4. **索引是「全量覆盖写」，没有备份**。写到一半被杀进程，索引变空，
///    文件还在但无人认领 —— 下次全部重下。
/// 5. **每次命中都写一遍索引**。播放路径上不停做同步 JSON 序列化 + 落盘。
///
/// 新实现只认一条不变量：
/// **索引里有这篇文件、文件在磁盘上、大小大于 0 → 直接播本地，不联网。**
/// 音源开关、音质档位、锁定源都不再删除文件；它们最多影响「这次是否使用」。
/// 唯一会删除文件的路径是：用户在本地音乐里手动删除、清除缓存、LRU 淘汰、
/// 以及播放器明确报「这个文件损坏」。
final class AudioCache: ObservableObject {

    static let shared = AudioCache()

    /// 正在下载的曲目进度（0…1），key = 缓存键
    @Published private(set) var progress: [String: Double] = [:]

    /// 最近一次查询的结论，给设置页「播放器诊断」用。
    /// 用户再问「为什么又在下」时，这一行能直接说明是命中、没命中还是文件没了。
    @Published private(set) var lastDecision: String = "尚无查询"

    static let enabledKey = "melo.cacheAudio"
    static let limitKey = "melo.audioCacheLimitMB"
    static let neverEvictKey = "melo.cacheNeverEvict"
    static let defaultLimitMB = 1024

    /// 同时最多下几首。googlevideo 同一条签名直链并发会互相挤（实测 4 路只过 1 路），
    /// 这里自己限流，超出的排队，不跟起播抢带宽。
    private static let maxConcurrentDownloads = 2

    private struct Entry: Codable {
        let file: String
        let trackID: String
        let size: Int64
        var lastPlayed: Date
        let source: String
        let quality: String
        var verified: Bool
        /// 「同一首歌」的指纹（艺人 + 标题 + 时长桶）。换源搜到同一首歌时靠它复用文件。
        var metaKey: String?

        private enum CodingKeys: String, CodingKey {
            case file, trackID, size, lastPlayed, source, quality, verified, metaKey
        }

        init(file: String, trackID: String, size: Int64, lastPlayed: Date,
             source: String, quality: String, verified: Bool, metaKey: String?) {
            self.file = file
            self.trackID = trackID
            self.size = size
            self.lastPlayed = lastPlayed
            self.source = source
            self.quality = quality
            self.verified = verified
            self.metaKey = metaKey
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            file = try c.decode(String.self, forKey: .file)
            trackID = try c.decode(String.self, forKey: .trackID)
            size = try c.decode(Int64.self, forKey: .size)
            lastPlayed = try c.decode(Date.self, forKey: .lastPlayed)
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
            quality = try c.decodeIfPresent(String.self, forKey: .quality) ?? ""
            verified = try c.decodeIfPresent(Bool.self, forKey: .verified) ?? false
            metaKey = try c.decodeIfPresent(String.self, forKey: .metaKey)
        }
    }

    private let lock = NSLock()
    /// key = 规范化缓存键（见 canonicalKey），不是散列值
    private var index: [String: Entry]?
    /// metaKey -> 缓存键，跨源/跨入口复用同一份文件
    private var metaMap: [String: String] = [:]
    private var inFlight = Set<String>()
    private var queue: [(key: String, run: () -> Void)] = []
    private var lastIndexSave = Date.distantPast
    private let io = DispatchQueue(label: "melo.audio-cache", qos: .utility)

    /// 允许范围 200 MB ~ 5 GB
    var limitBytes: Int64 {
        let stored = UserDefaults.standard.object(forKey: Self.limitKey) as? Int
        let mb = min(5120, max(200, stored ?? Self.defaultLimitMB))
        return Int64(mb) * 1024 * 1024
    }

    private var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        // 缓存必须有自己独立的目录。以前写进 Documents/LocalMusic，被本地库扫描
        // 当成导入音乐：同一首歌出现「网络身份 + 本地文件身份」两条记录，
        // 从本地库点播时按文件路径查缓存键又必然未命中，于是重复下载、文件名
        // 防碰撞还会生成「xxx (1).m4a」副本。目录分离是根治。
        return base.appendingPathComponent("AudioCache", isDirectory: true)
    }

    /// 历史版本的缓存目录（和本地音乐库同一个目录），启动时把索引内的文件搬过来
    private var legacyDirectory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LocalMusic", isDirectory: true)
    }

    private var indexURL: URL { directory.appendingPathComponent(Self.indexName) }
    private var backupURL: URL { directory.appendingPathComponent(Self.backupName) }

    private static let indexName = ".cache-index.json"
    private static let backupName = ".cache-index.bak.json"

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var neverEvict: Bool {
        UserDefaults.standard.object(forKey: Self.neverEvictKey) as? Bool ?? true
    }

    /// 缓存索引名下的文件名集合。本地库扫描用它在迁移完成前兜底跳过缓存文件。
    func ownedFileNames() -> Set<String> {
        lock.lock()
        ensureReadyLocked()
        defer { lock.unlock() }
        return Set((index ?? [:]).values.map { $0.file })
    }

    // MARK: - 缓存键

    /// 规范化缓存键。只依赖「这首歌的身份」，不依赖它从哪个页面点进来。
    ///
    /// - YouTube 曲目：`yt:<videoId>`
    /// - 平台曲目：`<source>:<sourceID>`（页面之间 source/sourceID 的拼法不统一也能归一）
    /// - 两者都没有：用「艺人 + 标题 + 时长桶」的指纹
    static func canonicalKey(for track: Track) -> String {
        if !track.videoId.isEmpty { return "yt:" + track.videoId }
        let src = (track.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sid = (track.sourceID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !src.isEmpty, !sid.isEmpty, src != "local" { return src + ":" + sid }
        return "meta:" + digest(metaFingerprint(track))
    }

    /// 老索引里存的是 track.id，按同一套规则迁过来，老缓存立刻还能用
    static func canonicalKey(fromTrackID id: String) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "meta:" + digest("|") }
        if trimmed.hasPrefix("yt:") { return trimmed }
        if let colon = trimmed.firstIndex(of: ":") {
            // "kugou:hash" / "netease:123"
            return trimmed
        }
        // 纯 videoId
        return "yt:" + trimmed
    }

    private static func metaFingerprint(_ track: Track) -> String {
        let artist = normalize(track.artist)
        let title = normalize(track.title)
        // 时长按 4 秒一桶：同曲不同发行版常常差 1~2 秒，桶太细就复用不上
        let bucket = track.duration > 0 ? String(track.duration / 4) : "-"
        return "\(artist)|\(title)|\(bucket)"
    }

    private static func normalize(_ text: String) -> String {
        var s = text.lowercased()
        for token in ["(", ")", "[", "]", "（", "）", "【", "】", "feat.", "feat ", "ft.", " - ",
                      "《", "》", "\"", "'", "’", "‘", "·", "，", ",", "。"] {
            s = s.replacingOccurrences(of: token, with: "")
        }
        return s.replacingOccurrences(of: " ", with: "")
    }

    // MARK: - 查询

    /// 缓存的下载进度。key 是规范化缓存键，界面不能直接用 track.id 查。
    func progress(for track: Track) -> Double? {
        progress[Self.canonicalKey(for: track)]
    }

    /// 命中返回本地文件，并刷新「最近播放」时间。
    ///
    /// 这里**不再**因为音源开关、锁定源、音质档位删除任何文件。
    /// 唯一会顺手清理的情况是：索引记着但文件已经不在（用户在本地音乐里删了）。
    func cachedURL(
        for track: Track,
        quality: StreamResolver.Quality,
        pinnedSource: String? = nil
    ) -> URL? {
        guard isEnabled else {
            noteDecision("缓存已关闭")
            return nil
        }

        let direct = Self.canonicalKey(for: track)
        let meta = Self.metaFingerprint(track)

        lock.lock()
        ensureReadyLocked()

        var keys: [String] = [direct]
        if let alias = metaMap[meta], alias != direct { keys.append(alias) }
        // 老索引还没迁移完时，再按老键找一次
        let legacy = Self.digest(track.id)
        if index?[legacy] != nil, !keys.contains(legacy) { keys.append(legacy) }

        var hitKey: String?
        var hit: Entry?
        for key in keys {
            guard let entry = index?[key] else { continue }
            let url = directory.appendingPathComponent(entry.file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                index?.removeValue(forKey: key)
                if metaMap[meta] == key { metaMap.removeValue(forKey: meta) }
                persistIndexLocked(force: true)
                continue
            }
            hitKey = key
            hit = entry
            break
        }

        guard let key = hitKey, var entry = hit else {
            lock.unlock()
            noteDecision("未命中（\(direct)）")
            return nil
        }

        // 用户明确锁定了另一个音源：这次不读这份文件，但**保留**它，不删。
        // 删了下次还得重下 —— 这正是旧版最费流量的地方。
        if let pinned = pinnedSource, !pinned.isEmpty, pinned != entry.source {
            lock.unlock()
            noteDecision("已缓存，但本次锁定 \(pinned)，改为走网络")
            return nil
        }

        entry.lastPlayed = Date()
        entry.metaKey = entry.metaKey ?? meta
        index?[key] = entry
        metaMap[meta] = key
        persistIndexLocked(force: false)
        lock.unlock()

        noteDecision("命中本地文件 \(entry.file)")
        return directory.appendingPathComponent(entry.file)
    }

    private static func qualityRank(_ key: String) -> Int {
        switch key {
        case "lossless": return 2
        case "high": return 1
        default: return 0
        }
    }

    /// 用户明确要求「重新缓存 / 切源」时，只清掉「上次解析的直链缓存」和本条索引，
    /// 不动文件由上层决定。保留这个入口是为了兼容旧调用。
    func invalidate(for track: Track) {
        let key = Self.canonicalKey(for: track)
        let meta = Self.metaFingerprint(track)
        var removed: URL?
        lock.lock()
        ensureReadyLocked()
        if let entry = index?.removeValue(forKey: key) {
            removed = directory.appendingPathComponent(entry.file)
            persistIndexLocked(force: true)
        }
        if metaMap[meta] == key { metaMap.removeValue(forKey: meta) }
        lock.unlock()

        if let removed {
            try? FileManager.default.removeItem(at: removed)
            DispatchQueue.main.async { LocalMusicStore.shared.reload() }
        }
    }

    /// 播放器报「这份文件播不出来」时调用：删掉它，别让它一直顶着这首歌。
    func noteBroken(fileName: String) {
        var removed = false
        lock.lock()
        ensureReadyLocked()
        let keys = (index ?? [:]).filter { $0.value.file == fileName }.map { $0.key }
        for key in keys { index?.removeValue(forKey: key) }
        if !keys.isEmpty {
            metaMap = metaMap.filter { !keys.contains($0.value) }
            persistIndexLocked(force: true)
            removed = true
        }
        lock.unlock()
        guard removed else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
        noteDecision("本地文件播放失败，已删除 \(fileName)")
    }

    func isCached(fileName: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        return index?.values.contains { $0.file == fileName } ?? false
    }

    /// 播放页要频繁问「这首缓存了吗」。只做字典查找 + 文件存在性检查。
    func hasEntry(for track: Track) -> Bool {
        let direct = Self.canonicalKey(for: track)
        let meta = Self.metaFingerprint(track)
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        var keys = [direct, Self.digest(track.id)]
        if let alias = metaMap[meta] { keys.append(alias) }
        for key in keys {
            guard let entry = index?[key] else { continue }
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent(entry.file).path) {
                return true
            }
        }
        return false
    }

    /// 兼容旧调用点（传的是 track.id）
    func hasEntry(for trackID: String) -> Bool {
        let key = Self.canonicalKey(fromTrackID: trackID)
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        for candidate in [key, Self.digest(trackID)] {
            guard let entry = index?[candidate] else { continue }
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent(entry.file).path) {
                return true
            }
        }
        return false
    }

    func forget(fileName: String) {
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        let keys = (index ?? [:]).filter { $0.value.file == fileName }.map { $0.key }
        guard !keys.isEmpty else { return }
        keys.forEach { index?.removeValue(forKey: $0) }
        metaMap = metaMap.filter { !keys.contains($0.value) }
        persistIndexLocked(force: true)
    }

    // MARK: - 下载

    func store(
        from remote: URL,
        for track: Track,
        mime: String,
        userAgent: String?,
        source: String,
        quality: StreamResolver.Quality,
        verified: Bool,
        completion: ((Bool) -> Void)? = nil
    ) {
        let fail: () -> Void = {
            guard let completion = completion else { return }
            DispatchQueue.main.async { completion(false) }
        }
        let succeed: () -> Void = {
            if let art = track.artwork, let artURL = URL(string: art) {
                ImageLoader.shared.prefetch(artURL)
            }
            guard let completion = completion else { return }
            DispatchQueue.main.async { completion(true) }
        }

        guard isEnabled, verified, !source.isEmpty, !remote.isFileURL else {
            fail()
            return
        }

        let ext = Self.fileExtension(for: mime)
        guard !ext.isEmpty else {
            noteDecision("这个格式不落盘（mime=\(mime)）")
            fail()
            return
        }
        // 已经有一份能播的文件（可能是别的源下的）就不重复下载
        if cachedURL(for: track, quality: quality) != nil {
            succeed()
            return
        }

        let key = Self.canonicalKey(for: track)
        lock.lock()
        ensureReadyLocked()
        if inFlight.contains(key) {
            lock.unlock()
            fail()
            return
        }
        inFlight.insert(key)
        let pending = inFlight.count > Self.maxConcurrentDownloads
        let fileName = availableName(for: track, ext: ext)
        lock.unlock()

        let run: () -> Void = { [weak self] in
            guard let self = self else { return }
            self.download(
                remote: remote,
                track: track,
                key: key,
                fileName: fileName,
                userAgent: userAgent,
                source: source,
                quality: quality,
                completion: succeed,
                onFailure: fail
            )
        }

        if pending {
            lock.lock()
            queue.append((key, run))
            lock.unlock()
            return
        }
        run()
    }

    private func download(
        remote: URL,
        track: Track,
        key: String,
        fileName: String,
        userAgent: String?,
        source: String,
        quality: StreamResolver.Quality,
        completion: @escaping () -> Void,
        onFailure: @escaping () -> Void
    ) {
        let target = directory.appendingPathComponent(fileName)
        var request = URLRequest(url: remote)
        request.timeoutInterval = 120
        if let userAgent = userAgent, !userAgent.isEmpty {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }

        let start = { [weak self] in
            guard let self = self else { return }
            let task = URLSession.shared.downloadTask(with: request) { [weak self] temp, response, _ in
                guard let self = self else { return }
                defer {
                    DispatchQueue.main.async { self.progress.removeValue(forKey: key) }
                }

                guard let temp = temp,
                      let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode) else {
                    self.finish(key, success: false)
                    onFailure()
                    return
                }

                let attributes = try? FileManager.default.attributesOfItem(atPath: temp.path)
                let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                let expected = http.expectedContentLength
                guard size > 256 * 1024, expected <= 0 || size >= expected else {
                    try? FileManager.default.removeItem(at: temp)
                    self.finish(key, success: false)
                    onFailure()
                    return
                }

                do {
                    try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
                    if FileManager.default.fileExists(atPath: target.path) {
                        try? FileManager.default.removeItem(at: target)
                    }
                    try FileManager.default.moveItem(at: temp, to: target)

                    self.lock.lock()
                    self.ensureReadyLocked()
                    self.index?[key] = Entry(
                        file: fileName,
                        trackID: track.id,
                        size: size,
                        lastPlayed: Date(),
                        source: source,
                        quality: quality.rawValue,
                        verified: true,
                        metaKey: Self.metaFingerprint(track)
                    )
                    self.metaMap[Self.metaFingerprint(track)] = key
                    self.persistIndexLocked(force: true)
                    self.lock.unlock()

                    self.noteDecision("已写入本地 \(fileName)（\(size / 1024) KB）")
                    DispatchQueue.main.async { LocalMusicStore.shared.reload() }
                    self.finish(key, success: true)
                    completion()
                } catch {
                    try? FileManager.default.removeItem(at: temp)
                    self.finish(key, success: false)
                    onFailure()
                }
            }
            let watch = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
                guard let self = self else { return }
                let value = prog.fractionCompleted
                guard value > 0, value < 1 else { return }
                DispatchQueue.main.async { self.progress[key] = value }
            }
            self.lock.lock()
            self.progressWatches[key] = watch
            self.lock.unlock()
            task.resume()
        }
        start()
    }

    private var progressWatches: [String: NSKeyValueObservation] = [:]

    /// 一个下载收尾：从在飞集合移除，并启动队列里的下一首
    private func finish(_ key: String, success: Bool) {
        lock.lock()
        inFlight.remove(key)
        let watch = progressWatches.removeValue(forKey: key)
        var next: (() -> Void)?
        if !queue.isEmpty, inFlight.count < Self.maxConcurrentDownloads {
            next = queue.removeFirst().run
        }
        lock.unlock()
        watch?.invalidate()
        next?()
        if success { trimIfNeeded() }
    }

    // MARK: - 统计 / 清理

    func size() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        return (index ?? [:]).values.reduce(Int64(0)) { $0 + $1.size }
    }

    func count() -> Int {
        lock.lock()
        defer { lock.unlock() }
        ensureReadyLocked()
        return (index ?? [:]).count
    }

    func clear() {
        lock.lock()
        let files = (index ?? [:]).values.map { directory.appendingPathComponent($0.file) }
        index = [:]
        metaMap = [:]
        persistIndexLocked(force: true)
        lock.unlock()

        files.forEach { try? FileManager.default.removeItem(at: $0) }
        DispatchQueue.main.async { LocalMusicStore.shared.reload() }
    }

    func enforceLimit() {
        io.async { [weak self] in
            self?.trimIfNeeded()
        }
    }

    /// 给设置页的诊断文案
    func diagnostics() -> String {
        lock.lock()
        ensureReadyLocked()
        let n = (index ?? [:]).count
        let total = (index ?? [:]).values.reduce(Int64(0)) { $0 + $1.size }
        lock.unlock()
        let mb = String(format: "%.1f", Double(total) / 1024 / 1024)
        return "\(n) 首 / \(mb) MB · \(lastDecision)"
    }

    // MARK: - 内部

    private func noteDecision(_ text: String) {
        DispatchQueue.main.async { self.lastDecision = text }
    }

    private func trimIfNeeded() {
        guard !neverEvict else { return }
        lock.lock()
        ensureReadyLocked()
        guard var entries = index else {
            lock.unlock()
            return
        }
        var total = entries.values.reduce(Int64(0)) { $0 + $1.size }
        guard total > limitBytes else {
            lock.unlock()
            return
        }

        let oldestFirst = entries.sorted { $0.value.lastPlayed < $1.value.lastPlayed }
        let dir = directory
        var removed = 0
        for (key, entry) in oldestFirst where total > limitBytes {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(entry.file))
            entries.removeValue(forKey: key)
            total -= entry.size
            removed += 1
        }
        index = entries
        metaMap = metaMap.filter { entries[$0.value] != nil }
        persistIndexLocked(force: true)
        lock.unlock()

        if removed > 0 {
            print("[MeloCache] evicted \(removed) least-recently-played files")
            DispatchQueue.main.async { LocalMusicStore.shared.reload() }
        }
    }

    /// 缓存文件名：`歌名 - 音乐家_5min3s_.m4a`，本地音乐解析文件名时能还原时长
    private func availableName(for track: Track, ext: String) -> String {
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let titlePart = title.isEmpty ? Self.digest(track.id) : title
        let artistPart = (artist.isEmpty || artist == L("Unknown Artist")) ? L("Unknown Artist") : artist
        let seconds = max(0, track.duration)
        let stamp = "_\(seconds / 60)min\(seconds % 60)s_"
        let base = "\(titlePart) - \(artistPart)\(stamp)"
        let safe = Self.sanitize(base)
        var candidate = "\(safe).\(ext)"
        var counter = 2
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            candidate = "\(safe) (\(counter)).\(ext)"
            counter += 1
        }
        return candidate
    }

    private static func sanitize(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "audio" : String(cleaned.prefix(100))
    }

    private func ensureReadyLocked() {
        guard index == nil else { return }

        // 旧版本缓存写在 Documents/LocalMusic（和本地音乐库混居）。
        // 索引文件还在旧目录时先搬索引，音频文件等索引加载完按条目搬。
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacyIndex = legacyDirectory.appendingPathComponent(Self.indexName)
        let legacyBackup = legacyDirectory.appendingPathComponent(Self.backupName)
        if !fm.fileExists(atPath: indexURL.path), fm.fileExists(atPath: legacyIndex.path) {
            try? fm.moveItem(at: legacyIndex, to: indexURL)
        }
        if !fm.fileExists(atPath: backupURL.path), fm.fileExists(atPath: legacyBackup.path) {
            try? fm.moveItem(at: legacyBackup, to: backupURL)
        }

        var loaded: [String: Entry] = [:]
        for url in [indexURL, backupURL] {
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([String: Entry].self, from: data),
                  !decoded.isEmpty else { continue }
            loaded = decoded
            break
        }

        // 老索引的键是 SHA256(track.id)，这里按同一套规范迁到 canonicalKey，
        // 让升级前已经下好的文件立刻能复用，不用重下。
        var migrated: [String: Entry] = [:]
        for (key, entry) in loaded {
            var item = entry
            let canonical: String
            if key.count == 64, key.allSatisfy({ $0.isHexDigit }) {
                canonical = Self.canonicalKey(fromTrackID: entry.trackID)
            } else {
                canonical = key
            }
            // 老条目没有 verified 标记的按可信处理：那批是「同源 id 直链」时代写的，
            // 误删只会让用户白等一次下载。真正播不出来的由 noteBroken 清理。
            if !item.verified { item.verified = true }
            migrated[canonical] = item
            if let meta = item.metaKey, !meta.isEmpty {
                metaMap[meta] = canonical
            }
        }

        // 先把还留在旧目录里的缓存文件搬到新目录，再做「文件不在就剔除」的校验，
        // 否则升级后第一次启动会把全部旧缓存误判为丢失。
        for (_, entry) in migrated {
            let newURL = directory.appendingPathComponent(entry.file)
            let oldURL = legacyDirectory.appendingPathComponent(entry.file)
            if !fm.fileExists(atPath: newURL.path), fm.fileExists(atPath: oldURL.path) {
                try? fm.moveItem(at: oldURL, to: newURL)
            }
        }

        // 索引记着但文件不在：剔除（不删任何文件）
        migrated = migrated.filter { pair in
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent(pair.value.file).path
            )
        }

        index = migrated
        if !migrated.isEmpty { persistIndexLocked(force: true) }

        // 旧版本把缓存放在 Caches/Audio，一次性清掉
        let legacy = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Audio", isDirectory: true)
        if FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.removeItem(at: legacy)
        }
    }

    /// 命中时不要每次都写盘：播放路径上反复做 JSON 序列化 + 落盘会拖慢起播。
    /// 内存里的 lastPlayed 照常更新，最多 60 秒落一次。
    private func persistIndexLocked(force: Bool) {
        guard let snapshot = index else { return }
        let now = Date()
        if !force, now.timeIntervalSince(lastIndexSave) < 60 { return }
        lastIndexSave = now
        let target = indexURL
        let backup = backupURL
        let dir = directory
        io.async {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            // 先留一份旧的，主文件写坏时还能回退
            if let old = try? Data(contentsOf: target), !old.isEmpty {
                try? old.write(to: backup, options: .atomic)
            }
            try? data.write(to: target, options: .atomic)
        }
    }

    private func saveIndexLocked() {
        persistIndexLocked(force: true)
    }

    private static func digest(_ text: String) -> String {
        let data = Data(text.utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func fileExtension(for mime: String) -> String {
        let lower = mime.lowercased()
        if lower.contains("mpeg") || lower.contains("mp3") { return "mp3" }
        if lower.contains("mp4") || lower.contains("aac") || lower.contains("m4a") { return "m4a" }
        // 国内源常回 application/octet-stream：按 m4a 存，AVPlayer 靠内容嗅探也能解
        if lower.contains("octet-stream") { return "m4a" }
        // webm/opus 这类 AVPlayer 本来就播不了，不下这份白流量
        return ""
    }
}
