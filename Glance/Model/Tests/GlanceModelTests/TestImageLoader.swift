import CoreGraphics
import CoreVideo
import Foundation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Turns a fixture PNG into a `CVPixelBuffer`, mirroring what `Capture` hands the real
/// pipeline, so tests can exercise `GemmaModelClient` without a real camera.
enum TestImageLoader {
    enum LoaderError: Error {
        case fixtureNotFound(String)
        case imageDecodeFailed(String)
        case pixelBufferCreationFailed
    }

    static func pixelBuffer(fromFixtureNamed name: String) throws -> CVPixelBuffer {
        guard let url = Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Fixtures") else {
            throw LoaderError.fixtureNotFound(name)
        }
        let data = try Data(contentsOf: url)
        guard let cgImage = cgImage(from: data) else {
            throw LoaderError.imageDecodeFailed(name)
        }
        return try pixelBuffer(from: cgImage)
    }

    private static func cgImage(from data: Data) -> CGImage? {
        #if canImport(UIKit)
        return UIImage(data: data)?.cgImage
        #elseif canImport(AppKit)
        return NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        return nil
        #endif
    }

    private static func pixelBuffer(from cgImage: CGImage) throws -> CVPixelBuffer {
        let width = cgImage.width
        let height = cgImage.height
        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB,
            attrs as CFDictionary, &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
            throw LoaderError.pixelBufferCreationFailed
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        )
        context?.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
