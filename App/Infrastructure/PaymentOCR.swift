import Foundation
import Vision
import ImageIO
import BookkeepingCore

enum PaymentOCR {
    static func recognize(data: Data, capturedAt: Date) async throws -> PaymentRecognition {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RecognitionError.invalidImage }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let orientation = CGImagePropertyOrientation(rawValue: (properties?[kCGImagePropertyOrientation] as? UInt32) ?? 1) ?? .up
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
            try handler.perform([request])
            let lines = (request.results ?? []).compactMap { observation -> RecognizedLine? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return .init(text: candidate.string, confidence: candidate.confidence, x: Double(observation.boundingBox.minX), y: Double(observation.boundingBox.midY), height: Double(observation.boundingBox.height))
            }
            return PaymentParser.parse(lines: lines, capturedAt: capturedAt)
        }.value
    }
    enum RecognitionError: LocalizedError {
        case invalidImage, tooLarge
        var errorDescription: String? { self == .invalidImage ? "这张图片暂时无法读取，请选择有效的付款截图。" : "图片超过 20 MB，请选择较小的付款截图。" }
    }
}
