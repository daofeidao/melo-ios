import Foundation

/// 数据来源偏好：哪些源参与兜底、各自的登录凭据、用户手动添加的自定义源。
///
/// 关于「登录」的现实约束：这些平台的账号体系没有对外开放的登录接口，
/// 公开请求能走通的凭据形式就是 Cookie（浏览器登录后复制）。
/// 所以这里提供的是 Cookie 录入窗口，而不是账号密码——录密码既拿不到会话，
/// 还会让人误以为密码被保存了。
final class SourcePrefs: ObservableObject {

    static let shared = SourcePrefs()

    /// 这个源需不需要（以及值不值得）登录。
    ///
    /// 以前只有一个 `needsLogin` 布尔：网易云和 QQ 显示「登录」，酷我酷狗什么都不显示。
    /// 但酷我匿名只有 320k、酷狗拿不到部分 VIP 曲目，登录是**可选增强**；
    /// 歌曲宝根本不是登录而是人机验证。分成四档，界面才能给出正确的措辞。
    enum LoginLevel: Equatable {
        case none        // 不需要
        case required    // 不登录基本只有 128k / 拿不到会员曲目
        case optional    // 登录能解无损或 VIP 曲目，不登录也能用
        case verify      // 不是登录，是过 Cloudflare 人机验证
    }

    struct SourceInfo: Identifiable {
        let id: String
        let name: String
        let login: LoginLevel

        var needsLogin: Bool { login == .required || login == .optional }
    }

    struct CustomSource: Codable, Identifiable {
        let id: String
        var name: String
        var template: String
    }

    /// 内置源，顺序即兜底优先级
    let builtIn: [SourceInfo] = [
        // 酷我：匿名就能拿 320k，登录后才有无损 → 可选
        SourceInfo(id: "kugou", name: "酷狗音乐", login: .optional),
        SourceInfo(id: "kuwo", name: "酷我音乐", login: .optional),
        // 排在酷我之后：它其实也是拿酷我的资源，但能补上 320 / flac 两档
        SourceInfo(id: "flachi", name: "Hi·FLAC 无损", login: .none),
        // 网易云 / QQ：不登录基本只有 128k，且网易云匿名会撞 -462 限流 → 需要
        SourceInfo(id: "netease", name: "网易云音乐", login: .required),
        SourceInfo(id: "qq", name: "QQ 音乐", login: .required),
        // YouTube：PO Token 自洽身份走不通时（脏出口 IP 高风控），回落到浏览器登录态。
        // 用户登录 YouTube 网页后，App 能复用其 Cookie（SAPISID 等）拿到播放流。
        SourceInfo(id: "youtube", name: "YouTube Music", login: .optional),
        // 最后兜底：走歌曲宝的网页取流，回到酷我 CDN 的 128k。不开也能正常用，只是少救几首
        SourceInfo(id: "gequbao", name: "歌曲宝（128k 兜底）", login: .verify)
    ]

    @Published private(set) var enabled: [String: Bool] = [:]
    @Published private(set) var cookies: [String: String] = [:]
    @Published private(set) var customSources: [CustomSource] = []

    private let enabledPrefix = "melo.sourceEnabled."
    private let cookiePrefix = "melo.sourceCookie."
    private let customKey = "melo.customSources"
    private let orderKey = "melo.sourceOrder"

    private init() {
        var flags: [String: Bool] = [:]
        for info in builtIn {
            let stored = UserDefaults.standard.object(forKey: enabledPrefix + info.id) as? Bool
            flags[info.id] = stored ?? true
        }
        enabled = flags

        var saved: [String: String] = [:]
        for info in builtIn {
            if let value = UserDefaults.standard.string(forKey: cookiePrefix + info.id), !value.isEmpty {
                saved[info.id] = value
            }
        }
        cookies = saved

        if let data = UserDefaults.standard.data(forKey: customKey),
           let decoded = try? JSONDecoder().decode([CustomSource].self, from: data) {
            customSources = decoded
        }

        if let saved = UserDefaults.standard.stringArray(forKey: orderKey) {
            order = saved
        }
    }

