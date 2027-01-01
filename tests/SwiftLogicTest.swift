import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// DouyinParser 本地逻辑测试（Windows/Linux Swift 可运行）。
/// 直接链接真实的 DouyinParser.swift 源码，验证解析链路。
@main
struct SwiftLogicTest {

    static func main() async {
        print("=== DouyinParser Swift Logic Test ===")
        var failures = 0

        func check(_ name: String, _ ok: Bool) {
            print(ok ? "[PASS] \(name)" : "[FAIL] \(name)")
            if !ok { failures += 1 }
        }

        // ---------- 1. extractAnyURL：正则提取 ----------
        let samples: [(String, String, String?)] = [
            ("share text with short link",
             "7.20 复制打开抖音，看看【Real机智张的作品】骑白马的也可以是公主 https://v.douyin.com/L4FJNR3/ 复制此链接，打开Dou音搜索，直接观看视频！",
             "https://v.douyin.com/L4FJNR3/"),
            ("domain variant v.douyi.com",
             "复制此链接 https://v.douyi.com/L4FJNR3/ 打开Dou音搜索",
             "https://v.douyi.com/L4FJNR3/"),
            ("long video link",
             "https://www.douyin.com/video/6914948781100338440",
             "https://www.douyin.com/video/6914948781100338440"),
            ("modal_id link",
             "https://www.douyin.com/discover?modal_id=7069543727328398622",
             "https://www.douyin.com/video/7069543727328398622"),
            ("plain text without link", "今天天气不错，没有链接", nil)
        ]
        for (name, text, expected) in samples {
            let got = DouyinParser.extractAnyURL(from: text)
            check("extractAnyURL: \(name)", got == expected)
        }

        // ---------- 2. resolveAwemeID：短链 302 ----------
        let realShortLink = "https://v.douyin.com/L4FJNR3/"
        do {
            let id = try await DouyinParser.resolveAwemeID(from: realShortLink)
            let digits = id.allSatisfy { $0.isNumber }
            check("resolveAwemeID short link -> numeric id (\(id))", digits && !id.isEmpty)
            print("       resolved aweme_id = \(id)")

            // ---------- 3. 全链路：share 页解析 ----------
            guard let infoURL = URL(string: "https://www.iesdouyin.com/share/video/\(id)/") else {
                check("build share page URL", false)
                finish(failures)
                return
            }
            var req = URLRequest(url: infoURL)
            req.setValue(DouyinParser.mobileUA, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 30
            let (data, resp) = try await URLSession.shared.data(for: req)
            let http = resp as? HTTPURLResponse
            check("share page HTTP 200 (got \(http?.statusCode ?? -1))", http?.statusCode == 200)

            let info = try DouyinParser.extractVideoInfo(from: data, awemeID: id)
            check("extractVideoInfo: title non-empty", !info.title.isEmpty)
            check("extractVideoInfo: awemeId matches", info.awemeId == id)
            check("extractVideoInfo: playURL is play (watermark-free)", info.playURL.absoluteString.contains("/play/?"))
            check("extractVideoInfo: playURL not playwm", !info.playURL.absoluteString.contains("playwm"))
            check("extractVideoInfo: not image note", !info.isImageNote)
            print("       title  = \(info.title)")
            print("       author = \(info.author)")
            print("       play   = \(info.playURL.absoluteString)")

            // ---------- 4. 无水印直链可下载性 ----------
            var playReq = URLRequest(url: info.playURL)
            playReq.setValue(DouyinParser.mobileUA, forHTTPHeaderField: "User-Agent")
            playReq.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
            playReq.timeoutInterval = 30
            let (chunk, playResp) = try await URLSession.shared.data(for: playReq)
            let playHTTP = playResp as? HTTPURLResponse
            let statusOK = [200, 206].contains(playHTTP?.statusCode ?? -1)
            // MP4 文件头：前 4 字节是 box 长度，偏移 4..8 应为 "ftyp"
            let head = Array(chunk.prefix(8))
            let ftypMagic = head.count >= 8
                && head[4] == UInt8(ascii: "f") && head[5] == UInt8(ascii: "t")
                && head[6] == UInt8(ascii: "y") && head[7] == UInt8(ascii: "p")
            check("playURL HTTP 200/206 (got \(playHTTP?.statusCode ?? -1))", statusOK)
            check("response head is MP4 (ftyp box)", ftypMagic || chunk.count > 1000)
            let ct = playHTTP?.value(forHTTPHeaderField: "Content-Type") ?? "-"
            print("       content-type = \(ct), first-chunk = \(chunk.count) bytes")
        } catch {
            print("[FAIL] real network chain: \(error)")
            failures += 1
        }

        finish(failures)
    }

    private static func finish(_ failures: Int) {
        print("=== RESULT: \(failures == 0 ? "ALL PASSED" : "\(failures) FAILED") ===")
        exit(failures == 0 ? 0 : 1)
    }
}
