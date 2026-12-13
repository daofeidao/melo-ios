import SwiftUI

/// 设置 → 播放 → 打开 App 时自动播放
struct StartupPlaySection: View {
    @ObservedObject private var store = PlaylistStore.shared
    @ObservedObject private var library = Library.shared

    @State private var cfg = StartupPlay.load()
    @State private var showPicker = false

    var body: some View {
        Section {
            Toggle("打开 App 时自动播放", isOn: $cfg.enabled)
                .onChange(of: cfg.enabled) { _ in StartupPlay.save(cfg) }

            if cfg.enabled {
                Picker("播放内容", selection: $cfg.kind) {
                    ForEach(StartupPlay.Config.Kind.allCases, id: \.self) { k in
                        Text(k.label + detail(k)).tag(k)
                    }
                }
                .onChange(of: cfg.kind) { _ in
                    cfg.targetId = ""
                    cfg.title = ""
                    StartupPlay.save(cfg)
                }

                if cfg.kind.needsTarget {
                    Button {
                        showPicker = true
                    } label: {
                        HStack {
                            Text(cfg.kind == .album ? "专辑" : "歌单")
                                .foregroundColor(.primary)
                            Spacer()
                            Text(cfg.title.isEmpty ? "选择…" : cfg.title)
                                .foregroundColor(cfg.title.isEmpty ? Theme.secondaryLabel : Theme.accent)
                        }
                    }
                }
            }
        } header: {
            Text("打开 App 时自动播放")
        } footer: {
            Text("只在本进程第一次进界面时触发一次：从后台切回来、锁屏解锁都不会重新起播。不打开播放页，直接后台起播。")
        }
        .sheet(isPresented: $showPicker) {
            if cfg.kind == .album {
                StartupAlbumPicker { name in
                    cfg.targetId = name
                    cfg.title = name
                    StartupPlay.save(cfg)
                }
            } else {
                StartupPlaylistPicker(store: store) { id, name in
                    cfg.targetId = id
                    cfg.title = name
                    StartupPlay.save(cfg)
                }
            }
        }
    }

    /// 在选项后面附一句数量/说明，选之前就知道会播什么
    private func detail(_ k: StartupPlay.Config.Kind) -> String {
        switch k {
        case .favorites:
            return library.favorites.isEmpty ? "" : "（\(library.favorites.count) 首）"
        case .recent:
            return library.recent.isEmpty ? "" : "（\(library.recent.count) 首）"
        case .savedAlbums:
            let n = library.savedCollections.filter { $0.browseId.lowercased().contains("album") }.count
            return n == 0 ? "" : "（\(n) 张）"
        case .savedPlaylists:
            let n = library.savedCollections.filter { !$0.browseId.lowercased().contains("album") }.count
            return n == 0 ? "" : "（\(n) 个）"
        case .importedPlaylist:
            return store.playlists.isEmpty ? "" : "（\(store.playlists.count) 个）"
        case .album:
            return ""
        }
    }
}

/// 选导入的歌单
private struct StartupPlaylistPicker: View {
    let store: PlaylistStore
    let onPick: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                if store.playlists.isEmpty {
                    Text("还没有导入的歌单").foregroundColor(Theme.secondaryLabel)
                } else {
                    ForEach(store.playlists) { pl in
                        Button {
                            onPick(pl.id.uuidString, pl.name)
                            dismiss()
                        } label: {
                            HStack {
                                Text(pl.name).foregroundColor(.primary)
                                Spacer()
                                Text("\(pl.tracks.count) 首")
                                    .font(.system(size: 12))
                                    .foregroundColor(Theme.secondaryLabel)
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

/// 填专辑名或 browseId
private struct StartupAlbumPicker: View {
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("专辑名称或 browseId", text: $text)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                } footer: {
                    Text("填专辑名（如「太阳之子」）会先搜索再打开；填 MPREb_xxx 直接打开。")
                }
            }
            .navigationTitle("指定专辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let t = text.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty else { return }
                        onPick(t)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
