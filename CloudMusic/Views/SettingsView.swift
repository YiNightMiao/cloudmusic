import SwiftUI
import CoreImage.CIFilterBuiltins

struct SettingsView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showQR = false
    @State private var showSMS = false
    @State private var signingIn: MusicSource?
    private var accounts: ExternalAccounts { .shared }
    @AppStorage("showsLyricTranslation") private var showsLyricTranslation = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 15) {
                        Image(systemName: "waveform").font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 64, height: 64)
                            .background(Theme.accent.gradient, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 5) {
                            Text("云间").font(.title2.bold())
                            Text("让音乐，自然发生。").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                }
                Section("网易云账号") {
                    if library.isPreview {
                        Button("连接网易云音乐") { library.useDirectConnection() }
                    } else if let profile = library.profile {
                        Label(profile.nickname, systemImage: "person.crop.circle.fill")
                        Button("退出账号", role: .destructive) { library.logout() }
                    } else {
                        Button { showQR = true } label: { Label("扫码登录", systemImage: "qrcode") }
                        Button { showSMS = true } label: { Label("短信验证码登录", systemImage: "message") }
                    }
                }
                Section {
                    ForEach([MusicSource.kugou, .qq], id: \.self) { source in
                        if accounts.isSignedIn(to: source) {
                            LabeledContent(source.title, value: "已登录")
                            // The services expire sessions without telling us, so signing in again is always offered.
                            Button("重新登录\(source.title)") { signingIn = source }
                            Button("退出\(source.title)", role: .destructive) { accounts.signOut(of: source) }
                        } else {
                            Button { signingIn = source } label: {
                                Label("登录\(source.title)", systemImage: "person.badge.plus")
                            }
                        }
                    }
                } header: {
                    Text("其他平台账号")
                } footer: {
                    Text("在各平台自己的网页上登录，登录状态只保存在本机钥匙串。登录后可以搜索并直接播放该平台的歌曲。")
                }
                Section {
                    Toggle(isOn: $showsLyricTranslation) {
                        Label("显示歌词翻译", systemImage: "character.bubble")
                    }
                } header: {
                    Text("个性化")
                } footer: {
                    Text("歌曲提供翻译时，在原文歌词下方显示。")
                }
                Section("音乐来源") {
                    LabeledContent("连接方式", value: library.isPreview ? "播放器预览" : (library.isDirect ? "网易云直连" : "自定义服务"))
                    if !library.isDirect {
                        Button("使用网易云直连") { library.useDirectConnection(); address = "" }
                    }
                    if !library.isPreview {
                        Button("体验播放器预览") { library.showPreview() }
                    }
                    DisclosureGroup("自定义 API 服务") {
                        Text("地址仅在自定义服务模式使用。该服务会收到你的网易云登录凭证。")
                            .font(.footnote).foregroundStyle(.secondary)
                        TextField("https://music.example.com", text: $address)
                            .textContentType(.URL).keyboardType(.URL)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                            .accessibilityLabel("API 服务地址")
                        Button {
                            busy = true
                            error = nil
                            Task {
                                defer { busy = false }
                                do { try await library.connect(address: address) }
                                catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            HStack {
                                Text("保存并检测连接")
                                Spacer()
                                if busy { ProgressView() }
                            }
                        }
                        .disabled(busy || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    }
                }
                Section {
                    LabeledContent("最低系统版本", value: "iOS / iPadOS 18.0")
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    Link("API 项目与部署文档", destination: URL(string: "https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced")!)
                }
            }
            .navigationTitle("账号与连接").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onAppear { address = library.serverAddress }
            .sheet(isPresented: $showQR) { QRLoginView() }
            .sheet(isPresented: $showSMS) { SMSLoginView() }
            .sheet(item: $signingIn) { ExternalLoginView(source: $0) }
        }
    }
}

