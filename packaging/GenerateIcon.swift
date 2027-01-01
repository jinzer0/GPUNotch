import AppKit

@main @MainActor
enum GenerateIcon {
    private static let size: CGFloat = 1024
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func main() throws {
        let iconSet = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
        for pointSize in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = pointSize * scale
                let context = CGContext(
                    data: nil,
                    width: pixels,
                    height: pixels,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )!
                let ratio = CGFloat(pixels) / size
                context.translateBy(x: 0, y: CGFloat(pixels))
                context.scaleBy(x: ratio, y: -ratio)
                drawIcon(in: context)

                let image = NSBitmapImageRep(cgImage: context.makeImage()!)
                let png = image.representation(using: .png, properties: [:])!
                let suffix = scale == 2 ? "@2x" : ""
                let name = "icon_\(pointSize)x\(pointSize)\(suffix).png"
                try png.write(to: iconSet.appendingPathComponent(name))
            }
        }
    }

    private static func drawIcon(in context: CGContext) {
        // Leave transparent margins for the rendered .icns bundle icon.
        let inset: CGFloat = 64
        let scale = (size - 2 * inset) / size
        let tile = CGRect(x: 0, y: 0, width: size, height: size)
        context.translateBy(x: inset, y: inset)
        context.scaleBy(x: scale, y: scale)
        context.addPath(CGPath(roundedRect: tile, cornerWidth: 223, cornerHeight: 223, transform: nil))
        context.clip()

        let background = CGGradient(
            colorsSpace: colorSpace,
            colors: [color(0x1a2b19), color(0x0a150d)] as CFArray,
            locations: [0, 1]
        )!
        context.drawLinearGradient(background, start: .zero, end: CGPoint(x: size, y: size), options: [])
        NotchedChipArtwork.drawBackplate(in: context, color: color(0x239845))
        NotchedChipArtwork.drawFace(in: context, color: color(0x32cd32))
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(
            colorSpace: colorSpace,
            components: [
                CGFloat((hex >> 16) & 255) / 255,
                CGFloat((hex >> 8) & 255) / 255,
                CGFloat(hex & 255) / 255,
                1,
            ]
        )!
    }
}
