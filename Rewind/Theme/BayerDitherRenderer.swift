import CoreGraphics
import UIKit

/// Exact native Swift/CoreGraphics port of Rewind's 4x4 Bayer color dither
/// from `resources/js/components/DitheredImage.tsx`.
///
/// Crops to a centered square, resamples to `pixels x pixels`, and quantizes each RGB channel
/// to 4 shades (`0, 85, 170, 255`) using the 4x4 ordered Bayer threshold matrix.
/// In Game Boy mode it quantizes brightness to that screen's four greens instead.
/// Running on a 32..112px square bitmap takes <0.5ms and requires zero external shaders or toolchains.
enum BayerDitherRenderer {
    // 4x4 ordered-dither thresholds matching `BAYER` in `DitheredImage.tsx`.
    private static let bayer: [Int] = [
         0,  8,  2, 10,
        12,  4, 14,  6,
         3, 11,  1,  9,
        15,  7, 13,  5,
    ]

    private static let shades = 4
    private static let step: Double = 255.0 / Double(shades - 1) // 85.0

    /// The Game Boy's own four shades, darkest first.
    private static let gameBoy: [(UInt8, UInt8, UInt8)] = [(15, 56, 15), (48, 98, 48), (139, 172, 15), (155, 188, 15)]

    static func dither(_ image: UIImage, pixels: Int, palette: DitherPalette = .colour) -> UIImage? {
        let size = max(pixels, 8)
        guard let cgImage = image.cgImage else { return nil }

        let srcW = cgImage.width
        let srcH = cgImage.height
        let side = min(srcW, srcH)
        guard side > 0 else { return nil }

        let cropRect = CGRect(
            x: (srcW - side) / 2,
            y: (srcH - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }

        let bytesPerRow = size * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * size)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &buffer,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))

        for y in 0..<size {
            let bayerRow = (y & 3) * 4
            for x in 0..<size {
                let threshold = bayer[bayerRow + (x & 3)]
                let offset = ((Double(threshold) + 0.5) / 16.0 - 0.5) * step
                let idx = (y * size + x) * 4

                if palette == .gameBoy {
                    let light = Double(buffer[idx]) * 0.299
                        + Double(buffer[idx + 1]) * 0.587
                        + Double(buffer[idx + 2]) * 0.114
                    let shade = max(0, min(shades - 1, Int(((light + offset) / step).rounded())))
                    (buffer[idx], buffer[idx + 1], buffer[idx + 2]) = gameBoy[shade]
                    continue
                }

                for channel in 0..<3 {
                    let value = Double(buffer[idx + channel]) + offset
                    let quantized = (value / step).rounded() * step
                    buffer[idx + channel] = UInt8(max(0.0, min(255.0, quantized)))
                }
            }
        }

        guard let outputCG = context.makeImage() else { return nil }
        return UIImage(cgImage: outputCG, scale: 1.0, orientation: .up)
    }
}
