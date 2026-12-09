import Foundation
import SwiftUI
import Network
import CoreImage.CIFilterBuiltins

/// 跨设备同步的载荷：只带「设置 + 收藏 + 自建分类」这三类，
/// 外观、缓存路径、登录凭据这类设备相关的东西一律不带。
struct SyncPayload: Codable {
    var version: Int = 1
    var senderName: String = ""
    /// 音源开关
    var enabled: [String: Bool] = [:]
    /// 音源顺序
    var order: [String] = []
    /// 收藏的歌曲
    var favorites: [Track] = []
    /// 自建分类
    var customGenres: [GenreGroup] = []
    /// 预置分类的改名 / 改词
    var presetOverrides: [GenreGroup] = []
    /// 被隐藏的分类（官方 cat + 预置 id）
    var hiddenGenres: [String] = []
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
            DispatchQueue.main.async {
                SyncApplier.apply(payload)
                self.lastMessage = "已接收：收藏 \(payload.favorites.count) 首 · 自建分类 \(payload.customGenres.count) 个"
            }
            respond(conn, status: "200 OK", json: ["ok": true])
        } catch {
            respond(conn, status: "400 Bad Request", json: ["ok": false, "error": "decode failed"])
        }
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
        if !payload.customGenres.isEmpty {
            CustomGenres.shared.replaceAll(payload.customGenres)
        }
        for group in payload.presetOverrides {
            GenreSettings.shared.update(group)
        }
        for id in payload.hiddenGenres {
            GenreSettings.shared.hideBuiltIn(id)
        }
        if !payload.favorites.isEmpty {
            Library.shared.replace(favorites: payload.favorites,
                                   recent: Library.shared.recent,
                                   collections: Library.shared.savedCollections)
        }
        Diagnostics.mark("pair sync applied: fav=\(payload.favorites.count) genres=\(payload.customGenres.count)")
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
    }
}
