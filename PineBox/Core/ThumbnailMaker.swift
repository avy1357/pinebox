import Foundation
import AVFoundation
import UIKit

/// 用 AVAssetImageGenerator 从本地视频生成封面缩略图，并读取时长。
enum ThumbnailMaker {

    /// 生成封面 jpg。成功返回 true。
    @discardableResult
    static func generateCover(for videoURL: URL, to destURL: URL) -> Bool {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)
        do {
            let time = CMTime(seconds: 0.5, preferredTimescale: 600)
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            let uiImage = UIImage(cgImage: cgImage)
            guard let data = uiImage.jpegData(compressionQuality: 0.85) else { return false }
            try data.write(to: destURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// 读取视频时长（秒），失败返回 nil。
    static func durationSeconds(for videoURL: URL) -> Double? {
        let asset = AVURLAsset(url: videoURL)
        let seconds = CMTimeGetSeconds(asset.duration)
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }
}
