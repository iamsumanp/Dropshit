import CoreGraphics
import XCTest
@testable import ShelfDemo

final class PDFOCRTests: XCTestCase {
    func test_extractText_reports_no_text_for_blank_pdf() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("blank-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 200, height: 200)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        ctx.endPDFPage()
        ctx.closePDF()

        do {
            let text = try await PDFOCR.extractText(source: url, progress: { _ in })
            XCTFail("Expected noTextFound, got: \(text)")
        } catch {
            XCTAssertEqual(error as? OCRError, .noTextFound)
        }
    }
}
