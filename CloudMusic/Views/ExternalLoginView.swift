import SwiftUI
import WebKit

/// Web sessions for the services other than NetEase, kept in the keychain.
@MainActor @Observable
final class ExternalAccounts {
    static let shared = ExternalAccounts()
    private(set) var cookies: [MusicSource: String] = [:]

    private init() {
        for source in [MusicSource.kugou, .qq] {
            let saved = KeychainStore.load(server: Self.entry(source))
            if !saved.isEmpty { cookies[source] = saved }
        }
    }

    private static func entry(_ source: MusicSource) -> String { "external.\(source.rawValue)" }

    func cookie(for source: MusicSource) -> String { cookies[source] ?? "" }
    func isSignedIn(to source: MusicSource) -> Bool { Cookies(cookie(for: source)).isSignedIn(to: source) }

    func signIn(to source: MusicSource, cookie: String) throws {
        try KeychainStore.save(cookie, server: Self.entry(source))
        cookies[source] = cookie
    }

    func signOut(of source: MusicSource) {
        KeychainStore.clear(server: Self.entry(source))
        cookies[source] = nil
    }
}

/// Shows the service's own sign-in page and closes once its session cookies appear.
struct ExternalLoginView: View {
    let source: MusicSource
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            LoginPage(source: source) { cookie in
                do {
                    try ExternalAccounts.shared.signIn(to: source, cookie: cookie)
                    dismiss()
                } catch { self.error = error.localizedDescription }
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                Text(error ?? "在页面上点「登录」并完成登录，云间会自动保存登录状态并关闭此页。")
                    .font(.footnote).foregroundStyle(error == nil ? Color.secondary : .red)
                    .padding(12).frame(maxWidth: .infinity).background(.bar)
            }
            .navigationTitle("登录\(source.title)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}

private struct LoginPage: UIViewRepresentable {
    let source: MusicSource
    let signedIn: (String) -> Void

    private var domain: String { source == .qq ? "qq.com" : "kugou.com" }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // A fresh store each time, so signing out really signs out and another account can sign in.
        configuration.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: configuration)
        // Both sites only offer their full sign-in dialog to desktop browsers.
        page.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"
        page.load(URLRequest(url: URL(string: source == .qq ? "https://y.qq.com/n/ryqq/profile" : "https://www.kugou.com/")!))
        let store = configuration.websiteDataStore.httpCookieStore
        context.coordinator.poll = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let header = await store.allCookies().filter { $0.domain.hasSuffix(domain) }
                    .map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                if Cookies(header).isSignedIn(to: source) {
                    signedIn(header)
                    return
                }
            }
        }
        return page
    }

    func updateUIView(_ page: WKWebView, context: Context) {}

    static func dismantleUIView(_ page: WKWebView, coordinator: Coordinator) { coordinator.poll?.cancel() }

    final class Coordinator { var poll: Task<Void, Never>? }
}
