import Foundation
import UIKit
import CoreImage
import ImageIO
import PhotosUI
import UniformTypeIdentifiers
import Capacitor

// Giải mã ảnh RAW (DNG, CR2, CR3, NEF, ARW, RAF...) bằng bộ giải mã có sẵn của Apple (Core Image, CIRAWFilter).
// JS gọi: Capacitor.Plugins.NangRaw
//   decode({ data, name, maxSide }) -> { path, width, height }
//     data: base64 của nguyên file RAW (không có tiền tố data:), name: tên file gốc để đoán định dạng,
//     maxSide: cạnh dài tối đa, 0 = giữ đủ độ phân giải (vẫn tự giới hạn ~50MP).
//   pick({ maxSide }) -> { path, width, height, name, raw } hoặc { cancelled: true }
//     Mở thư viện Ảnh, lấy đúng file gốc (không để iOS đổi sang JPEG), RAW thì rửa bằng CIRAWFilter,
//     ảnh thường thì trả nguyên file.
// path là đường dẫn tuyệt đối tới JPEG 0.95, sRGB, đã xoay đúng chiều, trong thư mục tạm. JS đọc qua Capacitor.convertFileSrc(path).

@objc(NangRawPlugin)
public class NangRawPlugin: CAPPlugin, CAPBridgedPlugin, PHPickerViewControllerDelegate {
    public let identifier = "NangRawPlugin"
    public let jsName = "NangRaw"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "decode", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pick", returnType: CAPPluginReturnPromise)
    ]

    private static let maxPixels: CGFloat = 50_000_000
    private let work = DispatchQueue(label: "nangfilm.raw", qos: .userInitiated)
    private lazy var context: CIContext = CIContext(options: [
        .workingFormat: CIFormat.RGBAh,
        .cacheIntermediates: false
    ])
    private var pickCall: CAPPluginCall?
    private var pickMaxSide: CGFloat = 0

    // MARK: decode

    @objc func decode(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), !b64.isEmpty else {
            call.reject("Không có dữ liệu ảnh RAW")
            return
        }
        let name = call.getString("name") ?? "anh.dng"
        let maxSide = CGFloat(call.getDouble("maxSide") ?? 0)
        work.async {
            guard let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else {
                call.reject("Dữ liệu ảnh RAW bị hỏng")
                return
            }
            let ext = (name as NSString).pathExtension.isEmpty ? "dng" : (name as NSString).pathExtension
            let src = Self.tempURL(ext: ext)
            do {
                try data.write(to: src)
                defer { try? FileManager.default.removeItem(at: src) }
                let out = try self.develop(url: src, maxSide: maxSide)
                call.resolve(["path": out.url.path, "width": out.width, "height": out.height])
            } catch let e as RawError {
                call.reject(e.message)
            } catch {
                call.reject("Không rửa được ảnh RAW này")
            }
        }
    }

    // MARK: pick (thư viện Ảnh)

    @objc func pick(_ call: CAPPluginCall) {
        pickMaxSide = CGFloat(call.getDouble("maxSide") ?? 0)
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else {
                call.reject("Không mở được thư viện Ảnh")
                return
            }
            self.pickCall?.resolve(["cancelled": true])
            self.pickCall = call
            var cfg = PHPickerConfiguration()
            cfg.filter = .images
            cfg.selectionLimit = 1
            // Giữ đúng file gốc: không để iOS chuyển RAW/HEIC sang JPEG.
            cfg.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: cfg)
            picker.delegate = self
            vc.present(picker, animated: true)
        }
    }

    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let call = pickCall else { return }
        pickCall = nil
        guard let provider = results.first?.itemProvider else {
            call.resolve(["cancelled": true])
            return
        }
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let rawType = types.first { $0.conforms(to: .rawImage) }
        let type = rawType ?? types.first { $0.conforms(to: .image) } ?? .image
        let maxSide = pickMaxSide
        provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, err in
            guard let url = url else {
                call.reject("Không lấy được ảnh từ thư viện")
                return
            }
            // File tạm của iOS chỉ còn trong lúc này: chép ra trước.
            let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "jpg") : url.pathExtension
            let copy = Self.tempURL(ext: ext)
            do {
                try FileManager.default.copyItem(at: url, to: copy)
            } catch {
                call.reject("Không lấy được ảnh từ thư viện")
                return
            }
            let name = provider.suggestedName.map { $0 + "." + ext } ?? url.lastPathComponent
            self.work.async {
                if rawType == nil {
                    // Ảnh thường: trả nguyên file cho app web tự đọc.
                    let size = Self.pixelSize(url: copy)
                    call.resolve(["path": copy.path, "width": size.width, "height": size.height, "name": name, "raw": false])
                    return
                }
                defer { try? FileManager.default.removeItem(at: copy) }
                do {
                    let out = try self.develop(url: copy, maxSide: maxSide)
                    call.resolve(["path": out.url.path, "width": out.width, "height": out.height, "name": name, "raw": true])
                } catch let e as RawError {
                    call.reject(e.message)
                } catch {
                    call.reject("Không rửa được ảnh RAW này")
                }
            }
        }
    }

    // MARK: rửa ảnh

    private struct RawError: Error { let message: String }

    private func develop(url: URL, maxSide: CGFloat) throws -> (url: URL, width: Int, height: Int) {
        guard let raw = CIRAWFilter(imageURL: url) else {
            throw RawError(message: "Máy chưa hỗ trợ định dạng RAW này")
        }
        // Cân trắng và phơi sáng mặc định của máy ảnh. Không thêm nét, giảm nhiễu nhẹ theo mặc định của Apple.
        if raw.isLensCorrectionSupported { raw.isLensCorrectionEnabled = true }
        if raw.isSharpnessSupported { raw.sharpnessAmount = 0 }
        if raw.isDetailSupported { raw.detailAmount = 0 }

        let native = raw.nativeSize // đã tính theo chiều xoay
        let w = max(native.width, 1), h = max(native.height, 1)
        var scale: CGFloat = 1
        if maxSide > 0 { scale = min(scale, maxSide / max(w, h)) }
        scale = min(scale, sqrt(Self.maxPixels / (w * h)))
        if scale < 1 { raw.scaleFactor = Float(scale) }

        guard let image = raw.outputImage else {
            throw RawError(message: "Máy chưa hỗ trợ định dạng RAW này")
        }
        let extent = image.extent.integral
        let out = Self.tempURL(ext: "jpg")
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw RawError(message: "Không rửa được ảnh RAW này")
        }
        let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try autoreleasepool {
            try context.writeJPEGRepresentation(of: image.cropped(to: extent), to: out, colorSpace: srgb, options: [key: 0.95])
        }
        return (out, Int(extent.width), Int(extent.height))
    }

    private static func tempURL(ext: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nangraw", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext.lowercased())
    }

    private static func pixelSize(url: URL) -> (width: Int, height: Int) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return (0, 0) }
        let w = p[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
        let o = p[kCGImagePropertyOrientation] as? Int ?? 1
        return o >= 5 ? (h, w) : (w, h)
    }
}

// Bộ điều khiển chính của app: như của Capacitor, thêm plugin NangRaw viết riêng trong app.
class NangBridgeViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(NangRawPlugin())
    }
}
