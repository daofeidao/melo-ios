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
    @State private var showArtistBinding = false
    @State private var customName = ""
    @State private var customTemplate = ""
    /// iOS 16+：交给 ForEach(editActions:) 的绑定数组，拖完写回 SourcePrefs
    @State private var ordered: [SourcePrefs.SourceInfo] = []

    var body: some View {
        List {
            // MARK: 1 音乐源（开关 + 登录 / 验证 + 系统级拖动排序）
            Section {
                // 统一走「该 Section 常驻编辑态 + onMove」：
                // iOS 15/16 都能拖，行右侧会出现系统的拖动把手（≡），按住行也能直接拖。
                // editActions: .move 在部分 16.x 上不出手势，所以不再依赖它。
                ForEach(prefs.orderedBuiltIn) { info in
                    sourceRow(info)
                }
                .onMove { prefs.move(from: $0, to: $1) }
            } header: {
                Text("音乐源")
            } footer: {
                Text("按住任意一行就能拖动调整顺序（行右侧也有拖动把手），不用先点「编辑」。同一首歌有多个音源都能播时，排在前的先用；关掉的音源完全不参与解析。右侧按钮是各平台的登录 / 验证，只影响音质与 VIP 曲目，不改变这里的顺序。")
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
                Button {
                    showArtistBinding = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .foregroundColor(Theme.accent)
                        Text("编辑艺人绑定")
                            .foregroundColor(Theme.accent)
                    }
                    .font(.system(size: 15))
                }
                // 整页常驻编辑态（为了音乐源区能拖动排序）会让 List 里的 Button
                // 默认不响应点击 —— 必须显式用 plain 样式绕过编辑态的点击拦截，
                // 否则「编辑艺人绑定」永远点不开。
                .buttonStyle(.plain)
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
        // editMode 只能挂在 List 上才生效（挂在 Section 上不起作用，前两次就是这么空的）
        .environment(\.editMode, .constant(.active))
        .onAppear { syncOrderFromPrefs() }
        .onChange(of: ordered.map(\.id)) { _ in
            prefs.setOrder(ordered.map(\.id))
        }
        .navigationTitle("音乐源")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showArtistBinding) {
            NavigationView { ArtistBindingEditView() }
                .navigationViewStyle(StackNavigationViewStyle())
        }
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

    /// 一行音源：名称 + 状态、登录按钮、启用开关。三件事合在一行，不再拆成两块。
    private func sourceRow(_ info: SourcePrefs.SourceInfo) -> some View {
        // 编辑态常开：系统会给行加左侧缩进（给拖动把手让位）+ 右侧留把手宽度，
        // 文字就跟着被顶进去、不左对齐。这里用负 leading 把缩进顶回去，
        // 文字真正贴左，按钮和开关收成最小宽度，不再拥挤。
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                    .font(.system(size: 16))
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(statusText(info))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.secondaryLabel)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if info.login != .none {
                Button(actionText(info)) {
                    activeSheet = .webLogin(info)
                }
                .font(.system(size: 13))
                .lineLimit(1)
                .fixedSize()
                .buttonStyle(PlainButtonStyle())
                .foregroundColor(prefs.cookie(info.id) != nil ? Theme.secondaryLabel : Theme.accent)
            }

            Toggle("", isOn: Binding(
                get: { prefs.isEnabled(info.id) },
                set: { prefs.setEnabled(info.id, $0) }
            ))
            .labelsHidden()
            .scaleEffect(0.82)
            .frame(width: 44)
        }
        .listRowInsets(EdgeInsets(top: 7, leading: -16, bottom: 7, trailing: 4))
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

    /// 页面出现时把当前顺序同步到绑定数组
    private func syncOrderFromPrefs() {
        let current = prefs.orderedBuiltIn
        if ordered.map(\.id) != current.map(\.id) { ordered = current }
    }
}

/// 艺人绑定编辑：增删「某艺人 → 唯一源」规则。源可选（默认歌曲宝）。
struct ArtistBindingEditView: View {
    @State private var newArtist = ""
    @State private var newSource = "gequbao"
    private var bindings: [String: String] { SourceRouting.artistBindings }

    /// 可绑定到的源：内置源 + 自定义源，供下拉选择
    private var selectableSources: [(id: String, name: String)] {
        let built = SourcePrefs.shared.builtIn.map { ($0.id, $0.name) }
        let custom = SourcePrefs.shared.customSources.map { ($0.id, $0.name) }
        return built + custom
    }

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
                Text("这些歌手的歌固定用指定音源，播放失败也不会自动换成别的源。")
            }

            Section {
                TextField("艺人名", text: $newArtist)
                    .autocapitalization(.none)
                Picker("使用音源", selection: $newSource) {
                    ForEach(selectableSources, id: \.id) { source in
                        Text(source.name).tag(source.id)
                    }
                }
                Button("添加") {
                    SourceRouting.addArtist(newArtist, source: newSource)
                    newArtist = ""
                }
                .disabled(newArtist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: {
                Text("例如「周杰伦」固定使用歌曲宝。艺人名支持简繁自动归一。")
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("艺人绑定")
        .navigationBarTitleDisplayMode(.inline)
    }
}
