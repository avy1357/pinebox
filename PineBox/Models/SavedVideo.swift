import Foundation

/// 一条已保存到本地视频库的作品。
struct SavedVideo: Identifiable, Codable, Equatable, Hashable {
    /// 本地唯一标识（与文件名对应）
    let id: UUID
    /// 抖音作品 ID（aweme_id）
    var awemeId: String
    /// 作品标题 / 文案
    var title: String
    /// 作者昵称
    var author: String
    /// 时长（秒），接口未提供时为 nil
    var duration: Double?
    /// 视频文件名（位于 Documents/Videos/ 下）
    var fileName: String
    /// 封面文件名（位于 Documents/Thumbnails/ 下），可能为 nil
    var coverFileName: String?
    /// 收藏时间
    var addedAt: Date
    /// 是否收藏
    var isFavorite: Bool
    /// 文件大小（字节）
    var sizeBytes: Int64?
    /// 作品类型：video / imageNote
    var kind: String

    var isImageNote: Bool { kind == "imageNote" }
}

/// 解析结果（下载前的中间产物）。
struct ParsedVideo {
    var awemeId: String
    var title: String
    var author: String
    /// 无水印播放直链（跟随 302 即为 mp4）
    var playURL: URL
    /// 封面直链（带签名，会过期，仅用于预览）
    var coverURL: URL?
    /// 时长（毫秒，接口原始值）
    var durationMs: Int?
    /// 是否为图集作品
    var isImageNote: Bool
}
