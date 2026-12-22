import SwiftUI
import UIKit

/// The pixels an animation draws on, one `UInt32` per cell.
struct PixelCanvas {
    let columns: Int
    let rows: Int
    let isDark: Bool
    var pixels: [UInt32]

    init(columns: Int, rows: Int, isDark: Bool, pixels: [UInt32]? = nil) {
        self.columns = columns
        self.rows = rows
        self.isDark = isDark
        self.pixels = pixels ?? [UInt32](repeating: 0, count: columns * rows)
    }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < columns && y < rows
    }
}

/// Something drawn cell by cell on a `PixelSurface`.
@MainActor
protocol PixelAnimation: AnyObject {
    /// Set by the surface showing this animation. Call it after changing something that needs drawing.
    var wake: (() -> Void)? { get set }

    /// Draws one frame on a blank canvas. Returns false once nothing is moving, which stops the display link
    /// (leaving this frame up) until `wake` is called.
    func draw(on canvas: inout PixelCanvas, now: CFTimeInterval, elapsed: Double) -> Bool
}

/// Shows a `PixelAnimation` with hard-edged pixels. Costs nothing while the animation is at rest.
struct PixelSurface: UIViewRepresentable {
    enum Grid {
        /// Square cells this many points across, as many as fit.
        case cells(CGFloat)
        /// A square picture this many cells across, stretched to the view.
        case square(Int)
    }

    let animation: any PixelAnimation
    let grid: Grid

    func makeUIView(context: Context) -> PixelSurfaceView {
        PixelSurfaceView(animation: animation, grid: grid)
    }

    func updateUIView(_ view: PixelSurfaceView, context: Context) {
        view.show(animation)
    }
}

final class PixelSurfaceView: UIView {
    private var animation: any PixelAnimation
    private let grid: PixelSurface.Grid
    private let picture = CALayer()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    /// Reused across frames so 60–120Hz animations don't churn ~100 KB arrays every frame.
    private var pixelBuffer: [UInt32] = []

    init(animation: any PixelAnimation, grid: PixelSurface.Grid) {
        self.animation = animation
        self.grid = grid
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        picture.magnificationFilter = .nearest
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer.addSublayer(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Created in code only") }

    func show(_ next: any PixelAnimation) {
        guard next !== animation else { return }
        animation.wake = nil
        animation = next
        connect()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            sleep()
            animation.wake = nil
        } else {
            connect()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        start()
    }

    private func connect() {
        guard window != nil else { return }
        animation.wake = { [weak self] in self?.start() }
        start()
    }

    private func start() {
        guard window != nil, link == nil else { return }
        last = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func sleep() {
        link?.invalidate()
        link = nil
    }

    @objc private func step() {
        let columns: Int, rows: Int
        switch grid {
        case .cells(let size):
            columns = Int((bounds.width / size).rounded(.up))
            rows = Int((bounds.height / size).rounded(.up))
            picture.frame = CGRect(x: 0, y: 0, width: CGFloat(columns) * size, height: CGFloat(rows) * size)
        case .square(let size):
            columns = size
            rows = size
            picture.frame = bounds
        }
        guard columns > 0, rows > 0, !bounds.isEmpty else { return }

        let now = CACurrentMediaTime()
        // A stall shouldn't throw everything across the screen when frames come back.
        let elapsed = min(0.05, max(0, now - last))
        last = now

        let count = columns * rows
        if pixelBuffer.count != count {
            pixelBuffer = [UInt32](repeating: 0, count: count)
        } else {
            pixelBuffer.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    memset(base, 0, raw.count)
                }
            }
        }
        var canvas = PixelCanvas(
            columns: columns,
            rows: rows,
            isDark: traitCollection.userInterfaceStyle == .dark,
            pixels: pixelBuffer
        )
        let isMoving = animation.draw(on: &canvas, now: now, elapsed: elapsed)
        pixelBuffer = canvas.pixels
        picture.contents = PixelBitmap.image(pixelBuffer, width: columns, height: rows)
        if !isMoving {
            sleep()
        }
    }
}

/// Raw pixels in RGBA byte order, to and from Core Graphics.
enum PixelBitmap {
    private static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

    /// An opaque `0xRRGGBB` colour as one RGBA pixel (little-endian, so red is the lowest byte).
    static func pack(_ hex: UInt32) -> UInt32 {
        0xFF00_0000 | (hex & 0xFF) << 16 | (hex & 0xFF00) | (hex >> 16) & 0xFF
    }

    static func image(_ pixels: [UInt32], width: Int, height: Int) -> CGImage? {
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// The pixels of a square picture, one per cell of a `size`×`size` grid.
    static func pixels(of image: UIImage, size: Int) -> [UInt32]? {
        guard let cgImage = image.cgImage else { return nil }
        var pixels = [UInt32](repeating: 0, count: size * size)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return drawn ? pixels : nil
    }
}
