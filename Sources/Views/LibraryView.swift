import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var store: PlaylistStore
    @ObservedObject private var localMusic = LocalMusicStore.shared

    @State private var showImport = false
    @State private var showSettings = false

    /// 底部「资料库」重选时把导航栈拆回根界面（歌单详情 / 设置页在栈里也一并退掉）
    @ObservedObject private var coordinator = LibraryCoordinator.shared

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        showImport = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(Theme.accent)
                            Text(L("Import Playlist"))
                                .foregroundColor(Theme.accent)
                            Spacer()
                        }
                    }

                    ForEach(store.playlists) { playlist in
                        NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                            PlaylistRow(playlist: playlist)
                        }
                    }
                } header: {
                    Text(L("My Playlists"))
                }

                Section {
                    NavigationLink(destination: LocalMusicView()) {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundColor(Theme.accent)
                            Text(L("Local Music"))
                            Spacer()
                            Text("\(localMusic.songs.count)")
                                .foregroundColor(Theme.secondaryLabel)
                        }
                    }
                } header: {
                    Text(L("My Music"))
                } footer: {
                    Text(L("Favorites and history live on the Listen Now page; this page keeps your imported files."))
                }

                if store.playlists.isEmpty {
                    EmptyHint(
                        symbol: "heart",
                        title: L("Your library is empty"),
                        message: L("Import a playlist link, or add audio files to Local Music.")
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(L("Library"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: SettingsView()) {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showImport) {
                ImportPlaylistView()
            }
            #if !targetEnvironment(macCatalyst)
            // iOS：在列表顶部继续向下拉，打开设置 —— 和右上角齿轮进的是同一个页面（导航栈推入）。
            // 只用「自己的那条列表」：找不到自己的 UIScrollView 就放弃重试，绝不退化成全窗口搜索
            // （那会把设置页自己的列表也绑上，出现在设置页里下拉又开一层的老问题）。
            .background(TopPullDetector { showSettings = true })
            #endif
            // Mac 两指下滑打开设置：由全局手势层发通知（能真正区分双指）
            .onReceive(NotificationCenter.default.publisher(for: .meloOpenSettings)) { _ in
                showSettings = true
            }
            // 程序化入栈：下拉 / 双指手势 / 烟测都走这一条，和齿轮按钮完全同一个页面，
            // 不再额外生成 sheet 那种「可下拉关闭、非全屏」的二级页。
            .background(
                NavigationLink(isActive: $showSettings) {
                    SettingsView()
                } label: {
                    EmptyView()
                }
                .hidden()
            )
            .onAppear {
                if SmokeTest.opensImport {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        showImport = true
                    }
                }
                if SmokeTest.opensSettingsPage {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        showSettings = true
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .id(coordinator.resetToken)
    }
}

private enum AboutPage: String, Identifiable {
    case changelog
    case dataSources

    var id: String { rawValue }
}

struct SettingsView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @AppStorage("melo.appearance") private var appearance: String = AppearanceMode.system.rawValue
    @AppStorage(AudioCache.enabledKey) private var cacheAudio = true
    @AppStorage(AudioCache.limitKey) private var cacheLimitMB = AudioCache.defaultLimitMB
    @AppStorage(AudioCache.neverEvictKey) private var cacheNeverEvict = true
    @AppStorage(VolumeShortcut.enabledKey) private var volumeSkipEnabled = true
    @AppStorage(VolumeShortcut.plusIsPreviousKey) private var volumePlusPrevious = true
    /// 下拉触发距离可选项（pt）
    private static let pullDistanceOptions = [60, 70, 80, 90, 100, 110, 120, 140, 160, 180, 200]
    @State private var pullDistanceText = ""
    @State private var volumeMinText = ""
    @State private var volumeMaxText = ""

    /// 把下拉触发距离写回设置：40–300pt
    private func commitPullDistance() {
        guard pullDistanceText.count >= 2, let v = Int(pullDistanceText) else { return }
        pullToSettingsDistance = min(max(v, 40), 300)
    }

    /// 把输入框里的毫秒数写回设置：
    /// 最短不低于 80、最长不超过 900；两者相等或倒挂时把最长抬到「最短 + 50」。
    private func commitVolumeGap() {
        if let v = Int(volumeMinText), volumeMinText.count >= 2 {
            volumeMinGapMs = min(max(v, VolumeShortcut.minIntervalFloor), VolumeShortcut.maxIntervalCeiling)
        }
        if let v = Int(volumeMaxText), volumeMaxText.count >= 2 {
            volumeMaxGapMs = min(max(v, VolumeShortcut.minIntervalFloor), VolumeShortcut.maxIntervalCeiling)
        }
        if volumeMinGapMs >= volumeMaxGapMs {
            volumeMaxGapMs = min(volumeMinGapMs + 50, VolumeShortcut.maxIntervalCeiling)
        }
    }

    @State private var showPairing = false
    @State private var showPairingScan = false
    @AppStorage("melo.swipeBackClose") private var swipeBackClose = false
    @AppStorage("melo.miniPlayerOpacity") private var miniPlayerOpacity = 0.72
    @AppStorage("melo.artistExpandAll") private var artistExpandAll = false
    @AppStorage(LibraryPullSettings.enabledKey) private var pullToSettingsEnabled = true
    @AppStorage(LibraryPullSettings.distanceKey) private var pullToSettingsDistance = LibraryPullSettings.defaultDistance
    @AppStorage(VolumeShortcut.minIntervalKey) private var volumeMinGapMs = VolumeShortcut.defaultMinMs
    @AppStorage(VolumeShortcut.maxIntervalKey) private var volumeMaxGapMs = VolumeShortcut.defaultMaxMs
    #if targetEnvironment(macCatalyst)
    @AppStorage(MacGestureSettings.horizontalTabs) private var macGestureTabs = true
    @AppStorage(MacGestureSettings.horizontalTracks) private var macGestureTracks = true
    @AppStorage(MacGestureSettings.verticalVolume) private var macGestureVolume = true
    @AppStorage(MacGestureSettings.swipeDismiss) private var macGestureDismiss = true
    @AppStorage(MacGestureSettings.keyboardShortcuts) private var macKeyboardEnabled = true
    @AppStorage(MacGestureSettings.tabSwipeMode) private var macTabSwipeMode = "two-bg"
    @State private var shortcutRefresh = 0   // 重置快捷键后刷新列表
    #endif
    @State private var cacheBytes: Int64 = 0
    @State private var showClearCacheConfirm = false

    // 检查更新
    @State private var checkingUpdate = false
    @State private var updateOffer: AppUpdate.Info?
    @State private var showUpToDate = false
    /// 更新包内建下载：下载完交给系统分享面板（TrollStore 安装 / 存到文件）
    @StateObject private var updater = UpdateDownloader()

    // 备份 / 恢复
    @State private var exporting = false
    @State private var exportDocument: BackupDocument?
    @State private var alertTitle = ""
    @State private var alertText = ""
    @State private var showAlert = false

    // 版本号彩蛋：7 次连点（间隔超过 2.5 秒重新计数）
    /// 两个「关于」页共用一个 sheet：iOS 15 上同一视图叠两个 .sheet 会互相顶掉
    @State private var aboutPage: AboutPage?

    var body: some View {
        List {
            settingsA
            settingsB
            settingsC
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(L("Settings"))
        .navigationBarTitleDisplayMode(.inline)
        #if targetEnvironment(macCatalyst)
        // 全屏覆盖没有下拉手势可关，必须给一个明确的出口
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(L("Done")) { dismiss() }
            }
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .meloDismissSettings)) { _ in
            dismiss()
        }
        .onDisappear { GestureContext.sheetOpen = false }
        .onAppear {
            // 让全局手势层知道「卡片在最上层」：两指手势必须收手，
            // 否则会穿透去切栏目 / 调音量，界面直接卡住。
            GestureContext.sheetOpen = true
            refreshCacheSize()
            if SmokeTest.showsChangelog { aboutPage = .changelog }
            if SmokeTest.showsDataSources { aboutPage = .dataSources }
            if SmokeTest.showsChangelog || SmokeTest.showsDataSources {
                NSLog("SMOKE_ABOUT changelog=\(SmokeTest.showsChangelog) sources=\(SmokeTest.showsDataSources)")
            }
            guard SmokeTest.runsPlaybackTest, DiagnosticsModel.shared.playbackLines.isEmpty else { return }
            Task { await DiagnosticsModel.shared.runPlaybackTest() }
        }
        .onChange(of: cacheLimitMB) { _ in
            // 上限调小后立刻淘汰，不能等下次下载才生效
            AudioCache.shared.enforceLimit()
            refreshCacheSize()
        }
        .confirmationDialog(
            L("Clear audio cache?"),
            isPresented: $showClearCacheConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Clear"), role: .destructive) {
                AudioCache.shared.clear()
                cacheBytes = 0
            }
            Button(L("Cancel"), role: .cancel) {}
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: BackupService.defaultFileName()
        ) { result in
            switch result {
            case .success:
                show(title: L("Backup & Restore"), message: L("Backup saved. Keep it in Files or iCloud Drive."))
            case .failure(let error):
                show(
                    title: L("Backup & Restore"),
                    message: String(format: L("Export failed: %@"), error.localizedDescription)
                )
            }
        }
        // 导入用 UIKit 直接 present 的 UIDocumentPicker：
        // 之前用 .sheet 包 UIDocumentPicker，和同一个 List 上的 .fileExporter /
        // 多个 .alert 在 iOS 15 上会互相顶掉 —— 点「恢复」后选择器弹不出来，
        // 或弹出后选文件没有任何反应（回调被吞）。绕开 SwiftUI 的 sheet 栈，
        // 从当前 window 的顶层 VC 直接 present，稳定可靠。
        .alert(
            updateOffer.map { String(format: L("New version %@"), $0.version) } ?? "",
            isPresented: Binding(
                get: { updateOffer != nil },
                set: { if !$0 { updateOffer = nil } }
            ),
            presenting: updateOffer
        ) { info in
            Button(L("Download")) {
                // 在 App 内直接下载，不跳浏览器；下载完弹系统分享面板
                updater.downloadAndShare(info)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { info in
            Text(String(info.notes.prefix(600)))
        }
        .overlay {
            if case .downloading = updater.phase {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView(value: updater.progress)
                            .frame(width: 180)
                        Text(String(format: L("Downloading %d%%"), Int(updater.progress * 100)))
                            .font(.system(size: 13))
                            .foregroundColor(Theme.secondaryLabel)
                        Button(L("Cancel")) { updater.cancel() }
                            .font(.system(size: 13))
                    }
                    .padding(20)
                    .background(Theme.groupedBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .onChange(of: updater.phase) { phase in
            if case .failed(let message) = phase {
                show(title: L("Download failed."), message: message)
            }
        }
        .alert(L("Up to date"), isPresented: $showUpToDate) {
            Button(L("Done"), role: .cancel) {}
        } message: {
            Text(L("You are on the latest version."))
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button(L("Done"), role: .cancel) {}
        } message: {
            Text(alertText)
        }
        .sheet(item: $aboutPage) { page in
            switch page {
            case .changelog:
                ChangelogView()
            case .dataSources:
                NavigationView {
                    DataSourcesView()
                }
                .navigationViewStyle(StackNavigationViewStyle())
            }
        }
    }

    private func refreshCacheSize() {
        DispatchQueue.global(qos: .utility).async {
            let bytes = AudioCache.shared.size()
            DispatchQueue.main.async { cacheBytes = bytes }
        }
    }

    /// 连点 7 次才打开更新记录。中间停顿超过 2.5 秒就重新计数，
    /// 免得平时误触把页面弹出来。

    private func checkForUpdates() {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        Task {
            updateOffer = await AppUpdate.check(current: AppUpdate.currentVersion)
            checkingUpdate = false
            if updateOffer == nil { showUpToDate = true }
        }
    }


    private func prepareExport() {
        do {
            exportDocument = BackupDocument(data: try BackupService.encoded())
            exporting = true
        } catch {
            show(
                title: L("Backup & Restore"),
                message: String(format: L("Export failed: %@"), error.localizedDescription)
            )
        }
    }

    /// 恢复：从当前 window 顶层 VC 直接 present UIDocumentPicker。
    /// 不再用 SwiftUI 的 .sheet 包裹 —— 它和同 List 上的 .fileExporter 在 iOS 15
    /// 会互相顶掉，表现就是点「恢复」没反应、选文件后回调被吞。
    private func presentRestorePicker() {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.json, .data, .plainText],
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true

        // 用关联对象强持有 delegate，直到选择器被关闭，避免临时对象被释放导致回调丢失。
        // SettingsView 是 struct，闭包直接捕获值拷贝（@State 走引用语义，仍能更新状态）。
        let delegate = RestorePickerDelegate { url in
            self.restore(from: url)
        }
        picker.delegate = delegate
        objc_setAssociatedObject(picker, &RestorePickerDelegateKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        guard let top = Self.topViewController() else {
            show(title: L("Backup & Restore"),
                 message: L("Could not present the file picker."))
            return
        }
        top.present(picker, animated: true)
    }

    /// 找当前 window 最顶层的 VC（能 present 的那个）。
    private static func topViewController(_ base: UIViewController? = nil) -> UIViewController? {
        let root = base
            ?? UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first?.rootViewController
        if let nav = root as? UINavigationController { return topViewController(nav.visibleViewController) }
        if let tab = root as? UITabBarController { return topViewController(tab.selectedViewController) }
        if let presented = root?.presentedViewController { return topViewController(presented) }
        return root
    }

    private func restore(from url: URL) {
        do {
            let summary = try BackupService.restore(from: url)
            show(title: L("Backup & Restore"), message: summary.text)
        } catch {
            show(
                title: L("Backup & Restore"),
                message: String(format: L("Restore failed: %@"), error.localizedDescription)
            )
        }
    }

    private func show(title: String, message: String) {
        alertTitle = title
        alertText = message
        showAlert = true
    }

    /// 设置页分组（58 行）：拆开写，避免单个 body 复杂到
    /// Swift 类型检查器放弃（unable to type-check in reasonable time）。
    @ViewBuilder
    private var settingsA: some View {
            // 音乐源：从彩蛋页提到设置首页。排序 + 开关是日常会用到的，
            // 不该藏在连点七次版本号后面；登录/验证这类低频操作留在子页面里。
            Section {
            NavigationLink(destination: DataSourceSettingsView()) {
                HStack(spacing: 12) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .foregroundColor(Theme.accent)
                    Text("音乐源")
                    Spacer()
                    Text("\(SourcePrefs.shared.orderedBuiltIn.filter { SourcePrefs.shared.isEnabled($0.id) }.count)/\(SourcePrefs.shared.builtIn.count)")
                        .foregroundColor(Theme.secondaryLabel)
                }
            }
            NavigationLink(destination: AdvancedDiagnosticsView()) {
                HStack(spacing: 12) {
                    Image(systemName: "stethoscope")
                        .foregroundColor(Theme.accent)
                    Text("高级诊断")
                    Spacer()
                }
            }
            } header: {
            Text("音乐源")
            }

            // 外观排到最顶：换主题是最常用的设置项（说明文字已按要求去掉）
            Section {
            Picker(L("Appearance"), selection: $appearance) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.label).tag(mode.rawValue)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .labelsHidden()
            HStack {
                Text("播放条透明度")
                Spacer()
                Text(String(format: "%.0f%%", miniPlayerOpacity * 100))
                    .foregroundColor(Theme.secondaryLabel)
                    .font(.system(size: 13, design: .monospaced))
            }
            Slider(value: $miniPlayerOpacity, in: 0...1, step: 0.05)
            } header: {
            Text(L("Appearance"))
            }

            Section {
            Toggle(L("Cache played audio"), isOn: $cacheAudio)
            Toggle("缓存永不清理（听过的都留着）", isOn: $cacheNeverEvict)
                .disabled(!cacheAudio)
            Picker(L("Cache limit"), selection: $cacheLimitMB) {
                Text("200 MB").tag(200)
                Text("500 MB").tag(500)
                Text("1 GB").tag(1024)
                Text("2 GB").tag(2048)
                Text("3 GB").tag(3072)
                Text("5 GB").tag(5120)
            }
            HStack {
                Text(L("Audio cache"))
                Spacer()
                Text(cacheBytes > 0
                     ? ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file)
                     : "—")
                    .foregroundColor(Theme.secondaryLabel)
            }
            Button {
                showClearCacheConfirm = true
            } label: {
                Text(L("Clear audio cache"))
                    .foregroundColor(.red)
            }
            } header: {
            Text(L("Storage"))
            }

    }

    /// 设置页分组（110 行）：拆开写，避免单个 body 复杂到
    /// Swift 类型检查器放弃（unable to type-check in reasonable time）。
    @ViewBuilder
    private var settingsB: some View {
            #if !targetEnvironment(macCatalyst)
            Section {
            Toggle(L("Volume buttons: double-press to skip"), isOn: $volumeSkipEnabled)
                .onChange(of: volumeSkipEnabled) { value in
                    VolumeShortcut.isEnabled = value
                }
            if volumeSkipEnabled {
                Toggle(L("Volume up skips back"), isOn: $volumePlusPrevious)

                // 双击间隔区间：两次按下的间隔必须落在 [最短, 最长] 内才算双击。
                // 太快是手滑连按（容易误切歌），太慢是两次独立的音量调节（会干扰调音量）。
                // 数值由用户自己填：最短不低于 80ms，最长不超过 900ms。
                HStack(spacing: 6) {
                    Text("双击间隔")
                    Spacer()
                    TextField("80", text: $volumeMinText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 54)
                    Text("–").foregroundColor(Theme.secondaryLabel)
                    TextField("300", text: $volumeMaxText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 54)
                    Text("ms").foregroundColor(Theme.secondaryLabel)
                }
                .onAppear {
                    if volumeMinText.isEmpty { volumeMinText = "\(volumeMinGapMs)" }
                    if volumeMaxText.isEmpty { volumeMaxText = "\(volumeMaxGapMs)" }
                }
                .onChange(of: volumeMinText) { _ in commitVolumeGap() }
                .onChange(of: volumeMaxText) { _ in commitVolumeGap() }
            }
            } header: {
            Text(L("Playback"))
            } footer: {
            Text(L("Double-press volume up for the previous track, volume down for the next one. Works while a track is playing; the volume itself is put back where it was.") + "\n两次按键的间隔要落在上面的区间内才算双击：太快是误触，太慢是两次独立的音量调节，都不会切歌。默认 80–300ms，可填 80–900ms。")
            }

            // 打开 App 时自动播放（设置 → 播放）
            StartupPlaySection()


            // 同步：扫一扫（推送）+ 显示二维码（接收）+ 同步哪些项目，三块在同一个 Section
            SyncSection(showPairingScan: $showPairingScan, showPairing: $showPairing)
                .sheet(isPresented: $showPairingScan) { PairingScanView() }
                .sheet(isPresented: $showPairing) { PairingReceiveView() }
            Section {
            Button {
                prepareExport()
            } label: {
                HStack {
                    Text(L("Export Backup"))
                    Spacer()
                    Image(systemName: "square.and.arrow.up")
                        .foregroundColor(Theme.secondaryLabel)
                }
            }
            Button {
                presentRestorePicker()
            } label: {
                HStack {
                    Text(L("Restore from Backup"))
                    Spacer()
                    Image(systemName: "square.and.arrow.down")
                        .foregroundColor(Theme.secondaryLabel)
                }
            }
            } header: {
            Text(L("Backup & Restore"))
            }

            // 艺人页默认展开
            Section {
            Toggle("艺人页默认展开专辑与歌曲", isOn: $artistExpandAll)
            } header: {
            Text("艺人页")
            }


            // 快捷手势设置：资料库下拉打开设置（可开关 + 可调距离）
            Section {
            Toggle("资料库下拉打开设置", isOn: $pullToSettingsEnabled)
            if pullToSettingsEnabled {
                HStack(spacing: 6) {
                    Text("触发距离")
                    Spacer()
                    TextField("120", text: $pullDistanceText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 56)
                    Text("pt").foregroundColor(Theme.secondaryLabel)
                }
                .onAppear {
                    if pullDistanceText.isEmpty { pullDistanceText = "\(pullToSettingsDistance)" }
                }
                .onChange(of: pullDistanceText) { _ in commitPullDistance() }
            }
            Toggle("左边缘右滑关闭播放页", isOn: $swipeBackClose)
            } header: {
            Text("快捷手势设置")
            }
            #endif
    }

    /// 设置页分组（118 行）：拆开写，避免单个 body 复杂到
    /// Swift 类型检查器放弃（unable to type-check in reasonable time）。
    @ViewBuilder
    private var settingsC: some View {

            // 清空最近播放已挪到「现在就听 → 最近播放」标题右侧

            #if targetEnvironment(macCatalyst)
            Section {
            Toggle("播放页左右滑动切歌", isOn: $macGestureTracks)
            Toggle("上下滑动调节音量", isOn: $macGestureVolume)
            Toggle("播放页下滑关闭", isOn: $macGestureDismiss)
            } header: {
            Text("触控板手势")
            } footer: {
            Text("两指快滑（速度够快）才触发，慢滚翻列表不受影响。播放页左右滑切歌；上下滑调系统音量；播放页下滑关闭。")
            }

            Section {
            Picker("切栏目手势", selection: $macTabSwipeMode) {
                Text("两指滑动（避开横向滚动）").tag("two-bg")
                Text("三指滑动").tag("three")
                Text("关闭").tag("off")
            }
            } header: {
            Text("栏目切换")
            } footer: {
            Text("排行榜、喜欢艺人等横向滚动区域会自动避开。「三指滑动」需在 系统设置 → 辅助功能 → 触控板 开启「三指拖移」；若系统手势拦截了三指滑动，请用「两指滑动」模式。")
            }

            Section {
            Toggle("启用键盘快捷键", isOn: $macKeyboardEnabled)
            if macKeyboardEnabled {
                ForEach(ShortcutStore.Action.allCases, id: \.self) { action in
                    ShortcutSettingRow(action: action)
                        .id("\(action.rawValue)-\(shortcutRefresh)")
                }
                Button("恢复默认快捷键") {
                    ShortcutStore.resetAll()
                    shortcutRefresh += 1
                }
                .foregroundColor(.red)
            }
            } header: {
            Text("自定义快捷键")
            } footer: {
            Text("点「修改」后按下想要的组合键即可绑定，Esc 取消。媒体键（F7/F8/F9）始终有效不受影响。")
            }
            #endif


            Section {
            // 版本与检查更新合并成一行：左「版本」、中版本号、右红字「检查更新」。
            // 点左侧文字或版本号仍触发彩蛋（连点 7 次出更新记录），只有点红字才检查更新。
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text(L("Version"))
                    Spacer(minLength: 8)
                    Text("v\(AppUpdate.currentVersion)")
                        .foregroundColor(Theme.secondaryLabel)
                }
                .contentShape(Rectangle())
                // 以前是连点 7 次才出更新记录（彩蛋式入口），用户根本找不到。
                // 现在点一次就进，更新记录里再往下就是高级诊断。
                .onTapGesture { aboutPage = .changelog }

                Button {
                    checkForUpdates()
                } label: {
                    Text(checkingUpdate ? L("Checking…") : L("Check for Updates"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color(hex: 0xE0455E))
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(checkingUpdate)
            }

            HStack {
                Text(L("Author"))
                Spacer()
                Text("张宏亮")
                    .foregroundColor(Theme.secondaryLabel)
            }
            Link(destination: URL(string: "https://github.com/daofeidao/melo-ios")!) {
                HStack {
                    Text(L("Project"))
                    Spacer()
                    Text("github.com/daofeidao/melo-ios")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                }
            }

            } header: {
            Text(L("About"))
            }

            Section {
            Text(L("This app is for personal study only. Please delete the downloaded files within 24 hours. If there is any copyright concern, contact the developer for removal."))
                .font(.system(size: 13))
                .foregroundColor(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            } header: {
            Text(L("Disclaimer"))
            }
    }
}

