import SwiftUI

struct SearchView: View {
    @State private var query = ""
    @State private var results = SearchResults()
    @State private var loading = false
    @State private var hasSearched = false
    @State private var error: String?
    @State private var pending: Task<Void, Never>?
    @State private var recentSearches: [String] = []
    /// 空态显示内置 + 搜过的艺人；搜索结果页显示本次命中的那几位
    @State private var artists: [String] = ArtistStore.all()
    @State private var matchedArtists: [String] = []
    @State private var youtubeLoaded = false
    @State private var youtubeLoading = false
    @State private var youtubeNote: String?
    @State private var searchGeneration = 0
    @State private var lastQuery = ""
    /// 点歌曲行里的艺人名 → 程序化跳到艺人页（曲目行本身整行是「播放」，艺人名是独立点击）
    @State private var artistNavTarget: String?
    @State private var artistNavActive = false
    /// 新建自定义分类
    @State private var showNewGenre = false
    @ObservedObject private var customGenres = CustomGenres.shared

    @EnvironmentObject private var player: PlayerEngine
    @EnvironmentObject private var library: Library

    /// 监听 RootView 发来的「重选 Search tab」信号；令牌变化即把整条导航栈拆掉、
    /// 回到搜索根界面（兼容搜索 → 艺人 → 专辑 任意深度）。
    @ObservedObject private var coordinator = SearchCoordinator.shared

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                searchField

