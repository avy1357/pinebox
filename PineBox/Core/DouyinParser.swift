import Foundation
// Windows/Linux 上的 Swift 需要 FoundationNetworking 才有 URLSession。
// Apple 平台（iOS/macOS）canImport 为 false，此块不生效，构建零影响。
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 抖音分享链接解析器。
///
/// 实测可用链路（2027-01 验证）：
/// 1. 从分享文案中提取短链 v.douyin.com/xxx（或长链 /video/{id}）
/// 2. 短链 302 重定向 → https://www.iesdouyin.com/share/video/{id}/...
/// 3. share 页 HTML 中含 window._ROUTER_DATA = {...}
/// 4. loaderData["video_(id)/page"].videoInfoRes.item_list[0]
///    → desc / author.nickname / video.play_addr
/// 5. play_addr.url_list 中的 playwm 端点改为 play 即为无水印直链
enum DouyinParser {

    enum ParseError: LocalizedError {
        case noURLFound
        case noVideoID
        case pageFetchFailed
        case dataNotFound
        case imageNoteNotSupported
        case customAPIFailed(String)

        var errorDescription: String? {
            switch self {
            case .noURLFound:      return "没有在文本里找到抖音链接，请确认复制的是「分享-复制链接」的内容"
            case .noVideoID:       return "无法识别作品 ID，链接可能不完整"
            case .pageFetchFailed: return "抖音页面请求失败，请检查网络后重试"
            case .dataNotFound:    return "解析不到作品数据，抖音接口可能已更新（可在设置中配置自定义解析 API）"
            case .imageNoteNotSupported: return "暂不支持图集作品，目前仅支持视频"
            case .customAPIFailed(let m): return "自定义解析 API 返回异常：\(m)"
            }
        }
    }

    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private static let shortLinkPattern = "https?://v\\.douy[i]?n?\\.com/[0-9A-Za-z]+/?"
    private static let videoPagePattern = "https?://(?:www\\.)?douyin\\.com/(?:video|note)/[0-9]+"
    private static let sharePagePattern = "https?://(?:www\\.)?iesdouyin\\.com/share/(?:video|note)/[0-9]+"
    private static let modalIDPattern = "modal_id=([0-9]+)"

    // MARK: - 入口

    /// 从用户粘贴的任意文本中解析出作品信息。
    /// - Parameters:
    ///   - text: 用户粘贴的分享文案（可能混有表情、文案与链接）
    ///   - customAPI: 自定义解析 API 模板（含 {url} 占位符），优先于内置解析
    static func parse(from text: String, customAPI: String? = nil) async throws -> ParsedVideo {
        // 先尝试自定义 API
        if let api = customAPI, !api.trimmingCharacters(in: .whitespaces).isEmpty {
            if let url = extractAnyURL(from: text) {
                if let result = try? await parseViaCustomAPI(api: api, link: url) {
                    return result
                }
            }
        }
        return try await parseBuiltIn(from: text)
    }

    // MARK: - 内置解析（纯客户端）

