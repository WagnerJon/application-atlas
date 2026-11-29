import AppKit
import WebKit
import PDFKit
import Combine

@main struct ListingCaptureTests {
    @MainActor static func main() {
        assert(ListingCapture.url(from: " https://example.org/jobs/1 ")?.host == "example.org")
        assert(ListingCapture.url(from: "file:///tmp/job.html") == nil)
        assert(ListingCapture.url(from: "javascript:alert(1)") == nil)
        assert(ListingCapture.url(from: "not a URL") == nil)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let capture = ListingCapture()
        var subscription: AnyCancellable?
        subscription = capture.$ready.filter { $0 }.first().sink { _ in
            capture.webView.createPDF(configuration: WKPDFConfiguration()) { result in
                do {
                    let data = try result.get()
                    guard let document = PDFDocument(data: data), let text = document.string,
                          text.contains("Research fellow"), text.contains("End of listing") else {
                        fputs("FAIL: PDF did not include both ends of the listing\n", stderr); exit(1)
                    }
                    print("PASS: URL validation and WebKit PDF capture includes content beyond the viewport")
                    withExtendedLifetime(subscription) { exit(0) }
                } catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
            }
        }
        // A deterministic local page longer than the preview viewport.
        capture.webView.loadHTMLString("<html><body><h1>Research fellow</h1><div style='height:2400px'>Requirements and responsibilities</div><h2>End of listing</h2></body></html>", baseURL: URL(string: "https://example.org"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { fputs("FAIL: WebKit capture timed out\n", stderr); exit(1) }
        app.run()
    }
}
