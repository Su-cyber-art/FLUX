import SwiftUI
import WebKit

struct LoginChallenge: Identifiable {
    let id = UUID()
    let panel: URL
    let siteKey: String
    let username: String
}

struct TurnstileChallenge: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let challenge: LoginChallenge
    let verified: (String) -> Void

    @State private var revision = 0
    @State private var issue: String?
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let issue {
                    NativeMessage(text: issue)
                    Button("重试安全验证", systemImage: "arrow.clockwise") {
                        self.issue = nil
                        revision += 1
                    }
                    .frame(minHeight: 44)
                }
                TurnstileWebView(panel: challenge.panel, siteKey: challenge.siteKey, dark: scheme == .dark) { event in
                    guard !submitted else { return }
                    switch event {
                    case .verified(let token):
                        submitted = true
                        verified(token)
                    case .failed(let message):
                        issue = message
                    }
                }
                .id(revision)
                .frame(height: 132)
                .accessibilityLabel("Cloudflare 安全验证")
                Spacer(minLength: 0)
            }
            .padding(NativeDesign.page)
            .background { NativeBackground() }
            .navigationTitle("安全验证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TurnstileWebView: UIViewRepresentable {
    enum Event {
        case verified(String)
        case failed(String)
    }

    let panel: URL
    let siteKey: String
    let dark: Bool
    let receive: (Event) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(receive: receive) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "fluxTurnstile")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false

        let theme = dark ? "dark" : "light"
        let page = """
        <!doctype html>
        <html lang="zh-CN">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy"
              content="default-src 'none'; script-src 'unsafe-inline' https://challenges.cloudflare.com;
                       frame-src https://challenges.cloudflare.com; style-src 'unsafe-inline';
                       connect-src https://challenges.cloudflare.com">
        <style>body{margin:0;font:14px -apple-system,sans-serif}#widget{width:100%}</style>
        <div id="widget"></div>
        <script>
        const send = (type, value = '') =>
            window.webkit.messageHandlers.fluxTurnstile.postMessage({type, value});
        function renderWidget() {
            turnstile.render('#widget', {
                sitekey: '\(siteKey)', theme: '\(theme)', size: 'flexible',
                callback: token => send('verified', token),
                'error-callback': () => send('error'),
                'expired-callback': () => send('expired'),
                'timeout-callback': () => send('expired')
            });
        }
        </script>
        <script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=renderWidget&render=explicit"
                async defer onerror="send('network')"></script>
        </html>
        """
        webView.loadHTMLString(page, baseURL: panel)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "fluxTurnstile")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let receive: (Event) -> Void

        init(receive: @escaping (Event) -> Void) {
            self.receive = receive
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame,
                  let body = message.body as? [String: String], let event = body["type"] else { return }
            switch event {
            case "verified":
                if let value = body["value"], !value.isEmpty { receive(.verified(value)) }
            case "expired":
                receive(.failed("验证已过期，请重新验证。"))
            case "network":
                receive(.failed("暂时无法加载安全验证。"))
            default:
                receive(.failed("安全验证失败，请重试。"))
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated { return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            receive(.failed("暂时无法加载安全验证。"))
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            receive(.failed("安全验证窗口已结束，请重试。"))
        }
    }
}
