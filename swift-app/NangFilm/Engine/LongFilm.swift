import AVFoundation
import CoreImage
import CoreVideo
import Metal

/// Gộp một video có sẵn thành ảnh phơi sáng, dùng đúng lõi của kiểu chụp phơi sáng.
enum LongFilm {
    static let most = 20.0            // video dài hơn thì chỉ lấy ngần này giây đầu
    enum Fail: LocalizedError {
        case unreadable, short, left
        var errorDescription: String? {
            switch self {
            case .unreadable: tr("Không đọc được video này.")
            case .left: tr("Chưa gộp xong vì bạn rời app. Mở lại video để gộp nhé.")
            case .short: tr("Video quá ngắn hoặc rung quá nhiều, chưa gộp được.")
            }
        }
    }

    /// Trả về ảnh HEIC trong thư mục tạm. `told` nhận phần đã làm, 0 đến 1.
    static func merge(_ url: URL, told: @escaping (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Fail.unreadable }
        // bản dựng này tự xoay video cho đúng chiều và đưa video HDR về màu thường
        let made = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        made.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; made.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; made.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let length = min(most, try await asset.load(.duration).seconds), reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: length, preferredTimescale: 600))
        let out = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true])
        out.videoComposition = made; out.alwaysCopiesSampleData = false
        guard length > 0, reader.canAdd(out) else { throw Fail.unreadable }; reader.add(out)
        var cache: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, GPU.chip, nil, &cache)
        guard let cache, reader.startReading() else { throw Fail.unreadable }
        let long = LongShot(seconds: length); var n = 0
        while true {
            if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
            let more = try autoreleasepool { () throws -> Bool in
                guard let s = out.copyNextSampleBuffer() else { return false }
                guard let pb = CMSampleBufferGetImageBuffer(s) else { return true }
                let t = CMSampleBufferGetPresentationTimeStamp(s).seconds; var m: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &m)
                guard let m, let x = CVMetalTextureGetTexture(m), long.add(pb, x, at: t, hold: (m, s)) else { throw PhotoError.memory }
                if long.broken { throw Fail.left }; n += 1; if n % 10 == 0 { told(min(1, t / length)) }
                return true
            }
            if !more { break }
        }
        if reader.status == .failed { throw (reader.error as NSError?)?.code == -11847 ? Fail.left : Fail.unreadable }     // AVError.operationInterrupted, macOS không có tên này
        // quá nửa số khung bị bỏ vì máy lia đi chỗ khác: gộp ra cũng nhòe
        guard long.count >= 8, long.count > long.skipped, let t = long.develop(side: nil, wait: true) else { throw long.broken ? Fail.left : Fail.short }
        guard let i = CIImage(mtlTexture: t, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])?.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(t.height))) else { throw PhotoError.memory }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("gop-\(UUID().uuidString).heic")
        try Photo.ci.writeHEIF10Representation(of: i, to: u, colorSpace: Photo.p3, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95])
        return u
    }
}
