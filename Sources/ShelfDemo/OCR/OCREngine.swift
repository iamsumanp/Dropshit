import Foundation
import Vision
import CoreGraphics

/// One recognized line of text. `boundingBox` uses Vision's native
/// normalized-bottom-up convention: origin at lower-left of the image,
/// values in 0...1.
struct RecognizedLine: Equatable, Sendable {
    let text: String
    let boundingBox: CGRect
}

/// Vision wrapper. `async` so callers on the main actor hop off it.
enum OCREngine {
    static func recognize(image: CGImage) async throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        // `perform` is synchronous. Reading `results` afterwards, rather than
        // resuming a continuation from the completion handler, avoids the
        // crash when Vision reports one failure through both paths.
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])

        return (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map {
                RecognizedLine(text: $0.string, boundingBox: observation.boundingBox)
            }
        }
    }
}
