import SwiftUI

/// 音源设置页（合并版）。
///
/// 把「音乐源」（开关 + 拖动排序）和原来的凭据 / 绑定 / 自定义源合到同一页：
///   1. 音乐源 —— 排序与开关，日常最常用，放最上面
///   2. 登录与验证 —— 各平台凭据，提升音质、解锁 VIP
///   3. YouTube 播放方式
///   4. 来源绑定 —— 某些艺人固定用某个源
///   5. 备选音源 —— 只列名字，未启用
///   6. 自定义解析源
/// 本页文案直接用中文，不再依赖 L() 的英文 key（语言包缺失时会露英文）。
struct DataSourceSettingsView: View {
    @ObservedObject private var prefs = SourcePrefs.shared

    private enum ActiveSheet: Identifiable {
        case webLogin(SourcePrefs.SourceInfo)
        case newCustom
        case editArtists

        var id: String {
            switch self {
            case .webLogin(let info): return "web-\(info.id)"
            case .newCustom: return "new-custom"
            case .editArtists: return "edit-artists"
            }
        }
    }

    @State private var activeSheet: ActiveSheet?
    @State private var customName = ""
    @State private var customTemplate = ""

    var body: some View {
        List {
            // MARK: 1 音乐源（开关 + 拖动排序）
            Section {
                ForEach(prefs.orderedBuiltIn) { info in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.name)
                                .font(.system(size: 16))
                            Text(caption(info))
                                .font(.system(size: 12))
                                .foregroundColor(Theme.secondaryLabel)
                        }
                        Spacer(minLength: 8)
                        Toggle("", isOn: Binding(
                            get: { prefs.isEnabled(info.id) },
                            set: { prefs.setEnabled(info.id, $0) }
                        ))
                        .labelsHidden()
                    }
                    .padding(.vertical, 2)
                }
                .onMove { prefs.move(from: $0, to: $1) }
            } header: {
                HStack {
                    Text("音乐源")
                    Spacer()
                    EditButton()
                        .font(.system(size: 13))
                }
            } footer: {
                Text("点右上角「编辑」后可以拖动调整顺序。同一首歌有多个音源都能播时，排在前的先用；关掉的音源完全不参与解析。")
            }

            // MARK: 2 登录与验证
            Section {
                ForEach(credentialSources) { info in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(info.name)
                                .font(.system(size: 16))
                            Text(statusText(info))
                                .font(.system(size: 12))
                                .foregroundColor(Theme.secondaryLabel)
                        }
                        Spacer(minLength: 8)
                        if info.login != .none {
                            Button(actionText(info)) {
                                activeSheet = .webLogin(info)
                            }
                            .font(.system(size: 14))
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
            } header: {
                Text("登录与验证")
            } footer: {
                Text("在应用内打开平台自己的页面登录，Cookie 自动保存，Melo 不接触你的密码。登录只提升音质、解锁 VIP 曲目，不改变上面的音源顺序。")
            }

            // MARK: 3 YouTube 播放方式
            Section {
                Picker(selection: Binding(
                    get: { StreamResolver.videoMode },
                    set: { StreamResolver.videoMode = $0 }
                )) {
                    Text("视频").tag(StreamResolver.VideoPreference.video)
                    Text("音频").tag(StreamResolver.VideoPreference.audio)
                    Text("自动").tag(StreamResolver.VideoPreference.auto)
                } label: {
                    Text("播放方式")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("YouTube")
            } footer: {
                Text("YouTube 的画面和 130k 音频是两条独立的流，同时只能选一条。选「视频」显示画面、音质 96k；选「音频」保留更好的音轨、不显示画面；「自动」优先音质，有画面时也显示。")
            }

            // MARK: 4 来源绑定
            Section {
                bindingRow(
                    icon: "play.rectangle.fill",
                    title: "YouTube",
                    detail: "YouTube 来的歌曲、专辑、歌单和链接，永远用 YouTube，不做替代。",
                    locked: true
                )
                ForEach(SourceRouting.artistBindings.sorted(by: { $0.key < $1.key }), id: \.key) { artist, source in
                    bindingRow(
                        icon: "music.note",
                        title: artist,
                        detail: String(format: "这位艺人固定用 %@。", SourceNames.label(source)),
                        locked: true
                    )
                }
                NavigationLink {
                    ArtistBindingEditView()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .foregroundColor(Theme.accent)
                        Text("编辑艺人绑定")
                    }
                    .font(.system(size: 15))
                }
            } header: {
                Text("来源绑定")
            } footer: {
                Text("每类内容只固定用一个源，播放失败也不会自动换成别的源。")
            }

            // MARK: 5 备选音源
            Section {
                ForEach(AlternativeSources.items, id: \.id) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.system(size: 15))
                                .foregroundColor(Theme.secondaryLabel)
                            Text(item.note)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.secondaryLabel.opacity(0.75))
                        }
                        Spacer()
                        Image(systemName: "circle.dashed")
                            .foregroundColor(Theme.secondaryLabel.opacity(0.6))
                    }
                }
            } header: {
                Text("备选音源")
            } footer: {
                Text("仅列出参考，当前不参与播放。")
            }

            // MARK: 6 自定义源
            Section {
                Button {
                    customName = ""
                    customTemplate = ""
                    activeSheet = .newCustom
                } label: {
                    HStack {
                        Text("添加音源")
                        Spacer()
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(Theme.accent)
                    }
                }
                ForEach(prefs.customSources) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.name)
                            .font(.system(size: 15))
                        Text(source.template)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.secondaryLabel)
                            .lineLimit(2)
                    }
                }
                .onDelete { offsets in
                    offsets.map { prefs.customSources[$0].id }.forEach(prefs.removeCustom)
                }
            } header: {
                Text("自定义音源")
            } footer: {
                Text("模板示例：https://api.example.com/resolve?title={title}&artist={artist}，返回纯 URL，或含 url / data.url / play_url 的 JSON。")
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("音乐源")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .webLogin(let info):
                WebLoginView(platform: info)
            case .newCustom:
                customSheet()
            case .editArtists:
                NavigationView { ArtistBindingEditView() }
                    .navigationViewStyle(StackNavigationViewStyle())
            }
        }
    }

    /// 需要凭据的源（YouTube / 国内平台 / 歌曲宝）。flachi 用自带凭据，不在这里显示。
    private var credentialSources: [SourcePrefs.SourceInfo] {
        prefs.builtIn.filter { $0.id == "youtube" || $0.id == "gequbao" || $0.login != .none }
    }

    /// 每个源底下的一行中文说明：告诉用户不登录能听到什么、登录后多什么
    private func caption(_ info: SourcePrefs.SourceInfo) -> String {
        switch info.id {
        case "kugou": return "未登录 320k，登录后可用无损"
        case "kuwo": return "未登录 320k，登录后可用无损"
        case "flachi": return "无损 / 320k，用自带凭据"
        case "netease": return "未登录 128k"
        case "qq": return "未登录 128k，会员可用无损"
        case "youtube": return "只播视频曲目，不做替代"
        case "gequbao": return "最后的兜底，网页播放 128k"
        default: return info.name
        }
    }

    private func bindingRow(icon: String, title: String, detail: String, locked: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(Theme.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.secondaryLabel)
            }
            Spacer(minLength: 4)
            if locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.secondaryLabel)
            }
        }
    }

    private func customSheet() -> some View {
        NavigationView {
            Form {
                Section {
                    TextField("名称", text: $customName)
                    TextField("解析接口模板", text: $customTemplate)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                } footer: {
                    Text("占位符：{title} {artist} {duration}")
                }
            }
            .navigationTitle("添加音源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { activeSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        prefs.addCustom(name: customName, template: customTemplate)
                        activeSheet = nil
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func actionText(_ info: SourcePrefs.SourceInfo) -> String {
        let signed = prefs.cookie(info.id) != nil
        if info.login == .verify {
            return signed ? "已验证" : "去验证"
        }
        if signed { return "已登录" }
        return info.login == .required ? "登录" : "登录（可选）"
    }

    private func statusText(_ info: SourcePrefs.SourceInfo) -> String {
        if info.id == "flachi" { return "flac.music.hi.cn · 无需登录" }
        let signed = prefs.cookie(info.id) != nil
        switch info.login {
        case .none:
            return "无需登录"
        case .required:
            return signed ? "已登录 · 可用无损" : "未登录 · 仅 128k"
        case .optional:
            if info.id == "youtube" {
                return signed ? "已登录" : "未登录 · 仍可播放"
            }
            return signed ? "已登录 · 可用无损" : "未登录 · 可用 320k"
        case .verify:
            return signed ? "已验证 · 可取直链" : "未验证 · 可能被拦"
        }
    }
}

/// 艺人绑定编辑：增删「某艺人 → 唯一源」规则。源目前固定歌曲宝（用户的主要场景），
/// 界面上展示为可选项以便将来扩展，值只用 gequbao。
struct ArtistBindingEditView: View {
    @State private var newArtist = ""
    private var bindings: [String: String] { SourceRouting.artistBindings }

    var body: some View {
        List {
            Section {
                ForEach(bindings.sorted(by: { $0.key < $1.key }), id: \.key) { artist, source in
                    HStack {
                        Text(artist).font(.system(size: 15))
                        Spacer()
                        Text(SourceNames.label(source))
                            .font(.system(size: 13))
                            .foregroundColor(Theme.secondaryLabel)
                    }
                }
                .onDelete { offsets in
                    let keys = bindings.sorted(by: { $0.key < $1.key }).map(\.key)
                    offsets.map { keys[$0] }.forEach(SourceRouting.removeArtist)
                }
            } header: {
                Text("固定艺人")
            } footer: {
                Text("这些歌手的歌固定用指定音源。在下面输入名字即可添加。")
            }

            Section {
                HStack {
                    TextField("艺人名", text: $newArtist)
                    Button("添加") {
                        SourceRouting.addArtist(newArtist)
                        newArtist = ""
                    }
                    .disabled(newArtist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("艺人绑定")
        .navigationBarTitleDisplayMode(.inline)
    }
}
