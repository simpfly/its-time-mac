import Foundation
import AppKit
import CryptoKit
import LinkPresentation
import SwiftUI
import UniformTypeIdentifiers

/// 原生网页链接标题读取服务（URLSession HTML 解析为主，LinkPresentation 兜底）
public actor LinkMetadataService {
    public static let shared = LinkMetadataService()

    private var cache: [String: String] = [:]
    private var inFlight: [String: Task<String?, Never>] = [:]
    private var faviconInFlight: [String: Task<NSImage?, Never>] = [:]

    private static let faviconMemoryCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 200
        return c
    }()

    private static let faviconDiskDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = caches.appendingPathComponent("ItsTime/Favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private init() {}

    /// 同步读取内存或磁盘中的 Favicon 缓存（供 SwiftUI 初始帧无闪烁渲染）
    public static func cachedFaviconSync(for rawURL: String) -> NSImage? {
        guard let host = normalizedWebURL(from: rawURL)?.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if let mem = faviconMemoryCache.object(forKey: host as NSString) {
            return mem
        }
        if let fileURL = faviconDiskURL(forHost: host),
           let data = try? Data(contentsOf: fileURL),
           let img = NSImage(data: data) {
            faviconMemoryCache.setObject(img, forKey: host as NSString)
            return img
        }
        return nil
    }

    private static func faviconDiskURL(forHost host: String) -> URL? {
        guard let dir = faviconDiskDirectory else { return nil }
        let digest = SHA256.hash(data: Data(host.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("\(hex).png")
    }

    /// 读取缓存中的标题（若已解析过）
    public func cachedTitle(for rawURL: String) -> String? {
        guard let normalized = Self.normalizedWebURL(from: rawURL)?.absoluteString else { return nil }
        return cache[normalized]
    }

    /// 异步获取网页标题，失败或无效链接静默返回 nil
    public func fetchTitle(for rawURL: String) async -> String? {
        guard let url = Self.normalizedWebURL(from: rawURL) else { return nil }
        let key = url.absoluteString

        if let cached = cache[key] {
            return cached
        }

        if let existingTask = inFlight[key] {
            return await existingTask.value
        }

        let task = Task<String?, Never> {
            if let htmlTitle = await Self.fetchTitleViaURLSession(url: url), !htmlTitle.isEmpty {
                return htmlTitle
            }
            if let lpTitle = await Self.fetchTitleViaLinkPresentation(url: url), !lpTitle.isEmpty {
                return lpTitle
            }
            return nil
        }

        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil

        if let title = result, !title.isEmpty {
            cache[key] = title
        }
        return result
    }

    /// 异步获取网站 Favicon，优先读取内存/磁盘缓存，失败静默返回 nil
    public func fetchFavicon(for rawURL: String) async -> NSImage? {
        guard let url = Self.normalizedWebURL(from: rawURL),
              let host = url.host?.lowercased(), !host.isEmpty else {
            return nil
        }

        if let cached = Self.cachedFaviconSync(for: rawURL) {
            return cached
        }

        if let existingTask = faviconInFlight[host] {
            return await existingTask.value
        }

        let task = Task<NSImage?, Never> {
            if let htmlIcon = await Self.fetchFaviconViaHTMLOrRoot(url: url) {
                return htmlIcon
            }
            if let lpIcon = await Self.fetchFaviconViaLinkPresentation(url: url) {
                return lpIcon
            }
            return nil
        }

        faviconInFlight[host] = task
        let image = await task.value
        faviconInFlight[host] = nil

        if let image {
            let normalized = Self.resizedFavicon(image, targetSize: 32)
            Self.faviconMemoryCache.setObject(normalized, forKey: host as NSString)
            if let fileURL = Self.faviconDiskURL(forHost: host),
               let pngData = Self.pngData(from: normalized) {
                try? pngData.write(to: fileURL, options: .atomic)
            }
            return normalized
        }
        return nil
    }

    /// 仅接受格式合理的 http/https 网页链接
    public static func normalizedWebURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let (url, _) = ScheduleTask.sanitizeURLString(trimmed)
        guard let url,
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty,
              host.contains(".") || host == "localhost" else {
            return nil
        }
        return url
    }

    // MARK: - URLSession 轻量抓取

    private static func fetchTitleViaURLSession(url: URL) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 4.0)
        request.httpMethod = "GET"
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }
            if let mime = http.mimeType?.lowercased(),
               !mime.contains("html") && !mime.contains("xml") {
                return nil
            }
            // 仅截取前 128KB，避免解析超大页面
            let prefixData = data.prefix(128 * 1024)
            guard let html = decodeHTMLString(from: prefixData, response: http) else {
                return nil
            }
            return extractTitle(fromHTML: html)
        } catch {
            return nil
        }
    }

    private static func decodeHTMLString(from data: Data, response: HTTPURLResponse) -> String? {
        if let encodingName = response.textEncodingName {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(encodingName as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                if let decoded = String(data: data, encoding: String.Encoding(rawValue: nsEncoding)) {
                    return decoded
                }
            }
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gb = String(data: data, encoding: gb18030) {
            return gb
        }
        return String(data: data, encoding: .isoLatin1)
    }

    // MARK: - LinkPresentation 兜底

    @MainActor
    private static func fetchTitleViaLinkPresentation(url: URL) async -> String? {
        let provider = LPMetadataProvider()
        provider.timeout = 4.0
        do {
            let metadata = try await provider.startFetchingMetadata(for: url)
            return normalizeWhitespace(metadata.title)
        } catch {
            return nil
        }
    }

    @MainActor
    private static func fetchFaviconViaLinkPresentation(url: URL) async -> NSImage? {
        let provider = LPMetadataProvider()
        provider.timeout = 4.0
        do {
            let metadata = try await provider.startFetchingMetadata(for: url)
            guard let itemProvider = metadata.iconProvider else { return nil }
            let data: Data = try await withCheckedThrowingContinuation { continuation in
                itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? URLError(.cannotDecodeRawData))
                    }
                }
            }
            guard let img = NSImage(data: data), img.size.width > 0, img.size.height > 0 else { return nil }
            return img
        } catch {
            return nil
        }
    }

    // MARK: - Favicon 抓取与图像处理

    private static func fetchFaviconViaHTMLOrRoot(url: URL) async -> NSImage? {
        var request = URLRequest(url: url, timeoutInterval: 4.0)
        request.httpMethod = "GET"
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")

        var candidateURLs: [URL] = []
        if let (data, response) = try? await URLSession.shared.data(for: request),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let html = decodeHTMLString(from: data.prefix(64 * 1024), response: http),
           let parsedIconURL = extractFaviconURL(fromHTML: html, baseURL: http.url ?? url) {
            candidateURLs.append(parsedIconURL)
        }

        if let rootIcon = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL,
           !candidateURLs.contains(rootIcon) {
            candidateURLs.append(rootIcon)
        }

        for iconURL in candidateURLs {
            if let img = await downloadValidImage(from: iconURL) {
                return img
            }
        }
        return nil
    }

    private static func downloadValidImage(from url: URL) async -> NSImage? {
        var request = URLRequest(url: url, timeoutInterval: 4.0)
        request.httpMethod = "GET"
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= 2 * 1024 * 1024,
                  let image = NSImage(data: data),
                  image.size.width > 0,
                  image.size.height > 0 else {
                return nil
            }
            return image
        } catch {
            return nil
        }
    }

    /// 从 HTML 中提取 `<link rel="icon" href="...">` 地址
    public static func extractFaviconURL(fromHTML html: String, baseURL: URL) -> URL? {
        let linkPatterns = [
            #"<link[^>]*rel\s*=\s*["'](?:shortcut\s+icon|icon|apple-touch-icon)["'][^>]*href\s*=\s*["']([^"']+)["']"#,
            #"<link[^>]*href\s*=\s*["']([^"']+)["'][^>]*rel\s*=\s*["'](?:shortcut\s+icon|icon|apple-touch-icon)["']"#
        ]
        for pattern in linkPatterns {
            if let rawHref = firstMatch(in: html, pattern: pattern) {
                let decoded = decodeHTMLEntities(rawHref).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !decoded.isEmpty, !decoded.lowercased().hasPrefix("data:") else { continue }
                if let resolved = URL(string: decoded, relativeTo: baseURL)?.absoluteURL {
                    return resolved
                }
            }
        }
        return nil
    }

    private static func resizedFavicon(_ image: NSImage, targetSize: CGFloat) -> NSImage {
        let size = NSSize(width: targetSize, height: targetSize)
        let newImage = NSImage(size: size)
        newImage.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: size), from: NSRect(origin: .zero, size: image.size), operation: .copy, fraction: 1.0)
        newImage.unlockFocus()
        return newImage
    }

    private static func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: - HTML 标题提取与实体解码

    /// 从 HTML 文本中提取 `<title>` 或 `og:title`
    public static func extractTitle(fromHTML html: String) -> String? {
        // 1. 优先提取 <title>...</title>
        if let rawTitle = firstMatch(in: html, pattern: #"<title[^>]*>(.*?)</title>"#) {
            let cleaned = normalizeWhitespace(decodeHTMLEntities(rawTitle))
            if let cleaned, !cleaned.isEmpty {
                return cleaned
            }
        }

        // 2. 回退提取 Open Graph <meta property="og:title" content="...">
        let ogPatterns = [
            #"<meta[^>]*property\s*=\s*["']og:title["'][^>]*content\s*=\s*["']([^"']+)["']"#,
            #"<meta[^>]*content\s*=\s*["']([^"']+)["'][^>]*property\s*=\s*["']og:title["']"#
        ]
        for pattern in ogPatterns {
            if let rawOG = firstMatch(in: html, pattern: pattern) {
                let cleaned = normalizeWhitespace(decodeHTMLEntities(rawOG))
                if let cleaned, !cleaned.isEmpty {
                    return cleaned
                }
            }
        }

        return nil
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1 else { return nil }
        let captureRange = match.range(at: 1)
        guard captureRange.location != NSNotFound else { return nil }
        return nsText.substring(with: captureRange)
    }

    private static func normalizeWhitespace(_ text: String?) -> String? {
        guard let text else { return nil }
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.isEmpty ? nil : collapsed
    }

    /// 解码常见 HTML 命名实体与数字字符引用
    public static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        let namedEntities: [(String, String)] = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&nbsp;", " "),
            ("&ndash;", "–"),
            ("&mdash;", "—"),
            ("&hellip;", "…")
        ]
        for (entity, replacement) in namedEntities {
            result = result.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }

        // 数字实体 &#123; 与十六进制 &#x1F4A1;
        guard let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#) else {
            return result
        }
        let nsResult = result as NSString
        let matches = regex.matches(in: result, options: [], range: NSRange(location: 0, length: nsResult.length))
        for match in matches.reversed() {
            guard match.numberOfRanges > 1 else { continue }
            let codeStr = nsResult.substring(with: match.range(at: 1))
            let scalarValue: UInt32?
            if codeStr.lowercased().hasPrefix("x") {
                scalarValue = UInt32(codeStr.dropFirst(), radix: 16)
            } else {
                scalarValue = UInt32(codeStr, radix: 10)
            }
            if let value = scalarValue, let scalar = UnicodeScalar(value) {
                let replacement = String(scalar)
                if let range = Range(match.range, in: result) {
                    result.replaceSubrange(range, with: replacement)
                }
            }
        }
        return result
    }
}