    private static func parseBuiltIn(from text: String) async throws -> ParsedVideo {
        guard let link = extractAnyURL(from: text) else {
            throw ParseError.noURLFound
        }
        let awemeID = try await resolveAwemeID(from: link)
        let infoURL = URL(string: "https://www.iesdouyin.com/share/video/\(awemeID)/")!
        var request = URLRequest(url: infoURL)
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20

        let data: Data
        do {
            let (d, resp) = try await URLSession.shared.data(for: request)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ParseError.pageFetchFailed
            }
            data = d
        } catch let err as ParseError {
            throw err
        } catch {
            throw ParseError.pageFetchFailed
        }
        return try extractVideoInfo(from: data, awemeID: awemeID)
    }

    // MARK: - 自定义 API 兜底

    /// 自定义 API：将 {url} 替换为分享链接，返回 JSON。
    /// 自动在 JSON 中寻找可下载的 http 视频直链与标题字段。
    private static func parseViaCustomAPI(api: String, link: String) async throws -> ParsedVideo {
        var template = api.trimmingCharacters(in: .whitespaces)
        guard template.contains("{url}") else {
            throw ParseError.customAPIFailed("API 模板中必须包含 {url} 占位符")
        }
        let encoded = link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? link
        template = template.replacingOccurrences(of: "{url}", with: encoded)
        guard let url = URL(string: template) else {
            throw ParseError.customAPIFailed("API 地址无法构造为合法 URL")
        }
        var request = URLRequest(url: url)
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: request)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ParseError.customAPIFailed("HTTP 响应异常")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw ParseError.customAPIFailed("响应不是合法 JSON")
        }
        // 取第一个容器字段（部分 API 会把数据包在 data / item 等键里）
        let container: Any
        if let topDict = json as? [String: Any],
           let firstContainer = topDict.values.first(where: { $0 is [String: Any] || $0 is [Any] }) {
            container = firstContainer
        } else {
            container = json
        }

        let directURL = findFirstVideoURL(in: container)
        guard let playStr = directURL, let playURL = URL(string: playStr) else {
            throw ParseError.customAPIFailed("JSON 中未找到视频直链字段")
        }
        let title = findFirstString(in: container, keys: ["title", "desc", "video_title", "name"])
        let author = findFirstString(in: container, keys: ["author", "nickname", "author_name", "uploader"])
        let id = findFirstString(in: container, keys: ["aweme_id", "awemeId", "video_id", "id"]) ?? UUID().uuidString
        return ParsedVideo(
            awemeId: id,
            title: title ?? "未命名作品",
            author: author ?? "",
            playURL: playURL,
            coverURL: findFirstURL(in: container, keys: ["cover", "cover_url", "thumbnail", "pic"]).flatMap(URL.init(string:)),
            durationMs: nil,
            isImageNote: false
        )
    }

    private static func findFirstVideoURL(in obj: Any, depth: Int = 0) -> String? {
        guard depth < 6 else { return nil }
        let mediaKeyHints = ["video_url", "play_url", "url", "play_addr", "download_url", "nwm", "uri"]
        if let dict = obj as? [String: Any] {
            for hint in mediaKeyHints {
                for (k, v) in dict where k.lowercased().contains(hint) {
                    if let s = v as? String, s.hasPrefix("http"), !s.hasSuffix(".jpg"), !s.hasSuffix(".webp") {
                        return s
                    }
                }
            }
            for (_, v) in dict {
                if let found = findFirstVideoURL(in: v, depth: depth + 1) { return found }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let found = findFirstVideoURL(in: v, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func findFirstString(in obj: Any, keys: [String], depth: Int = 0) -> String? {
        guard depth < 6 else { return nil }
        if let dict = obj as? [String: Any] {
            for k in keys {
                if let s = dict[k] as? String, !s.isEmpty { return s }
            }
            for (_, v) in dict {
                if let found = findFirstString(in: v, keys: keys, depth: depth + 1) { return found }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let found = findFirstString(in: v, keys: keys, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func findFirstURL(in obj: Any, keys: [String], depth: Int = 0) -> String? {
        guard depth < 6 else { return nil }
        if let dict = obj as? [String: Any] {
            for k in keys {
                if let v = dict[k] as? [Any], let first = v.first as? String, first.hasPrefix("http") {
                    return first
                }
                if let s = dict[k] as? String, s.hasPrefix("http") { return s }
            }
            for (_, v) in dict {
                if let found = findFirstURL(in: v, keys: keys, depth: depth + 1) { return found }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let found = findFirstURL(in: v, keys: keys, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    // MARK: - 链接提取与 ID 解析

    /// 从任意文本中提取可用的抖音链接（短链优先）。
    static func extractAnyURL(from text: String) -> String? {
        let patterns = [shortLinkPattern, videoPagePattern, sharePagePattern]
        for p in patterns {
            if let m = text.range(of: p, options: .regularExpression) {
                return String(text[m])
            }
        }
        // 兜底：modal_id
        if let m = text.range(of: modalIDPattern, options: .regularExpression) {
            let seg = String(text[m])
            let id = seg.replacingOccurrences(of: "modal_id=", with: "")
            if !id.isEmpty { return "https://www.douyin.com/video/\(id)" }
        }
        return nil
    }

    /// 跟随短链重定向，解析出 aweme_id。
    static func resolveAwemeID(from link: String) async throws -> String {
        // 已是长链：直接提取
        if let m = link.range(of: "(?:video|note)/([0-9]+)", options: .regularExpression) {
            let seg = String(link[m]).split(separator: "/").last.map(String.init) ?? ""
            if let id = seg.split(separator: "?").first.map(String.init), id.allSatisfy(\.isNumber) {
                return id
            }
        }
        if let m = link.range(of: modalIDPattern, options: .regularExpression) {
            let id = String(link[m]).replacingOccurrences(of: "modal_id=", with: "")
            if !id.isEmpty { return id }
        }
        // 短链：跟随重定向，取最终 URL
        guard let url = URL(string: link) else { throw ParseError.noVideoID }
        var request = URLRequest(url: url)
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        do {
            let (_, resp) = try await URLSession.shared.data(for: request)
            let finalURL = resp.url?.absoluteString ?? ""
            if let m = finalURL.range(of: "(?:video|note)/([0-9]+)", options: .regularExpression) {
                let seg = String(finalURL[m]).split(separator: "/").last.map(String.init) ?? ""
                if let id = seg.split(separator: "?").first.map(String.init) { return id }
            }
            if let m = finalURL.range(of: modalIDPattern, options: .regularExpression) {
                return String(finalURL[m]).replacingOccurrences(of: "modal_id=", with: "")
            }
        } catch {
            throw ParseError.pageFetchFailed
        }
        throw ParseError.noVideoID
    }

    // MARK: - share 页 HTML 解析

    /// 从 share 页 HTML 的 window._ROUTER_DATA 中提取作品信息。
    static func extractVideoInfo(from data: Data, awemeID: String) throws -> ParsedVideo {
        guard let html = String(data: data, encoding: .utf8) else {
            throw ParseError.dataNotFound
        }
        guard let jsonStart = html.range(of: "window._ROUTER_DATA\\s*=\\s*", options: .regularExpression) else {
            throw ParseError.dataNotFound
        }
        let jsonString = String(html[jsonStart.upperBound...])
        guard let jsonEnd = jsonString.range(of: "</script>") else {
            throw ParseError.dataNotFound
        }
        var payload = String(jsonString[..<jsonEnd.lowerBound]).trimmingCharacters(in: .whitespaces)
        if payload.hasSuffix(";") { payload.removeLast() }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let loaderData = obj["loaderData"] as? [String: Any] else {
            throw ParseError.dataNotFound
        }
        // loaderData 含多个页面（如 video_layout 与 video_(id)/page）。
        // 不能按 key 前缀匹配（Swift 字典顺序随机、key 也可能变化），
        // 改为结构驱动：找第一个包含 videoInfoRes 的页面字典。
        guard let page = loaderData.values
                .compactMap({ $0 as? [String: Any] })
                .first(where: { $0["videoInfoRes"] is [String: Any] }),
              let videoInfoRes = page["videoInfoRes"] as? [String: Any],
              let itemList = videoInfoRes["item_list"] as? [[String: Any]],
              let item = itemList.first else {
            throw ParseError.dataNotFound
        }

        let title = (item["desc"] as? String) ?? "未命名作品"
        let author = ((item["author"] as? [String: Any])?["nickname"] as? String) ?? ""
        let video = item["video"] as? [String: Any] ?? [:]
        let playAddr = video["play_addr"] as? [String: Any] ?? [:]
        let urlList = playAddr["url_list"] as? [String] ?? []
        let uri = (playAddr["uri"] as? String) ?? ""

        // playwm（带水印）→ play（无水印）
        var playString: String?
        for u in urlList where u.contains("/play") {
            playString = u.replacingOccurrences(of: "playwm", with: "play")
        }
        if playString == nil, !uri.isEmpty {
            playString = "https://aweme.snssdk.com/aweme/v1/play/?video_id=\(uri)&ratio=720p&line=0"
        }
        guard let playStr = playString, let playURL = URL(string: playStr) else {
            throw ParseError.dataNotFound
        }

        let coverList = (video["cover"] as? [String: Any])?["url_list"] as? [String]
        let coverURL = coverList?.first.flatMap(URL.init(string:))
        let durationMs = item["duration"] as? Int

        let isImageNote = ((item["images"] as? [Any])?.isEmpty == false)
            || ((item["image_infos"] as? [String: Any])?.isEmpty == false)

        if isImageNote {
            throw ParseError.imageNoteNotSupported
        }

        return ParsedVideo(
            awemeId: (item["aweme_id"] as? String) ?? awemeID,
            title: title,
            author: author,
            playURL: playURL,
            coverURL: coverURL,
            durationMs: durationMs,
            isImageNote: false
        )
    }
}
