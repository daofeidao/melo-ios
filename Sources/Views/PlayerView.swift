import SwiftUI
import UIKit

struct PlayerView: View {
    /// A 方案（sheet）下为 true：此时禁用自定义下滑手势，让系统原生可交互 dismiss 接管；
    /// B 方案（overlay）下为 false：用自定义 DragGesture 做卡片下滑。
    var sheetMode: Bool = false

    @EnvironmentObject private var player: PlayerEngine
    /// 进度（elapsed / buffered）单独观察：列表和播放器分开，避免每 0.5 秒整页重算
    @ObservedObject private var clockModel = PlayerEngine.shared.progressClock
    @EnvironmentObject private var library: Library
    /// 收起播放页。现在 iOS 与 Mac 统一走 overlay（叠在 TabView 上），
    /// 不要用 @Environment(\.dismiss) —— overlay 模式下它什么都不会做。
    private func close() {
        player.opensFullPlayer = false
    }

    /// 播放页入场/退场：overlay 方案没有系统 fullScreenCover 转场，
    /// 用 offset 从屏幕底部滑入/滑出补上，和 Apple Music 一致。
    @State private var appeared = false

    @State private var artwork: UIImage?
    /// CPU 预模糊的封面小图，做播放页背景（Mac 上避免 GPU 大半径模糊崩溃）
    @State private var blurredArtwork: UIImage?
    /// 封面主色：给模糊背景打底，让整体色调跟专辑封面一致（磨砂半透的关键）
    @State private var dominantColor: Color = Color(hex: 0x2A2A2E)
    @State private var offset: CGFloat = 0
    /// 左边缘右滑关闭时的水平位移（跟手）
    @State private var horizontalOffset: CGFloat = 0
    /// 左边缘右滑关闭开关（设置里手动开启，默认关）
    @AppStorage("melo.swipeBackClose") private var swipeBackClose = false
    /// iOS 15 上同一视图叠两个 .sheet 会互相顶掉，统一用一个 enum 驱动
    @State private var activeSheet: PlayerSheet?
    /// 浮层里下滑关闭时会和播放页的「下滑收起」同时识别，用短时间窗屏蔽后者
    @State private var swipeGuardUntil = Date.distantPast
    /// Mac Catalyst 上 sheet 里的 NavigationView 会自己重新解析系统外观，
    /// 弹出瞬间先按系统画一帧、再按 preferredColorScheme 画一帧 —— 表现为明暗来回闪。
    /// 从根视图环境读到当前 scheme 后显式传给 sheet，钉死它，不再闪。
    @Environment(\.colorScheme) private var colorScheme
    @State private var showLyrics = false
    /// 歌曲宝被 Cloudflare 风控时显示「完成验证」按钮，可观察
    @StateObject private var verifyState = GequbaoVerificationState.shared
    /// 缓存下载进度（正在下的那首才有值）
    @ObservedObject private var audioCache = AudioCache.shared

    enum PlayerSheet: String, Identifiable {
        /// 播放历史 + 待播清单，同一个浮层里分段切换
        case library
        /// 音源与音质
        case sources
        /// 歌曲宝人机验证（在 App 内 WebView 完成）
        case verify

        var id: String { rawValue }
    }
    @State private var lyrics: [LyricLine] = []
    @State private var lyricsLoading = false

