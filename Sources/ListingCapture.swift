import SwiftUI
import WebKit

// A visible preview lets users check that the listing, rather than a login page,
// is being archived. Website cookies are discarded when the preview closes.
@MainActor final class ListingCapture: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var ready = false
    @Published var saving = false
    @Published var error: String?
    let webView: WKWebView
    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1000, height: 800), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }
    static func url(from text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
    func load(_ url: URL) { webView.load(URLRequest(url: url, timeoutInterval: 45)) }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { ready = false; error = nil }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { ready = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { ready = false; error = "The page stopped loading. Try again or attach a PDF instead." }
    private func failed(_ failure: Error) {
        guard (failure as NSError).code != NSURLErrorCancelled else { return }
        ready = false; error = "Could not load the listing. \(failure.localizedDescription) You can attach a PDF instead."
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, Self.url(from: url.absoluteString) != nil else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
}
private struct ListingWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) { }
}
struct ListingCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var capture = ListingCapture()
    let url: URL
    let onSave: (Data, URL) throws -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save job listing").font(.title2.bold())
            Text("Check that the listing is visible, then save a local PDF. For pages that require a login or do not load correctly, close this preview and use Attach PDF instead.")
                .font(.caption).foregroundStyle(.secondary)
            Text(url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            ListingWebView(webView: capture.webView).frame(maxWidth: .infinity, maxHeight: .infinity)
            if let error = capture.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Button("Reload") { capture.load(url) }.disabled(capture.saving)
                if !capture.ready { ProgressView().controlSize(.small); Text("Loading page…").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(capture.saving)
                Button(capture.saving ? "Saving…" : "Save PDF") { save() }
                    .buttonStyle(.borderedProminent).disabled(!capture.ready || capture.saving)
            }
        }.padding(20).frame(width: 900, height: 720)
            .onAppear { capture.load(url) }
            .onDisappear { capture.webView.stopLoading() }
    }
    private func save() {
        capture.saving = true
        // Explicit full-document bounds avoid saving only the visible viewport.
        let configuration = WKPDFConfiguration()
        configuration.rect = nil
        capture.webView.createPDF(configuration: configuration) { result in
            capture.saving = false
            do {
                let data = try result.get()
                guard data.starts(with: Data("%PDF-".utf8)) else { throw AtlasBackup.Failure.invalid("The page did not produce a valid PDF.") }
                try onSave(data, capture.webView.url ?? url)
                dismiss()
            } catch { capture.error = "Could not save the listing. \(error.localizedDescription) Try Attach PDF instead." }
        }
    }
}