                if loading {
                    ProgressView()
                        .padding(.top, 40)
                    Spacer()
                } else if let error = error {
                    ErrorBanner(message: error) {
                        Task { await performSearch(query) }
                    }
                    Spacer()
                } else if hasSearched, results.tracks.isEmpty, results.collections.isEmpty, results.domestic.isEmpty, results.domesticCollections.isEmpty, matchedArtists.isEmpty {
                    EmptyHint(
                        symbol: "magnifyingglass",
                        title: L("No results"),
                        message: L("Try another keyword, like an artist or song name.")
                    )
                    Spacer()
                } else if !hasSearched {
                    browseState
                } else {
                    resultList
                }
            }
            .navigationTitle(L("Search"))
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                loadRecentSearches()
                artists = ArtistStore.all()
                // 后台校验艺人宫格的存量：不是真人艺人的（周杰伦微博台 之类）清掉
                Task {
                    await ArtistResolver.pruneSavedArtists()
                    let fresh = ArtistStore.all()
                    await MainActor.run { artists = fresh }
                }
                guard let preset = SmokeTest.searchQuery, query.isEmpty else { return }
                query = preset
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .id(coordinator.resetToken)
        .sheet(isPresented: $showNewGenre) {
            NewGenreSheet { title, queries in
                customGenres.add(title: title, queries: queries)
            }
        }
    }

    private func genreGroupCard(_ title: String, colorIndex: Int) -> some View {
        let colors: [Color] = [
            Color(hex: 0xE0455E), Color(hex: 0x2E7BE0), Color(hex: 0xE08A2E),
            Color(hex: 0x2EA98A), Color(hex: 0x7B5BD6), Color(hex: 0xC24E8F),
            Color(hex: 0x8A6D3B), Color(hex: 0x3B7F8A), Color(hex: 0x6B5BD6), Color(hex: 0xAA5C3C)
        ]
        return Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colors[colorIndex % colors.count].opacity(0.9))
            )
    }

    private func plusGenreCard() -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.secondaryLabel.opacity(0.45),
                              style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.secondaryLabel)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(Theme.secondaryLabel)

            TextField(L("Songs, artists"), text: $query)
                .font(.system(size: 16))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.search)
                .onSubmit {
                    pending?.cancel()
                    Task { await performSearch(query) }
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(Theme.tertiaryLabel)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(UIColor.tertiarySystemFill))
        )
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .onChange(of: query) { value in
            schedule(value)
        }
    }

    private var resultList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // 点歌曲行里的艺人名时，用这个隐藏 NavigationLink 程序化跳转
                NavigationLink(
                    destination: artistDestination,
                    isActive: $artistNavActive
                ) { EmptyView() }
                .hidden()

                // 顺序按用户要求：① 艺人 ② 专辑 ③ 歌曲。歌单是次要信息，挪到歌曲之后。
                if !matchedArtists.isEmpty {
                    artistSection(matchedArtists)
                }

                if !albumCollections.isEmpty {
                    collectionSection(title: L("Albums"), items: albumCollections)
                }

                if !results.domestic.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader(title: L("Songs"))
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.domestic.enumerated()), id: \.offset) { index, track in
                                TrackRow(
                                    track: track,
                                    badge: sourceBadge(track),
                                    onArtistTap: {
                                        artistNavTarget = firstArtist(track.artist)
                                        artistNavActive = true
                                    },
                                    contextArtist: matchedArtists.first
                                ) {
                                    player.play(tracks: results.domestic, startAt: index)
                                }
                                .padding(.horizontal, 16)
                                if index < results.domestic.count - 1 {
                                    Divider().padding(.leading, 76)
                                }
                            }
                        }
                    }
                }

                if !playlistCollections.isEmpty {
                    collectionSection(title: L("Playlists"), items: playlistCollections)
                }

                youtubeSection
            }
            .padding(.top, 4)
            .padding(.bottom, Layout.contentBottomInset)
        }
    }

    private var artistDestination: some View {
        Group {
            if let target = artistNavTarget {
                ArtistDetailView(name: target)
            }
        }
    }

    /// 点歌曲行里的艺人名 → 进艺人页。
    /// 走统一拆分：`孙楠\u0026那英` / `孙楠&那英` 都能取到「孙楠」，
    /// 否则会把整串当成艺人名去查，查不到就落到别人的页面上。
    private func firstArtist(_ artist: String) -> String {
        let primary = ArtistName.primary(artist)
        return primary.isEmpty ? artist : primary
    }

    private var playlistCollections: [MediaCollection] {
        results.domesticCollections.filter { $0.browseId.hasPrefix("netease:playlist:") }
    }

    private var albumCollections: [MediaCollection] {
        results.domesticCollections.filter { $0.browseId.hasPrefix("netease:album:") }
    }

    private func collectionSection(title: String, items: [MediaCollection]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(items) { collection in
                        VStack(alignment: .leading, spacing: 6) {
                            CarouselCard(item: .collection(collection), width: 132)
                            // 收藏按钮放在卡片外面单独一行：放进 NavigationLink 的 label
                            // 里会被整张卡片的点击区域吞掉
                            CollectionSaveButton(collection: collection)
                        }
                        .frame(width: 132, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    /// YouTube 结果默认折叠：不点就不发请求
    @ViewBuilder
    private var youtubeSection: some View {
        if youtubeLoaded {
            if !results.collections.isEmpty {
                collectionSection(title: L("YouTube"), items: results.collections)
            }
            if !results.tracks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: L("Songs"))
                    LazyVStack(spacing: 0) {
                        ForEach(Array(results.tracks.enumerated()), id: \.offset) { index, track in
                            TrackRow(track: track, badge: "YT") {
                                player.play(tracks: results.tracks, startAt: index)
                            }
                            .padding(.horizontal, 16)
                            if index < results.tracks.count - 1 {
                                Divider().padding(.leading, 76)
                            }
                        }
                    }
                }
            }
            if let note = youtubeNote {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.secondaryLabel)
                    .padding(.horizontal, 16)
            }
        } else if hasSearched {
            Button {
                Task { await loadYouTube() }
            } label: {
                HStack(spacing: 8) {
                    Text(youtubeLoading ? L("Loading…") : L("More results from YouTube"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.accent)
                    Spacer(minLength: 0)
                    if youtubeLoading {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.accent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private func schedule(_ value: String) {
        pending?.cancel()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = SearchResults()
            hasSearched = false
            loading = false
            error = nil
            return
        }

        pending = Task {
            try? await Task.sleep(nanoseconds: 420_000_000)
            if Task.isCancelled { return }
            await performSearch(trimmed)
        }
    }

    // MARK: - 空态：按风格浏览

    private var browseState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !recentSearches.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        SectionHeader(title: L("Recent Searches"))
                        ForEach(recentSearches, id: \.self) { term in
                            Button {
                                query = term
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 13))
                                        .foregroundColor(Theme.secondaryLabel)
                                    Text(term)
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.left")
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.tertiaryLabel)
                                }
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }

                artistSection(artists)

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "分类浏览")
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 104), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(Array(HotPlaylists.genres.enumerated()), id: \.element.id) { index, genre in
                            NavigationLink(destination: GenrePlaylistsView(genre: genre)) {
                                genreCard(genre, index: index)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        // 年代 / 中医：平台没有官方分类，按一组关键词搜歌单
                        ForEach(Array(GenreGroup.presets.enumerated()), id: \.element.id) { index, group in
                            NavigationLink(destination: GenreGroupView(group: group)) {
                                genreGroupCard(group.title, colorIndex: index + 6)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        // 用户自建分类
                        ForEach(Array(customGenres.groups.enumerated()), id: \.element.id) { index, group in
                            NavigationLink(destination: GenreGroupView(group: group)) {
                                genreGroupCard(group.title, colorIndex: index + 8)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .contextMenu {
                                Button(role: .destructive) {
                                    customGenres.remove(group)
                                } label: {
                                    Text("删除这个分类")
                                }
                            }
                        }
                        // + 新建分类
                        Button {
                            showNewGenre = true
                        } label: {
                            plusGenreCard()
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 6)
            .padding(.bottom, Layout.contentBottomInset)
        }
    }

    /// Apple Music 式「艺人」区：圆形头像卡片横排、名字居中。空态和结果页共用。
    private func artistSection(_ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: L("Artists"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(names, id: \.self) { name in
                        NavigationLink(destination: ArtistDetailView(name: name)) {
                            artistChip(name)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func artistChip(_ name: String) -> some View {
        let colors: [Color] = [
            Color(hex: 0xE0455E), Color(hex: 0x2E7BE0), Color(hex: 0xE08A2E),
            Color(hex: 0x2EA98A), Color(hex: 0x7B5BD6), Color(hex: 0xC24E8F),
            Color(hex: 0x3C6FA8)
        ]
        let index = abs(name.hashValue % colors.count)
        return VStack(spacing: 7) {
            ArtistCircleAvatar(name: name, fallback: colors[index])
            Text(name)
                .font(.system(size: 13))
                .foregroundColor(Theme.secondaryLabel)
                .lineLimit(1)
        }
        .frame(width: 96)
    }

    /// 圆形艺人头像：异步取真实头像，拿不到就退回原来的首字色块。
    /// 和安卓的 SearchArtistTile 口径一致；艺人内页保持最新版设计不变。
    private struct ArtistCircleAvatar: View {
        let name: String
        let fallback: Color
        @State private var avatar: String?

        var body: some View {
            ZStack {
                if let url = avatar, !url.isEmpty {
                    ArtworkView(url: url, size: 88, round: true)
                } else {
                    Circle().fill(fallback)
                    Text(String(name.prefix(1)).uppercased())
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: 88, height: 88)
            .task {
                let profile = await ArtistInfo.load(name: name)
                if let url = profile?.avatar, url.hasPrefix("http") {
                    avatar = url
                }
            }
        }
    }

    private func genreCard(_ genre: PlaylistGenre, index: Int) -> some View {
        let colors: [Color] = [
            Color(hex: 0xE0455E), Color(hex: 0x2E7BE0), Color(hex: 0xE08A2E),
            Color(hex: 0x2EA98A), Color(hex: 0x7B5BD6), Color(hex: 0xC24E8F)
        ]
        return Text(genre.title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colors[index % colors.count].opacity(0.9))
            )
    }

    // MARK: - 最近搜索

    private var recentSearchesKey: String { "melo.recentSearches" }

    private func loadRecentSearches() {
        recentSearches = UserDefaults.standard.stringArray(forKey: recentSearchesKey) ?? []
    }

    private func rememberSearch(_ term: String) {
        guard !term.isEmpty else { return }
        var list = recentSearches.filter { $0.caseInsensitiveCompare(term) != .orderedSame }
        list.insert(term, at: 0)
        if list.count > 8 { list = Array(list.prefix(8)) }
        recentSearches = list
        UserDefaults.standard.set(list, forKey: recentSearchesKey)
    }

    private func dedup(_ tracks: [Track]) -> [Track] {
        var seen = Set<String>()
        return tracks.filter { track in
            let key = normalize(track.title) + "|" + normalize(track.artist)
            return seen.insert(key).inserted
        }
    }

    private func normalize(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: " ", with: "")
    }

    /// 用艺人页刷新出来的「正确歌曲」给搜索结果排序加权。
    ///
    /// 艺人页（ArtistDetailView）用网易云 artistID 直取真曲目，比搜索接口的模糊结果更可靠。
    /// 若本地已有该艺人的缓存，命中真曲目的搜索结果按在艺人页里的顺序提到前面；
    /// 没有缓存时保持原排序（不额外发请求，避免拖慢搜索）。
    private func rankedByArtistPage(_ tracks: [Track], term: String) -> [Track] {
        let artist = ArtistName.primary(term).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !artist.isEmpty,
              let cached = ArtistDetailCache.get(artist, ignoreExpiry: true),
              !cached.tracks.isEmpty else { return tracks }

        // 艺人页里的真曲目标题 → 序号（越小越靠前）
        var rank: [String: Int] = [:]
        for (index, track) in cached.tracks.enumerated() {
            let key = normalize(track.title)
            if rank[key] == nil { rank[key] = index }
        }
        guard !rank.isEmpty else { return tracks }

        return tracks.enumerated().sorted { a, b in
            let ra = rank[normalize(a.element.title)]
            let rb = rank[normalize(b.element.title)]
            switch (ra, rb) {
            case let (x?, y?): return x < y          // 都在艺人页里：按艺人页顺序
            case (_?, nil): return true              // 命中艺人页的排前
            case (nil, _?): return false
            default: return a.offset < b.offset      // 都没命中：保持原顺序
            }
        }.map(\.element)
    }

    private func performSearch(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // 防抖只决定"发不发请求"，不负责"停掉旧请求" —— URLSession 不会因为
        // Task 取消而中断，所以用代际号丢弃过期结果，否则连打几个字会越搜越慢。
        searchGeneration += 1
        let generation = searchGeneration
        lastQuery = trimmed

        await MainActor.run {
            loading = true
            error = nil
            youtubeLoaded = false
            youtubeNote = nil
        }

        let started = Date()

        // Hi·FLAC 单独一路，不动 DomesticSource.search（那条链路还被播放取流用着）。
        // 它的结果自带 platform:id，点播时按 id 精确取流，不会走歌名模糊匹配。
        // 四路并发；YouTube 仍不在这里，没有代理时它固定白等 12 秒。
        let flacJob = Task { () -> [Track] in
            guard SourcePrefs.shared.isEnabled("flachi") else { return [] }
            return await FlacHiSource.searchTracks(query: trimmed, limit: 20)
        }
        let songsJob = Task { await DomesticSource.search(query: trimmed) }
        let albumsJob = Task { await DomesticSource.neteaseAlbumSearch(query: trimmed) }
        let playlistsJob = Task { await DomesticSource.neteasePlaylistSearch(query: trimmed) }

        let flac = await flacJob.value
        let songs = await songsJob.value
        let albums = await albumsJob.value
        let playlists = await playlistsJob.value

        guard generation == searchGeneration else { return }

        let ms = Int(Date().timeIntervalSince(started) * 1000)
        NSLog("SMOKE_SEARCH flac=\(flac.count) domestic=\(songs.count) albums=\(albums.count) playlists=\(playlists.count) ms=\(ms)")

        // Hi·FLAC 排最前，其余国内源补充；去重保留先出现的那条（带精确 id，播放最稳）。
        let combined = dedup(flac + songs)
        // 歌曲区排序：① 可播排前、VIP 排后；② 同一查询下「原唱者本人」的版本排最前，
        // 其次才是别的艺人的翻唱 / 合唱版本（搜周杰伦先放周杰伦本人唱的）。
        let vipSplit = combined.filter { !$0.isVip } + combined.filter { $0.isVip }
        let primaryOrdered = vipSplit.sorted {
            primaryArtistMatches(term: trimmed, artist: $0.artist)
            && !primaryArtistMatches(term: trimmed, artist: $1.artist)
        }
        // 再按艺人页刷新出的正确曲目顺序加权：搜到的人和艺人页对得上时，
        // 用艺人页那份可靠数据决定歌曲顺序，而不是搜索接口的模糊排序。
        let ordered = rankedByArtistPage(primaryOrdered, term: trimmed)

        var merged = SearchResults()
        merged.domestic = ordered
        merged.domesticCollections = albums.map { album in
            MediaCollection(
                browseId: "netease:album:\(album.id)",
                title: album.name,
                subtitle: album.artist.isEmpty ? String(format: L("%d songs"), album.trackCount) : album.artist,
                artwork: album.cover
            )
        } + playlists.map { playlist in
            MediaCollection(
                browseId: "netease:playlist:\(playlist.id)",
                title: playlist.name,
                subtitle: playlist.creator.isEmpty ? String(format: L("%d songs"), playlist.trackCount) : playlist.creator,
                artwork: playlist.cover
            )
        }

        // 艺人候选：先按结构规则粗筛（拆合唱、去乱码、黑名单）
        let candidateArtists = extractArtists(term: trimmed, tracks: ordered)

        await MainActor.run {
            guard generation == searchGeneration else { return }
            results = merged
            loading = false
            hasSearched = true
            rememberSearch(trimmed)
            // 艺人区先清空，等白名单校验通过再填 —— 宁可晚半秒，也不要先闪出一批假艺人
            matchedArtists = []
            // 只预热免费曲目：VIP 会白等一次匹配
            player.prewarm(tracks: ordered.filter { !$0.isVip }, limit: 5)
            if ordered.isEmpty, merged.domesticCollections.isEmpty, matchedArtists.isEmpty {
                error = L("Nothing found on domestic sources. Open “More results” to try YouTube.")
            } else {
                error = nil
            }
        }

        // 艺人白名单校验放到后台：只保留「网易云艺人库里精确存在」的，
        // 「周杰伦微博台」「宋雨琦（雨琦）」这类派生账号在这里被挡掉。
        // 结果有磁盘缓存，同一个名字不会反复请求。
        Task {
            let verified = await ArtistResolver.filter(candidateArtists)
            await MainActor.run {
                guard generation == searchGeneration else { return }
                matchedArtists = verified
                // 通过的才记进艺人库 → 「分类浏览 → 艺人」宫格随搜索变多，且不带脏名
                verified.forEach { ArtistStore.remember($0) }
                artists = ArtistStore.all()
            }
        }
    }

    /// 折叠区：用户主动点开才请求 YouTube
    private func loadYouTube() async {
        guard !youtubeLoading else { return }
        let query = lastQuery
        guard !query.isEmpty else { return }
        let generation = searchGeneration

        await MainActor.run { youtubeLoading = true }

        let result = try? await InnerTube.shared.search(query: query)

        await MainActor.run {
            youtubeLoading = false
            guard generation == searchGeneration else { return }
            youtubeLoaded = true
            if let result = result {
                results.tracks = result.tracks
                results.collections = result.collections
                youtubeNote = nil
            } else {
                youtubeNote = L("YouTube is not reachable on this network.")
            }
        }
    }
}

// MARK: - 年代 / 中医 / 自定义分类

/// 一个分类：标题 + 若干搜索词。
/// 与老的 PlaylistGenre 不同，它不是单个网易云分类，而是「一组歌单关键词」：
/// 点进去会按关键词逐个搜歌单，分节展示，所以能表达「年代」「中医」这种
/// 平台没有官方分类、但用户明确想要的集合。
struct GenreGroup: Identifiable, Hashable, Codable {
    let id: String
    var title: String
    var queries: [String]
    var isCustom: Bool = false

    /// 内置分类：年代 / 中医。关键词特意写得短，网易云的歌单搜索对长词很不友好。
    static let presets: [GenreGroup] = [
        GenreGroup(id: "decades", title: "年代", queries: [
            "60后经典老歌", "70后经典老歌", "80后经典老歌", "90后经典老歌", "怀旧老歌"
        ]),
        GenreGroup(id: "tcm", title: "中医", queries: [
            "中医养生音乐", "五音疗法", "五腧穴歌", "方剂学方歌", "中药歌", "中药名"
        ])
    ]
}

/// 用户自建分类（分类网格最后那个「+」）。
/// 只存名称与关键词，歌单本身还是实时搜，避免缓存过期后点进去全是死链。
final class CustomGenres: ObservableObject {
    static let shared = CustomGenres()

    @Published private(set) var groups: [GenreGroup] = []
    private let key = "melo.customGenres"
    private let lock = NSLock()

    init() { reload() }

    private func reload() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([GenreGroup].self, from: data) else {
            groups = []
            return
        }
        groups = list
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(groups) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func add(title: String, queries: [String]) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanQueries = queries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanTitle.isEmpty, !cleanQueries.isEmpty else { return }
        let group = GenreGroup(
            id: "custom-" + UUID().uuidString,
            title: cleanTitle,
            queries: cleanQueries,
            isCustom: true
        )
        groups.append(group)
        persist()
        objectWillChange.send()
    }

    func remove(_ group: GenreGroup) {
        groups.removeAll { $0.id == group.id }
        persist()
        objectWillChange.send()
    }
}

/// 分类详情：按关键词分节列出歌单。
struct GenreGroupView: View {
    let group: GenreGroup

    @State private var sections: [(query: String, lists: [ExternalPlaylist])] = []
    @State private var loading = true
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
                } else if sections.allSatisfy({ $0.lists.isEmpty }) {
                    ErrorBanner(message: error ?? L("Nothing here yet")) {
                        Task { await load() }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                } else {
                    ForEach(sections, id: \.query) { section in
                        if !section.lists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: section.query)
                                LazyVGrid(columns: columns, spacing: 18) {
                                    ForEach(section.lists) { item in
                                        NavigationLink(destination: RemotePlaylistView(
                                            platform: item.platform,
                                            playlistID: item.playlistID,
                                            name: item.name,
                                            cover: item.cover
                                        )) {
                                            card(item)
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
            }
            .padding(.top, 10)
            .padding(.bottom, Layout.contentBottomInset)
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func card(_ item: ExternalPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: item.cover, size: 148, corner: 7)
                .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
            Text(item.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .frame(height: 36, alignment: .top)
            Text(item.subtitle.isEmpty ? item.platform.label : item.subtitle)
                .font(.system(size: 12))
                .foregroundColor(Theme.secondaryLabel)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        await MainActor.run { loading = true; error = nil }
        var result: [(String, [ExternalPlaylist])] = []
        var firstError: String?
        // 逐个搜：并发 6 个请求容易被网易云限流（-462），串行也就几秒
        for q in group.queries {
            do {
                let list = try await HotPlaylists.searchPlaylists(query: q, limit: 12)
                result.append((q, list))
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
                result.append((q, []))
            }
        }
        // 先落成不可变副本，再交给主线程：直接捕获 var 会触发并发检查
        let finalSections = result.map { (query: $0.0, lists: $0.1) }
        let finalError = firstError
        await MainActor.run {
            sections = finalSections
            error = finalError
            loading = false
        }
    }
}

/// 新建自定义分类：名称 + 若干关键词（逗号或换行分隔）
struct NewGenreSheet: View {
    @Environment(\.presentationMode) private var presentationMode
    let onSave: (String, [String]) -> Void

    @State private var title = ""
    @State private var keywords = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("分类名称（例：睡前 / 通勤 / 粤语老歌）", text: $title)
                }
                Section {
                    TextEditor(text: $keywords)
                        .frame(minHeight: 120)
                } header: {
                    Text("关键词（每行一个，或逗号分隔）")
                } footer: {
                    Text("分类里显示的是按这些关键词搜到的歌单，每行一组。例：中医养生音乐、五音疗法。")
                }
            }
            .navigationTitle("新建分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let parts = keywords
                            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "\n" })
                            .map { String($0) }
                        onSave(title, parts)
                        presentationMode.wrappedValue.dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || keywords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
