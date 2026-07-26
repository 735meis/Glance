import CoreImage
import CoreVideo
import Foundation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum ImageConversion {
    /// Gemma 3n's vision encoder consumes a 768 × 768 input. Sending a
    /// multi-megapixel camera JPEG wastes memory and caused a reproducible
    /// out-of-memory failure on the 4 GB iPad mini during image decoding.
    private static let maximumDimension: CGFloat = 768
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let colorSpace = CGColorSpaceCreateDeviceRGB()

    /// Converts a captured camera frame to JPEG bytes for the model's image input.
    /// Downsampling in Core Image avoids materializing a full-size CGImage and
    /// UIImage before compression, substantially reducing peak device memory.
    static func jpegData(from pixelBuffer: CVPixelBuffer, quality: CGFloat = 0.85) -> Data? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let longestEdge = max(ciImage.extent.width, ciImage.extent.height)
        let scale = min(1, maximumDimension / longestEdge)
        let modelImage = ciImage.transformed(
            by: CGAffineTransform(scaleX: scale, y: scale)
        )

        guard let cgImage = context.createCGImage(
            modelImage,
            from: modelImage.extent,
            format: .RGBA8,
            colorSpace: colorSpace
        ) else {
            return nil
        }

        #if canImport(UIKit)
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
        #elseif canImport(AppKit)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: quality]
        )
        #else
        return nil
        #endif
    }
}