/// 资料库页「顶部下拉打开设置」检测器。
///
/// 只在资料库这一条列表上监听 contentOffset：找不到自己的 UIScrollView 就一直重试，
/// 绝不退化成「扫描整个窗口找最深的列表」——那正是以前「在设置页里下拉又开一层」的根因。
/// 触发条件：正在拖动、且已经拉到顶部之外超过 90pt；2 秒内只触发一次。
/// 资料库下拉打开设置：可开关、可调触发距离
enum LibraryPullSettings {
    static let enabledKey = "melo.libraryPull.enabled"
    static let distanceKey = "melo.libraryPull.distance"
    static let defaultDistance = 120

    static var enabled: Bool {
        (UserDefaults.standard.object(forKey: enabledKey) as? Bool) ?? true
    }

    static var distance: Double {
        Double((UserDefaults.standard.object(forKey: distanceKey) as? Int) ?? defaultDistance)
    }
}

struct TopPullDetector: UIViewRepresentable {
    let onTrigger: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTrigger: onTrigger) }

    func makeUIView(context: Context) -> UIView {
        let probe = UIView(frame: .zero)
        probe.backgroundColor = .clear
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: UIView, context: Context) {
        context.coordinator.onTrigger = onTrigger
        DispatchQueue.main.async { context.coordinator.attach(to: probe) }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator {
        var onTrigger: () -> Void
        private weak var scrollView: UIScrollView?
        private var observation: NSKeyValueObservation?
        private var attempts = 0
        private var lastFire = Date.distantPast
        /// 最近一次「手指真的在拖」的时刻。松手回弹时 isDragging 已经是 false，
        /// 只靠它判定就会漏掉「拉到阈值后立刻松手」这一瞬间 —— 也就是那个概率性不触发。
        private var lastDragAt = Date.distantPast

        init(onTrigger: @escaping () -> Void) { self.onTrigger = onTrigger }

        func attach(to probe: UIView) {
            // 已经挂在一条仍在窗口上的列表就不再重复挂；
            // 列表被重建（切 tab 回来）时旧引用 window 为 nil，要重新找。
            if observation != nil, let existing = scrollView, existing.window != nil { return }
            // 旧列表离开了窗口：重置重试计数，重新找这一次的列表
            if scrollView?.window == nil { attempts = 0 }
            guard attempts < 24 else { return }
            guard let sv = Self.ownScrollView(from: probe) else {
                attempts += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak probe] in
                    guard let self = self, let probe = probe else { return }
                    self.attach(to: probe)
                }
                return
            }
            scrollView = sv
            observation = sv.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                guard let self = self else { return }
                guard LibraryPullSettings.enabled else { return }

                // 拖动中就一直续期；松手后的回弹阶段还有 0.45s 的判定窗口，
                // 这样「拉到阈值立刻松手」不会被漏掉。
                if scroll.isDragging || scroll.panGestureRecognizer.state == .changed {
                    self.lastDragAt = Date()
                }
                guard Date().timeIntervalSince(self.lastDragAt) < 0.45 else { return }

                // 触发条件看「大标题被拉下来多少」：等于列表被拉出顶部的距离。
                //
                // 上一版把条件堆到四条（距离 + contentSize + 方向 + 冷却），其中
                // contentSize.height > bounds.height 在 SwiftUI 的 List 上并不可靠
                // （内容高度带估算、有时还不等），结果就是完全拉不动 —— 等于功能被删掉。
                // 现在只保留两条必须的：距离够、方向基本垂直。
                let topOffset = -scroll.adjustedContentInset.top
                let pull = topOffset - scroll.contentOffset.y
                let threshold = LibraryPullSettings.distance
                guard pull >= threshold else { return }

                // 方向基本垂直（横向抖动不算）
                let t = scroll.panGestureRecognizer.translation(in: scroll)
                guard abs(t.y) >= abs(t.x) else { return }

                // 冷却从 2 秒缩到 0.8 秒：连续尝试时不会因为上一次而被静默挡住
                if Date().timeIntervalSince(self.lastFire) < 0.8 { return }
                self.lastFire = Date()
                DispatchQueue.main.async {
                    Diagnostics.mark("library pull \(Int(pull))pt >= \(Int(threshold))pt -> open settings")
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    self.onTrigger()
                }
            }
        }

        func detach() {
            observation?.invalidate()
            observation = nil
            scrollView = nil
        }

        /// 只向上找：probe 自身 → 逐层父视图，每层只看直接子视图（最多两代）。
        /// 不扫整棵窗口树，避免把别的页面的列表绑上。
        private static func ownScrollView(from probe: UIView) -> UIScrollView? {
            var node: UIView? = probe
            while let current = node {
                if let sv = current as? UIScrollView { return sv }
                for sub in current.subviews {
                    if let sv = sub as? UIScrollView { return sv }
                    for sub2 in sub.subviews {
                        if let sv = sub2 as? UIScrollView { return sv }
                    }
                }
                node = current.superview
            }
            return nil
        }
    }
}