    /// 各平台的网页登录入口。用它们自己的登录页，凭据只输在平台页面里，我们只取 Cookie。
    func loginURL(_ id: String) -> String {
        switch id {
        case "netease": return "https://y.music.163.com/m/login"
        // QQ 音乐的移动版网页没有登录入口，只有 PC 版首页右上角能登录；
        // WebLoginView 检测到 y.qq.com 会换成桌面 UA
        case "qq": return "https://y.qq.com/"
        case "kuwo": return "https://m.kuwo.cn/newh5app/"
        case "kugou": return "https://www.kugou.com/"
        // YouTube：登录网页后 Cookie 落进 WebView，用于「浏览器登录态」回落播放。
        // 走桌面 UA（music.youtube.com 是 PC 版登录入口）。
        case "youtube": return "https://music.youtube.com/"
        // 歌曲宝：它前面挂 Cloudflare，被风控时需要在 App 内 WebView 过人机验证。
        // 进首页即可，验证通过后会落 cf_clearance Cookie。
        case "gequbao": return "https://www.gequbao.com/"
        default: return "https://y.music.163.com/m/login"
        }
    }

    /// 判定「已登录」的关键 Cookie 名。只用来做自动收起的提示，
    /// 判不出来也不影响用户点「完成」手动保存。
    func cookieHint(_ id: String) -> String? {
        switch id {
        case "netease": return "MUSIC_U="
        case "qq": return "qm_keyst="
        case "kuwo": return "kw_token="
        case "kugou": return "KuGoo="
        // YouTube 登录态看 SAPISID / __Secure-3PAPISID（Google 账号鉴权 Cookie）
        case "youtube": return "SAPISID="
        // 歌曲宝的人机验证看 Cloudflare 的 cf_clearance：出现这个就说明验证过了
        case "gequbao": return "cf_clearance="
        default: return nil
        }
    }

    /// 收集 Cookie 时按域名过滤，别把其他平台的凭据混进同一个 header
    func cookieDomain(_ id: String) -> String {
        switch id {
        case "netease": return "163.com"
        case "qq": return "qq.com"
        case "kuwo": return "kuwo.cn"
        case "kugou": return "kugou.com"
        case "youtube": return "youtube.com"
        case "gequbao": return "gequbao.com"
        default: return ""
        }
    }

    /// 这个源需要「在 App 内完成人机验证」而不是「登录」：目前只有歌曲宝
    /// （Cloudflare 风控）。WebLoginView 会据此切到验证话术、并用与取流一致的固定 UA。
    func isVerification(_ id: String) -> Bool {
        return id == "gequbao"
    }

    func isEnabled(_ id: String) -> Bool { enabled[id] ?? true }

    /// 用户自己拖出来的音源顺序（存 id）。为空表示还没动过，按内置顺序。
    @Published private(set) var order: [String] = []

    /// 按用户顺序排好的内置源。没出现在 order 里的（新版本新增的源）接在末尾，
    /// order 里已经不存在的 id 自动忽略——升级/删源都不会把列表搞乱。
    var orderedBuiltIn: [SourceInfo] {
        guard !order.isEmpty else { return builtIn }
        let known = Set(builtIn.map(\.id))
        let ranked = order.filter { known.contains($0) }
        let rest = builtIn.filter { !ranked.contains($0.id) }
        let byID = Dictionary(uniqueKeysWithValues: builtIn.map { ($0.id, $0) })
        return ranked.compactMap { byID[$0] } + rest
    }

    /// 拖动排序后写回：只保留内置源 id，避免自定义源混进来
    func move(from source: IndexSet, to destination: Int) {
        var ids = orderedBuiltIn.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        order = ids
        UserDefaults.standard.set(ids, forKey: orderKey)
    }

    /// 长按拖拽（不走 IndexSet）时直接写入新的顺序。同样只保留内置源 id。
    func setOrder(_ ids: [String]) {
        let known = Set(builtIn.map(\.id))
        let filtered = ids.filter { known.contains($0) }
        guard !filtered.isEmpty else { return }
        order = filtered
        UserDefaults.standard.set(filtered, forKey: orderKey)
    }

    /// 排序在「多源兜底」里的权重：越靠前越优先。
    /// 原来把「酷狗 > 酷我 > 网易云」写死在评分里，现在交给用户顺序。
    func priorityBonus(_ id: String) -> Int {
        let list = orderedBuiltIn.map(\.id)
        guard let index = list.firstIndex(of: id) else { return 0 }
        return max(0, 12 - index * 3)
    }