/// 异步显示网页 Favicon，未命中或失败时回退到系统图标
public struct FaviconIconView: View {
    public let urlString: String
    public var fallbackSystemName: String = "safari"
    public var size: CGFloat = 12
    public var fallbackColor: Color = .secondary

    @State private var favicon: NSImage?

    public init(
        urlString: String,
        fallbackSystemName: String = "safari",
        size: CGFloat = 12,
        fallbackColor: Color = .secondary
    ) {
        self.urlString = urlString
        self.fallbackSystemName = fallbackSystemName
        self.size = size
        self.fallbackColor = fallbackColor
        self._favicon = State(initialValue: LinkMetadataService.cachedFaviconSync(for: urlString))
    }

    public var body: some View {
        Group {
            if let favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
            } else {
                Image(systemName: fallbackSystemName)
                    .font(.system(size: max(9.5, size - 1.5)))
                    .foregroundColor(fallbackColor)
                    .frame(width: size, height: size)
            }
        }
        .task(id: urlString) {
            if let cached = LinkMetadataService.cachedFaviconSync(for: urlString) {
                favicon = cached
                return
            }
            guard LinkMetadataService.normalizedWebURL(from: urlString) != nil else {
                favicon = nil
                return
            }
            let fetched = await LinkMetadataService.shared.fetchFavicon(for: urlString)
            guard !Task.isCancelled else { return }
            favicon = fetched
        }
    }
}

