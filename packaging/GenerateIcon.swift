import AppKit

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let iconSet = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: colorSpace,
        components: [
            CGFloat((hex >> 16) & 255) / 255,
            CGFloat((hex >> 8) & 255) / 255,
            CGFloat(hex & 255) / 255,
            alpha,
        ]
    )!
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
             radius: CGFloat) -> CGPath {
    CGPath(
        roundedRect: CGRect(x: x, y: y, width: width, height: height),
        cornerWidth: radius,
        cornerHeight: radius,
        transform: nil
    )
}

func fill(_ path: CGPath, with color: CGColor, in context: CGContext) {
    context.addPath(path)
    context.setFillColor(color)
    context.fillPath()
}

func drawIcon(in context: CGContext) {
    let enclosure = rounded(62, 62, 900, 900, radius: 205)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -17), blur: 26, color: color(0x070b12, alpha: 0.48))
    fill(enclosure, with: color(0x101820), in: context)
    context.restoreGState()

    context.saveGState()
    context.addPath(enclosure)
    context.clip()
    let background = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0x24404d), color(0x111c29), color(0x0a111b)] as CFArray,
        locations: [0, 0.58, 1]
    )!
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 205, y: 955),
        end: CGPoint(x: 845, y: 75),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()
    context.addPath(rounded(64, 64, 896, 896, radius: 204))
    context.setStrokeColor(color(0xbce8ee, alpha: 0.19))
    context.setLineWidth(4)
    context.strokePath()

    let display = rounded(158, 237, 708, 551, radius: 92)
    fill(display, with: color(0x0c1621), in: context)
    context.addPath(display)
    context.setStrokeColor(color(0x45616e))
    context.setLineWidth(15)
    context.strokePath()

    // The camera cutout hangs from the top edge of the display.
    fill(rounded(345, 711, 334, 91, radius: 43), with: color(0x040a12), in: context)
    context.setFillColor(color(0x6deccd))
    context.fillEllipse(in: CGRect(x: 496, y: 743, width: 32, height: 32))

    let chip = rounded(361, 335, 302, 302, radius: 59)
    let teal = color(0x50e8c1)
    for offset in [CGFloat(429), 512, 595] {
        fill(rounded(offset - 12, 617, 24, 57, radius: 12), with: teal, in: context)
        fill(rounded(offset - 12, 299, 24, 57, radius: 12), with: teal, in: context)
        fill(rounded(325, offset - 26, 57, 24, radius: 12), with: teal, in: context)
        fill(rounded(642, offset - 26, 57, 24, radius: 12), with: teal, in: context)
    }
    fill(chip, with: color(0x153539), in: context)
    context.addPath(chip)
    context.setStrokeColor(teal)
    context.setLineWidth(19)
    context.strokePath()

    // A small utilization graph stays recognizable at Finder's smallest sizes.
    let graph = CGMutablePath()
    graph.move(to: CGPoint(x: 403, y: 481))
    graph.addLine(to: CGPoint(x: 452, y: 481))
    graph.addLine(to: CGPoint(x: 485, y: 534))
    graph.addLine(to: CGPoint(x: 530, y: 440))
    graph.addLine(to: CGPoint(x: 566, y: 497))
    graph.addLine(to: CGPoint(x: 620, y: 497))
    context.addPath(graph)
    context.setStrokeColor(color(0x9df9dc))
    context.setLineWidth(22)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.strokePath()

    fill(rounded(369, 175, 286, 14, radius: 7), with: color(0x7c96a3, alpha: 0.6), in: context)
}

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
        let ratio = CGFloat(pixels) / 1024
        context.scaleBy(x: ratio, y: ratio)
        drawIcon(in: context)

        let image = NSBitmapImageRep(cgImage: context.makeImage()!)
        let png = image.representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(pointSize)x\(pointSize)\(suffix).png"
        try png.write(to: iconSet.appendingPathComponent(name))
    }
}