    /// 这个源在给定音质档位上有没有把握。
    ///
    /// 只用来「灰显提示」，不用来禁用：用户可能就是想试一下，
    /// 或者接受它自动降到低一档。所以面板里照样可以点，只是文案说明清楚。
    ///
    /// 档位能力是按实测结论定的：酷狗/酷我匿名只到 320；Hi·FLAC 用它的会员凭据
    /// 代取，能出 flac；网易云 320 与无损都要 Cookie；QQ 的无损要会员态。
    func supports(_ id: String, quality: StreamResolver.Quality) -> Bool {
        let signedIn = cookie(id) != nil
        switch id {
        case "kugou", "kuwo":
            return quality != .lossless
        case "flachi":
            return true
        case "netease":
            return quality == .normal || quality == .low || signedIn
        case "qq":
            return quality != .lossless || signedIn
        case "gequbao":
            // 兜底源：能播比音质重要，选无损时也不关掉这一层
            return true
        default:
            // 自定义源面向用户自己的接口，能力未知，不做假设
            return true
        }
    }

    func setEnabled(_ id: String, _ value: Bool) {
        enabled[id] = value
        UserDefaults.standard.set(value, forKey: enabledPrefix + id)
        // 关掉 YouTube：正在播的 YouTube 视频/曲目立刻停下，队列里的也清掉（仅 YouTube 生效）
        if id == "youtube", !value {
            PlayerEngine.shared.dropYouTube()
        }
    }

    func cookie(_ id: String) -> String? {
        let value = cookies[id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    func setCookie(_ id: String, _ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            cookies.removeValue(forKey: id)
            UserDefaults.standard.removeObject(forKey: cookiePrefix + id)
        } else {
            cookies[id] = trimmed
            UserDefaults.standard.set(trimmed, forKey: cookiePrefix + id)
        }
    }

    func addCustom(name: String, template: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !link.isEmpty else { return }
        customSources.append(
            CustomSource(id: "custom-\(Int(Date().timeIntervalSince1970))", name: title, template: link)
        )
        persistCustom()
    }

    func removeCustom(id: String) {
        customSources.removeAll { $0.id == id }
        persistCustom()
    }

    /// 自定义源：把 {title} / {artist} / {duration} 填进模板，GET 回来一个直链。
    /// 响应允许是纯文本 URL，也可以是 JSON（取 url / data.url / play_url 任一字段）。
    func resolveCustom(_ source: CustomSource, track: Track) async -> String? {
        let encoded = source.template
            .replacingOccurrences(of: "{title}", with: Self.encode(track.title))
            .replacingOccurrences(of: "{artist}", with: Self.encode(track.artist))
            .replacingOccurrences(of: "{duration}", with: String(track.duration))
        guard let url = URL(string: encoded) else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue(AudioSource.browserUA, forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else { return nil }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http") { return trimmed }

        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let value = JS.string(root["url"]), value.hasPrefix("http") { return value }
        if let nested = JS.dict(root["data"]), let value = JS.string(nested["url"]), value.hasPrefix("http") {
            return value
        }
        if let value = JS.string(root["play_url"]), value.hasPrefix("http") { return value }
        return nil
    }

    private func persistCustom() {
        guard let data = try? JSONEncoder().encode(customSources) else { return }
        UserDefaults.standard.set(data, forKey: customKey)
    }

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }
}

/// 网易云对「完全没有 Cookie 的匿名请求」会概率性返回 code=-462（限流、内容为空），
/// 表现为专辑打开是空的、点重试偶尔又出来、返回再进又空。
/// 实测交替对照：带一个 NMTID 设备 Cookie 4/4 成功，不带 0/4。
/// 这不是登录，只是给请求一个稳定的浏览器设备标识；进程内固定一个值即可。
enum NeteaseDeviceCookie {
    static let value: String = {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        return "NMTID=00O\(id)AA; _ntes_nnid=\(String(id.prefix(16))),\(stamp); _ntes_nuid=\(String(id.prefix(16)))"
    }()
}

extension URLRequest {
    /// 把设置里录入的 Cookie 加到对应源的请求上，不串源。
    /// 网易云没登录态时补一个匿名设备 Cookie，绕开 -462 匿名限流（用户录入的会员 Cookie 优先）。
    mutating func meloCookie(for source: String) {
        if let cookie = SourcePrefs.shared.cookie(source) {
            setValue(cookie, forHTTPHeaderField: "Cookie")
        } else if source == "netease" {
            setValue(NeteaseDeviceCookie.value, forHTTPHeaderField: "Cookie")
        }
    }
}