/// 备份恢复选择器的 delegate：强持有回调闭包。
/// 关联对象（objc_setAssociatedObject）会随 picker 一起存活到关闭，
/// 保证 didPick 回调时 delegate 还在 —— 这是「选文件没反应」的另一处隐患。
private var RestorePickerDelegateKey: UInt8 = 0

private final class RestorePickerDelegate: NSObject, UIDocumentPickerDelegate {
    let onPick: (URL) -> Void
    init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        onPick(url)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
}

/// 「同步」整块：扫一扫（推送）+ 显示二维码（接收）+ 同步哪些项目。
/// 拆成独立 View 有两个原因：主设置页的 List 太长会让 Swift 类型检查超时；
/// 三块内容必须同属一个 Section，才能挨在一起不被其他设置隔断。
private struct SyncSection: View {
    @Binding var showPairingScan: Bool
    @Binding var showPairing: Bool

    @AppStorage("melo.sync.playlists") private var playlists = true
    @AppStorage("melo.sync.albums") private var albums = true
    @AppStorage("melo.sync.recent") private var recent = true
    @AppStorage("melo.sync.favorites") private var favorites = true
    @AppStorage("melo.sync.artists") private var artists = true
    @AppStorage("melo.sync.imported") private var imported = true
    @AppStorage("melo.sync.genres") private var genres = true

    var body: some View {
        Section {
            Button {
                showPairingScan = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "qrcode.viewfinder")
                        .foregroundColor(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("扫一扫（同步到车机）")
                        Text("扫车机/大屏上的二维码，把本机数据推过去")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.secondaryLabel)
                    }
                    Spacer()
                }
            }
            Button {
                showPairing = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "qrcode")
                        .foregroundColor(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("显示二维码（接收）")
                        Text("让其他设备扫码，把数据同步到这台设备")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.secondaryLabel)
                    }
                    Spacer()
                }
            }

            Toggle("收藏的歌单", isOn: $playlists)
            Toggle("收藏的专辑", isOn: $albums)
            Toggle("最近播放", isOn: $recent)
            Toggle("我的收藏", isOn: $favorites)
            Toggle("喜欢的艺人", isOn: $artists)
            Toggle("我导入的歌单", isOn: $imported)
            Toggle("自建分类歌单", isOn: $genres)
        } header: {
            Text("同步")
        }
    }
}