/// 在链接输入框下方展示异步识别到的网页标题与网站图标（不自动填入任务名称）
public struct LinkTitlePreviewRow: View {
    public let urlString: String
    @Binding public var resolvedTitle: String?
    @State private var isLoading: Bool = false

    public init(urlString: String, resolvedTitle: Binding<String?>) {
        self.urlString = urlString
        self._resolvedTitle = resolvedTitle
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title = resolvedTitle, !title.isEmpty {
                HStack(spacing: 5) {
                    FaviconIconView(urlString: urlString, fallbackSystemName: "globe", size: 12, fallbackColor: .secondary)
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.leading, 2)
            } else if isLoading {
                HStack(spacing: 5) {
                    FaviconIconView(urlString: urlString, fallbackSystemName: "globe", size: 12, fallbackColor: .secondary.opacity(0.6))
                    Text("正在识别链接标题…")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .padding(.leading, 2)
            } else {
                // 保持视图节点始终存在，确保 .task(id:) 稳定触发
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .task(id: urlString) {
            guard LinkMetadataService.normalizedWebURL(from: urlString) != nil else {
                isLoading = false
                resolvedTitle = nil
                return
            }
            if let cached = await LinkMetadataService.shared.cachedTitle(for: urlString) {
                isLoading = false
                resolvedTitle = cached
                return
            }
            resolvedTitle = nil
            isLoading = true
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            let fetched = await LinkMetadataService.shared.fetchTitle(for: urlString)
            guard !Task.isCancelled else { return }
            isLoading = false
            resolvedTitle = fetched
        }
    }
}
