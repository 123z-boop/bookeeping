import SwiftUI
import ImageIO

struct ReceiptImageView: View {
    let filename: String
    @State private var preview: UIImage?
    @State private var loaded = false
    var body: some View {
        Group {
            if let preview { Image(uiImage: preview).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)) }
            else if loaded { Text("原始截图暂时无法读取，仍可编辑和保存账目。").font(.caption).foregroundStyle(.secondary) }
            else { ProgressView().frame(maxWidth: .infinity).frame(height: 70) }
        }.task(id: filename) {
            guard let url = AppStoragePaths.imageURL(filename) else { return }
            let image = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1000] as CFDictionary) else { return nil }
                return UIImage(cgImage: thumbnail)
            }.value
            guard !Task.isCancelled else { return }; preview = image; loaded = true
        }
    }
}
