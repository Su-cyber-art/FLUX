import ImageIO
import UIKit
import WebKit

enum SettingsArtwork: String {
    case logo = "app_logo"
    case icon = "app_favicon"
    case wallpaper = "app_bg_image"
    case lightWallpaper = "app_bg_image_light"
    case darkWallpaper = "app_bg_image_dark"

    var isWallpaper: Bool { self != .logo && self != .icon }

    @MainActor
    func load(from url: URL) async throws -> String {
        let usesScope = url.startAccessingSecurityScopedResource()
        defer { if usesScope { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if !isWallpaper, data.count > 2 * 1_024 * 1_024 {
            throw PanelError.invalidInput("品牌图片须小于或等于 2 MB。")
        }

        let side = self == .icon ? 64 : 96
        let maximum = isWallpaper ? 1_920 : side
        let image: UIImage
        if url.pathExtension.lowercased() == "svg" {
            image = try await VectorImageSnapshot().render(data: data, side: isWallpaper ? 1_080 : side)
        } else {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maximum,
                    kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else {
                throw PanelError.invalidInput("无法读取此图片。请选择有效的图片文件。")
            }
            image = UIImage(cgImage: thumbnail)
        }

        if isWallpaper, let jpeg = image.jpegData(compressionQuality: 0.82) {
            return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let size = CGSize(width: side, height: side)
        let output = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            let scale = min(size.width / image.size.width, size.height / image.size.height)
            let width = image.size.width * scale
            let height = image.size.height * scale
            image.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
        }
        return "data:image/png;base64,\(output.base64EncodedString())"
    }

    static func image(from value: String) -> UIImage? {
        guard value.hasPrefix("data:image/"), let comma = value.firstIndex(of: ","),
              value[..<comma].hasSuffix(";base64"),
              let raw = Data(base64Encoded: String(value[value.index(after: comma)...]))
        else { return nil }
        return UIImage(data: raw)
    }
}

@MainActor
private final class VectorImageSnapshot: NSObject, WKNavigationDelegate {
    private var view: WKWebView?
    private var completion: CheckedContinuation<UIImage, Error>?

    func render(data: Data, side: Int) async throws -> UIImage {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: side, height: side),
            configuration: configuration
        )
        webView.isOpaque = false
        webView.navigationDelegate = self
        view = webView
        let html = """
        <!doctype html>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <style>body{margin:0}img{display:block;width:100vw;height:100vh;object-fit:contain}</style>
        <img src="data:image/svg+xml;base64,\(data.base64EncodedString())">
        """
        return try await withCheckedThrowingContinuation { continuation in
            completion = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let options = WKSnapshotConfiguration()
        options.rect = webView.bounds
        options.snapshotWidth = NSNumber(value: Double(webView.bounds.width))
        options.afterScreenUpdates = true
        webView.takeSnapshot(with: options) { [weak self] image, error in
            if let error { self?.finish(.failure(error)) }
            else if let image { self?.finish(.success(image)) }
            else { self?.finish(.failure(PanelError.invalidInput("无法转换 SVG 图片。"))) }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(PanelError.invalidInput("图片转换进程已结束。")))
    }

    private func finish(_ result: Result<UIImage, Error>) {
        completion?.resume(with: result)
        completion = nil
        view = nil
    }
}