struct QRLoginView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var status = "正在生成二维码…"
    @State private var refresh = UUID()
    @State private var error: String?
    @State private var isActive = false
    @State private var isSavingLogin = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                Text("把你的音乐带过来").font(.title2.bold())
                Group {
                    if let image {
                        Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                            .padding(20).background(.white, in: RoundedRectangle(cornerRadius: 20))
                    } else { MusicLoadingIndicator().frame(maxWidth: .infinity, maxHeight: .infinity) }
                }
                .frame(width: 240, height: 240)
                .accessibilityLabel("网易云音乐登录二维码")
                Text(status).font(.headline).multilineTextAlignment(.center)
                Text("用网易云音乐 App 扫码并确认。本机可先截图，在网易云「扫一扫」中从相册选取，然后切回云间。")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let error { Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center) }
                Button("刷新二维码") { refresh = UUID() }
                    .disabled(isSavingLogin)
                Spacer()
            }
            .padding(28).frame(maxWidth: .infinity)
            .navigationTitle("扫码登录").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .onChange(of: scenePhase, initial: true) { _, phase in isActive = phase == .active }
            // App switching is part of scanning on the same device. Keep polling the same key.
            .task(id: QRTaskKey(refresh: refresh, connection: library.connectionID)) {
                await login()
            }
        }
    }

    private func login() async {
        guard let api = library.api else { return }
        let connection = library.connectionID
        image = nil
        error = nil
        status = "正在生成二维码…"
        do {
            try await waitUntilActive()
            let key: QRKeyResponse = try await api.request("login/qr/key")
            let result: QRCreateResponse = try await api.request("login/qr/create", parameters: ["key": key.data.unikey])
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(result.data.qrurl.utf8)
            if let output = filter.outputImage,
               let cgImage = CIContext().createCGImage(output.transformed(by: CGAffineTransform(scaleX: 10, y: 10)), from: output.extent.applying(CGAffineTransform(scaleX: 10, y: 10))) {
                image = UIImage(cgImage: cgImage)
            }
            status = "等待扫码"
            let cookie = try await api.waitForQRConfirmation(key: key.data.unikey, waitUntilActive: waitUntilActive) { progress in
                switch progress {
                case .waitingForScan: status = "等待扫码"
                case .waitingForApproval: status = "已扫码，请在网易云音乐中确认"
                case .reconnecting: status = "正在重新连接网易云音乐…"
                }
            }
            guard let cookie else { status = "二维码已过期，请刷新"; return }
            try await waitUntilActive()
            isSavingLogin = true
            defer { isSavingLogin = false }
            status = "正在保存登录状态…"
            try await library.authorize(cookie: cookie, connection: connection)
            try await waitUntilActive()
            dismiss()
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = error.localizedDescription
            status = "暂时无法登录"
        }
    }

    private func waitUntilActive() async throws {
        while !isActive { try await Task.sleep(for: .milliseconds(250)) }
        try Task.checkCancellation()
    }
}

private struct QRTaskKey: Equatable { let refresh: UUID; let connection: UUID }

struct SMSLoginView: View {
    @Environment(MusicLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    @State private var countryCode = "86"
    @State private var captcha = ""
    @State private var busy = false
    @State private var error: String?
    @State private var sentUntil = Date.distantPast
    @State private var now = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("手机号") {
                    TextField("国家区号", text: $countryCode).keyboardType(.phonePad)
                    TextField("手机号码", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    Button(now < sentUntil ? "\(max(1, Int(ceil(sentUntil.timeIntervalSince(now))))) 秒后可重新发送" : "获取验证码") {
                        Task { await sendCode() }
                    }
                    .disabled(busy || phone.count < 5 || countryCode.isEmpty || now < sentUntil)
                }
                Section("验证码") {
                    TextField("短信验证码", text: $captcha).keyboardType(.numberPad).textContentType(.oneTimeCode)
                    Button { Task { await login() } } label: {
                        HStack { Text("登录网易云音乐"); Spacer(); if busy { ProgressView() } }
                    }
                    .disabled(busy || phone.count < 5 || captcha.isEmpty)
                }
                if let error { Section { Text(error).font(.footnote).foregroundStyle(.red) } }
            }
            .navigationTitle("短信登录").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    now = Date()
                }
            }
        }
    }

    private func sendCode() async {
        guard let api = library.api else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let _: CaptchaResponse = try await api.request("captcha/sent", parameters: ["phone": phone, "ctcode": countryCode])
            sentUntil = Date().addingTimeInterval(60)
        } catch { self.error = error.localizedDescription }
    }

    private func login() async {
        guard let api = library.api else { return }
        let connection = library.connectionID
        busy = true
        error = nil
        defer { busy = false }
        do {
            let result: SMSLoginResponse = try await api.request("login/cellphone", parameters: [
                "phone": phone, "countrycode": countryCode, "captcha": captcha
            ])
            try await library.authorize(cookie: result.cookie, connection: connection)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct CaptchaResponse: Decodable { let code: Int }
private struct SMSLoginResponse: Decodable { let cookie: String }