    /// 键盘快捷键载体（Mac）：零尺寸、不可点，只负责注册 key command
    private var keyboardShortcuts: some View {
        ZStack {
            Button { player.previous() } label: { Image(systemName: "chevron.left").opacity(0) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button { player.next() } label: { Image(systemName: "chevron.right").opacity(0) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button { player.toggle() } label: { Image(systemName: "playpause").opacity(0) }
                .keyboardShortcut(.space, modifiers: [])
            // 有些输入法/焦点状态下无修饰键会被吃掉，再给一套 ⌘←/⌘→ 兜底
            Button { player.previous() } label: { Image(systemName: "chevron.left").opacity(0) }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
            Button { player.next() } label: { Image(systemName: "chevron.right").opacity(0) }
                .keyboardShortcut(.rightArrow, modifiers: [.command])
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }

    var body: some View {
        ZStack {
            // 播放页打开时是全屏不透明卡片；下滑过程中整张卡片跟手下移，
            // 底下实时透出 RootView（现在是 overlay 叠在 TabView 上，不再有黑底）。
            background
            GeometryReader { proxy in
                // A 方案下 sheet 被拉到贴顶，容器比「系统原本的 .large 高度」高了
                // player.sheetTopExtra。内容必须按原高度排，否则封面会跟着顶边上移。
                let usableHeight = max(1, proxy.size.height - (sheetMode ? player.sheetTopExtra : 0))
                let artSide = min(proxy.size.width - 56, usableHeight * 0.44, 430)

                VStack(spacing: 0) {
                    // 顶部横条只在 B 方案（overlay 卡片）显示，当视觉把手用。
                    // A 方案（sheet）下系统已经用 prefersGrabberVisible=false 去掉了
                    // grabber，这里再画一个就多出一条 + 上下留白，正是「顶部空白」的来源。
                    // Apple Music 播放页顶部没有横条，内容从状态栏区域直接开始。
                    if !sheetMode {
                        Capsule()
                            .fill(Color.white.opacity(0.32))
                            .frame(width: 36, height: 5)
                            .padding(.top, 10)

                        Spacer(minLength: 12)
                    }

                    if showLyrics {
                        lyricsView(side: artSide)
                    } else {
                        artworkView(side: artSide)
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.22)) { showLyrics = true }
                            }
                    }

                    Spacer(minLength: 16)

                    if let track = player.currentTrack {
                        titleBlock(track)
                        if player.isLoading {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text(L("Loading…"))
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            .padding(.top, 6)
                        }
                        Spacer().frame(height: 26)
                        if player.errorText != nil {
                            errorLine
                                .padding(.bottom, 8)
                        }
                        // 歌曲宝被 Cloudflare 风控：直接在播放页给「完成验证」入口，
                        // 点开 App 内 WebView 过验证，回来后重试即可，不用去浏览器折腾。
                        if verifyState.needsVerification {
                            Button {
                                activeSheet = .verify
                            } label: {
                                HStack(spacing: 0) {
                                    Text(L("Gequbao requires a human verification. Tap to finish it inside the app."))
                                        .font(.system(size: 12))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(L("Verify Now") + " ›")
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.accent)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Color.black.opacity(0.3))
                                .cornerRadius(8)
                            }
                            .padding(.horizontal, 4)
                            .padding(.bottom, 8)
                        }
                        progressBlock
                        Spacer().frame(height: 22)
                        controlsBlock
                        Spacer(minLength: 26)
                        bottomBar
                    } else {
                        Text(L("Nothing Playing"))
                            .foregroundColor(.white.opacity(0.7))
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity)
                // 关键：把内容推回「系统原本 sheet 高度」下的位置。
                // 顶部多出来的这一段（sheet 被拉满的部分）留给背景，视觉上是背景向上
                // 延长，封面/标题/控制区全部保持原位置不动。
                .padding(.top, sheetMode ? player.sheetTopExtra : 0)
            }
            // A 方案（sheet）下内容要贴顶：sheet 默认会给内容套一层顶部安全区，
            // 导致封面/标题整体下移，顶部露出一条「背景铺满但内容空白」的带子。
            // 这里显式忽略顶部安全区，让 VStack 从状态栏区域直接开始（Apple Music 同款）。
            .ignoresSafeArea(edges: sheetMode ? .top : [])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        // 播放页卡片 transform：下滑时整张卡片跟手下移 + 轻微缩放 + 顶部圆角，
        // 和 Apple Music 一致 —— 播放页像一张卡片，滑下去时底下页面实时透出。
        // 入场：appeared 为 false 时从屏幕底滑入（overlay 没有系统转场）。
        // 注意不要用 compositingGroup：它会把整页合成一张位图逐帧重绘，
        // 拖动时每一帧都重新合成整张播放页（模糊底图/歌词/进度条），手感发涩不跟手。
        //
        // 水平方向：左边缘右滑关闭时的跟手位移，同时轻微降低不透明度，
        // 让底下页面像系统返回手势那样"透出来"。
        .offset(x: horizontalOffset,
                y: (appeared ? max(0, offset) : Self.dismissOffset))
        .opacity(appeared ? (horizontalOffset > 0
                             ? max(0.55, 1 - horizontalOffset / 600)
                             : 1) : 1)
        .scaleEffect(1.0 - min(0.12, max(0, offset) / 3200.0))
        .clipShape(
            RoundedRectangle(
                cornerRadius: appeared ? min(20, max(0, offset) / 30.0) : 20,
                style: .continuous
            )
        )
        // Mac 上要能用键盘控制：空格 播放/暂停、左右方向键 切歌。
        // 用零尺寸不可见按钮承载 keyboardShortcut —— Catalyst 会把它转成
        // 系统的 UIKeyCommand；只在播放页挂，不会抢搜索框里的空格。
        .overlay(keyboardShortcuts, alignment: .topLeading)
        // A 方案（sheet）下：不挂自定义下滑手势，交给系统原生可交互 dismiss。
        // 竖向手势：只负责下滑关闭（跟手下移 + 卡片缩放/圆角）。
        // 横向「左缘右滑关闭」交给 UIKit 的 UIScreenEdgePanGestureRecognizer（见 EdgeSwipeBack）——
        // SwiftUI 手势要和页面里大量 Button/滚动竞争，容易被吞掉，滑了没反应。
        // 这里只处理「更竖」的方向，横向一律不接管，避免和边缘手势重复。
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .onChanged { value in
                    // 开了「左边缘右滑关闭」就不再接管下滑：两种关闭方式互斥，
                    // 避免一个手势同时触发两套关闭逻辑（也避免误滑把页面拉走）。
                    guard !swipeBackClose else { return }
                    guard activeSheet == nil, Date() >= swipeGuardUntil else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    // 横向占优时直接让位给边缘手势
                    guard dy > 0, abs(dy) >= abs(dx) else { return }
                    var t = Transaction()
                    t.animation = nil
                    t.disablesAnimations = true
                    withTransaction(t) { offset = dy }
                }
                .onEnded { value in
                    guard !swipeBackClose else { return }
                    guard activeSheet == nil, Date() >= swipeGuardUntil else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard dy > 0, abs(dy) >= abs(dx) else { return }
                    // 下滑关闭：位移或预测位移过阈值就走，否则弹簧回弹
                    if dy > 140 || value.predictedEndTranslation.height > 280 {
                        withAnimation(.easeIn(duration: 0.22)) {
                            offset = Self.dismissOffset
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            close()
                            offset = 0
                            appeared = false
                        }
                    } else {
                        // 回弹曲线贴近系统 sheet：稍慢一点的 spring、几乎不震荡
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.92)) {
                            offset = 0
                        }
                    }
                }
        )
        // 左缘右滑关闭：UIKit 窗口级边缘手势（和系统返回手势同源，识别最可靠）。
        .background(
            EdgeSwipeBack(enabled: swipeBackClose) { dx in
                guard activeSheet == nil, Date() >= swipeGuardUntil else { return }
                var t = Transaction()
                t.animation = nil
                t.disablesAnimations = true
                withTransaction(t) { horizontalOffset = dx }
            } onEnded: { dx, predicted in
                guard activeSheet == nil, Date() >= swipeGuardUntil else { return }
                let width = UIScreen.main.bounds.width
                if dx > width / 3 || predicted > width * 0.6 {
                    // 过关：顺着方向滑出屏幕，同时透明度降到最低让底层透出
                    withAnimation(.easeOut(duration: 0.24)) {
                        horizontalOffset = width
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                        close()
                        horizontalOffset = 0
                        appeared = false
                    }
                } else {
                    // 回弹：曲线贴近系统返回手势（略带回弹、不震荡）
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                        horizontalOffset = 0
                    }
                }
            }
        )
        .onAppear {
            // 入场动画：仅 B 方案（overlay）需要 —— overlay 没有 fullScreenCover 的系统转场。
            // A 方案（sheet）下系统自带从底部滑入的转场，不要再自己加 offset 动画。
            if !sheetMode {
                offset = 0
                appeared = false
                // 入场用 spring：和系统 sheet 从底部弹起的曲线一致，比 easeOut 自然
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    appeared = true
                }
            } else {
                appeared = true
                offset = 0
            }
        }
        #if targetEnvironment(macCatalyst)
        // Mac 不用系统 .sheet：Catalyst 的 sheet 是独立 presentation，会把主窗口变成
        // 非活跃态（左上角红绿灯变灰），且卡片外的点击传不进来，点界外关不掉。
        // 改成自己的全屏浮层：暗化背景点一下就关，卡片尺寸随窗口自适应，没有失活问题。
        .overlay {
            // 尺寸随窗口走：Mac 大窗口 / 车机 / 平板不再固定 560×600，
            // 手机（窄窗口）依然按 0.72 缩到合适宽度。
            GeometryReader { geo in
                if let sheet = activeSheet {
                    ZStack {
                        Color.black.opacity(0.55)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture { activeSheet = nil }
                        sheetContent(sheet)
                            .environment(\.meloSheetClose, { activeSheet = nil })
                            .frame(
                                maxWidth: min(760, max(420, geo.size.width * 0.72)),
                                maxHeight: min(780, max(420, geo.size.height * 0.82))
                            )
                            .background(Color(hex: 0x1C1C1E))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: Color.black.opacity(0.45), radius: 24, y: 10)
                            .padding(32)
                    }
                    .transition(.opacity)
                    .zIndex(1000)
                }
            }
        }
        #else
        // iOS 内部浮层（音源/清单）：统一走系统 sheet，和 4.4.5 一致。
        //
        // 之前这里被拆成了「A 方案 → 自绘 overlay / B 方案 → 系统 sheet」两支，
        // 结果 A 方案下自绘 overlay 根本没有下拉关闭（只写了点遮罩关闭），
        // 造成「开了系统动画后清单/音源拖不下去」。系统 sheet 自带下拉，
        // 播放页本身是 sheet 时在其上再叠一层也没有问题（4.4.5 已验证），
        // 所以这里不再按方案分支。
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
        }
        #endif
        .task(id: player.currentTrack?.id) {
            await loadArtwork()
            await loadLyrics()
        }
        // Mac 全局双指手势：下滑时先关浮层（不是关播放页）
        .onReceive(NotificationCenter.default.publisher(for: .meloCloseSheet)) { _ in
            activeSheet = nil
        }
        .onChange(of: activeSheet) { newValue in
            player.sheetOpen = (newValue != nil)
            // 通知 SheetDetentBridge：内部浮层开/关时临时禁用/恢复系统 sheet 的
            // 可交互 dismiss，避免下拉清单穿透到播放页把它一起关掉。
            NotificationCenter.default.post(name: .meloInnerSheetToggle, object: (newValue != nil))
        }
        .onReceive(NotificationCenter.default.publisher(for: .meloOpenPlayerSource)) { _ in
            // Mac 两指上滑（鼠标在中/右区域）打开「播放源」面板
            activeSheet = .sources
        }
        .onReceive(NotificationCenter.default.publisher(for: .meloOpenPlayerLibrary)) { _ in
            // Mac 两指上滑（鼠标在左侧区域）打开「播放清单」面板
            activeSheet = .library
        }
        .onDisappear {
            offset = 0
        }
    }

    /// 播放页浮层内容（Mac 用自定义 overlay、iOS 用系统 sheet，共用这一份）。
    @ViewBuilder
    private func sheetContent(_ sheet: PlayerSheet) -> some View {
        Group {
            switch sheet {
            case .library:
                PlayerLibrarySheet()
                    .environmentObject(player)
            case .sources:
                PlayerSourceSheet()
                    .environmentObject(player)
            case .verify:
                if let info = SourcePrefs.shared.builtIn.first(where: { $0.id == "gequbao" }) {
                    WebLoginView(platform: info)
                }
            }
        }
        // 播放页本身是随封面生成的深色背景，面板必须跟它一致。
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    // MARK: - Pieces

    private var background: some View {
        ZStack {
            // 封面主色打底：模糊图边缘/透明处透出的是专辑色，而不是死灰或纯黑，
            // 这正是「磨砂半透、和专辑相关」的底层色调。
            dominantColor.saturation(0.85)

            if let blurred = blurredArtwork {
                // CPU 预模糊的小图拉伸铺满：随专辑封面变化，GPU 零模糊开销。
                // 2011 HD3000 无 Metal，实时大半径 blur 会让渲染进程崩，故不用 .blur()。
                GeometryReader { proxy in
                    Image(uiImage: blurred)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(0.9)   // 透一点主色出来，避免整块糊死
                }
                // 分段遮罩：顶部略压（状态栏/返回键可读）、中部少压（透出专辑色）、
                // 底部加深（歌词和控件文字可读）。比原来一刀切的 48% 黑更通透。
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.34),
                        Color.black.opacity(0.16),
                        Color.black.opacity(0.30),
                        Color.black.opacity(0.62),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Color(hex: 0x3A3A3C), Color(hex: 0x0A0A0B)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }

    private func artworkView(side: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
            if let artwork = artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.25))
                    .foregroundColor(.white.opacity(0.35))
            }
            // 受保护视频走的是「视频+音频」合体流，画面本来就在里面：
            // 直接铺在封面上，用户看到的是原视频而不是一张静止封面。
            // 纯音频流不会走到这里（showsVideo 为假），保持原样。
            if player.showsVideo {
                VideoSurface(player: player.avPlayer)
                    .frame(width: side, height: side)
                    .transition(.opacity)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
        .scaleEffect(player.isPlaying ? 1 : 0.94)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: player.isPlaying)
        .animation(.easeInOut(duration: 0.28), value: player.showsVideo)
    }

    private var currentLine: Int {
        guard !lyrics.isEmpty else { return 0 }
        let time = clockModel.elapsed + 0.2
        var result = 0
        for (index, line) in lyrics.enumerated() where line.time <= time {
            result = index
        }
        return result
    }

    private func lyricsView(side: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    if lyricsLoading {
                        ProgressView()
                            .padding(.top, 60)
                    } else if lyrics.isEmpty {
                        Text(L("No lyrics for this song"))
                            .font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                            .padding(.top, 60)
                            .padding(.horizontal, 16)
                    } else {
                        ForEach(Array(lyrics.enumerated()), id: \.element.id) { index, line in
                            Text(line.text)
                                .font(.system(size: 15, weight: index == currentLine ? .semibold : .regular))
                                .foregroundColor(.white.opacity(index == currentLine ? 0.98 : 0.45))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .id(index)
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .onChange(of: currentLine) { value in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
        }
        .frame(width: side, height: side)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.22)) { showLyrics = false }
        }
    }

    private func loadLyrics() async {
        guard let track = player.currentTrack else {
            await MainActor.run {
                lyrics = []
                lyricsLoading = false
            }
            return
        }
        await MainActor.run {
            lyrics = []
            lyricsLoading = true
        }
        let lines = await LyricsLoader.load(for: track)
        await MainActor.run {
            lyrics = lines
            lyricsLoading = false
        }
    }

    private func titleBlock(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    // 点艺名进艺人页：发全局通知让 RootView 切回「现在就听」并推栈。
                    // 以前只设 ArtistRouter.pending，但跳板藏在「现在就听」里——
                    // 从搜索/资料库打开播放页时关掉后回的是那个 tab，跳板根本不消费，
                    // 表现就是「点了没反应」。
                    Button {
                        let first = track.artist
                            .components(separatedBy: CharacterSet(charactersIn: ",，、/&"))
                            .first?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? track.artist
                        let name = first.isEmpty ? track.artist : first
                        // 先关播放层，等 fullScreenCover 的 dismiss 动画走完再通知 RootView
                        // 切 tab + 推艺人页。太早通知会和 dismiss 竞争，表现成「点了没反应」，
                        // 艺人页其实推到了「现在就听」，只是当时看不见。
                        close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            NotificationCenter.default.post(
                                name: .meloOpenArtist,
                                object: nil,
                                userInfo: ["name": name]
                            )
                        }
                    } label: {
                        Text(track.artist)
                            .font(.system(size: 18))
                            .foregroundColor(.white.opacity(0.58))
                            .lineLimit(1)
                    }
                    .buttonStyle(PlainButtonStyle())
                    // 一次性反馈：正在缓存 / 刚失败（3.5 秒后自动消失）。
                    // 「已缓存」不写文字，图标变实心红就够了
                    if player.cacheBusy {
                        Text(L("Caching…"))
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                            .padding(.top, 2)
                    } else if let message = player.cacheMessage {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.accent)
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    library.toggleFavorite(track)
                } label: {
                    Image(systemName: library.isFavorite(track) ? "heart.fill" : "heart")
                        .font(.system(size: 19))
                        .foregroundColor(library.isFavorite(track) ? Theme.accent : .white.opacity(0.85))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(PlainButtonStyle())
                // 缓存：和收藏同一档的小图标，就摆在收藏右边。
                // 只保留这一个入口 —— 别再额外加「下载」按钮，同一件事两个按钮只会让人犹豫。
                Button {
                    player.cacheCurrent()
                } label: {
                    cacheButton(track)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 28)
    }

    /// 缓存按钮：不额外占一行进度条，就用按钮本身表示进度 ——
    /// 下载中红色沿圆周走一圈，下完红色填满整个图标。
    @ViewBuilder
    private func cacheButton(_ track: Track) -> some View {
        let cached = player.isCached(track)
        let progress = audioCache.progress(for: track)

        ZStack {
            if let progress, !cached {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 2)
                    .frame(width: 28, height: 28)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Theme.accent,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .frame(width: 28, height: 28)
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
            } else {
                Image(systemName: cached ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 19))
                    .foregroundColor(cached ? Theme.accent : .white.opacity(0.85))
            }
        }
        .animation(.easeOut(duration: 0.25), value: progress)
        .animation(.easeOut(duration: 0.25), value: cached)
    }

    private var progressBlock: some View {
        VStack(spacing: 2) {
            Scrubber(progress: player.progress, buffered: clockModel.buffered) { value in
                player.seek(to: value * max(player.duration, 1))
            }
            HStack {
                Text(Self.clock(clockModel.elapsed))
                Spacer()
                Text("-" + Self.clock(max(0, player.duration - clockModel.elapsed)))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.white.opacity(0.55))
            .monospacedDigit()
        }
        .padding(.horizontal, 26)
    }

    private var controlsBlock: some View {
        HStack(spacing: 30) {
            Button {
                player.isShuffle.toggle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(player.isShuffle ? Theme.accent : .white.opacity(0.85))
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(PlainButtonStyle())

            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 44)
            }
            .buttonStyle(PlainButtonStyle())

            Button {
                player.toggle()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 74, height: 74)
                    if player.isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32))
                            .foregroundColor(.white)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
            }
            .buttonStyle(PlainButtonStyle())

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 44)
            }
            .buttonStyle(PlainButtonStyle())

            Button {
                player.repeatMode = player.repeatMode.next
            } label: {
                Image(systemName: player.repeatMode.symbolName)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(player.repeatMode == .off ? .white.opacity(0.85) : Theme.accent)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    /// 播放失败提示：固定一行，不放按钮、横线、候选列表。
    /// 能播的版本统一进「播放源」面板，避免把进度条和播放键往下顶。
    private var errorLine: some View {
        Button {
            activeSheet = .sources
        } label: {
            HStack(spacing: 5) {
                Text("△")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                Text(L("Playback failed"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                Text(L("No exact match. Open Playback Source to see playable versions of this song."))
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.68))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.30))
            )
        }
        .buttonStyle(PlainButtonStyle())
        .padding(.horizontal, 20)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                // 左下角：音源 + 音质。和安卓一致：时钟图标 = 音乐源。
                Button {
                    activeSheet = .sources
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 17))
                        .foregroundColor(player.preferredSource == nil ? .white.opacity(0.85) : Theme.accent)
                        .frame(width: 72, height: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())

                Spacer()

                // 右下角：播放历史 / 待播清单。和安卓一致：三条横线 = 播放列表。
                // 收起播放页不再单独放按钮，统一用下拉手势（以及系统 sheet 自带的下拉）。
                Button {
                    activeSheet = .library
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 72, height: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, Layout.safeBottom > 0 ? 6 : 16)
        }
    }

    // MARK: - Helpers

    /// 播放页滑出屏幕的位移：一个足够大的值，任何设备/窗口都够用。
    /// 不读 UIScreen.main.bounds.height —— Catalyst 上它可能返回 0，导致滑不动。
    private static let dismissOffset: CGFloat = 2000

    private func loadArtwork() async {
        guard let urlString = player.currentTrack?.artwork, let url = URL(string: urlString) else {
            await MainActor.run { artwork = nil; blurredArtwork = nil }
            return
        }
        let image: UIImage?
        if let cached = ImageLoader.shared.cached(for: url) {
            image = cached
        } else {
            image = await ImageLoader.shared.image(for: url)
        }
        // 封面、模糊背景、主色一起更新；都在后台线程算，CPU 上几毫秒完成，不卡 UI
        let bg = image.flatMap { CoverBlur.blurred($0) }
        let tint = image.map { ColorExtractor.averageColor(of: $0) }
        Diagnostics.mark("artwork bg=\(bg == nil ? "nil" : "ok") size=\(image?.size.width ?? 0)x\(image?.size.height ?? 0) tint=\(tint == nil ? "nil" : "ok")")
        await MainActor.run {
            artwork = image
            blurredArtwork = bg
            if let tint { dominantColor = tint }
        }
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}

/// 面板的关闭动作注入：Mac 上播放源等面板改用自定义浮层（不用系统 sheet），
/// 面板内部的「关闭」按钮通过这个环境值关闭，而不是 @Environment(\.dismiss)。
struct MeloSheetCloseKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var meloSheetClose: (() -> Void)? {
        get { self[MeloSheetCloseKey.self] }
        set { self[MeloSheetCloseKey.self] = newValue }
    }
}
