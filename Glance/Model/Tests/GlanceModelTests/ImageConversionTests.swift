import CoreImage
import CoreVideo
import ImageIO
import XCTest
@testable import GlanceModel

final class ImageConversionTests: XCTestCase {
    func testDownsamplesLargeCameraFrameForGemma() throws {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            1_920,
            1_080,
            kCVPixelFormatType_32BGRA,
            nil,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)

        let buffer = try XCTUnwrap(pixelBuffer)
        let image = CIImage(color: .white).cropped(
            to: CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        )
        CIContext().render(image, to: buffer)

        let jpeg = try XCTUnwrap(ImageConversion.jpegData(from: buffer))
        let source = try XCTUnwrap(
            CGImageSourceCreateWithData(jpeg as CFData, nil)
        )
        let properties = try XCTUnwrap(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
        let width = try XCTUnwrap(properties[kCGImagePropertyPixelWidth] as? Int)
        let height = try XCTUnwrap(properties[kCGImagePropertyPixelHeight] as? Int)

        XCTAssertEqual(max(width, height), 768)
        XCTAssertLessThan(min(width, height), 768)
    }
}
