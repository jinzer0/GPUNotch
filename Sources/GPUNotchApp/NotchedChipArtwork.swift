import CoreGraphics

enum NotchedChipArtwork {
    // The two layers share a 1024-point canvas with its origin at the top left.
    static let bounds = CGRect(x: 220, y: 249, width: 584, height: 516)
    private static let body = CGRect(x: 279, y: 249, width: 438, height: 405)
    private static let notchDepth: CGFloat = 113

    static func drawBackplate(in context: CGContext, color: CGColor) {
        context.saveGState()
        let cutoff = body.minY + notchDepth + 45
        context.clip(to: CGRect(x: 0, y: cutoff, width: 1024, height: 1024 - cutoff))
        context.translateBy(x: 28, y: 58)
        drawFace(in: context, color: color)
        context.restoreGState()
    }

    static func drawFace(in context: CGContext, color: CGColor) {
        let pinLength: CGFloat = 79
        let pinWidth: CGFloat = 51
        let overlap: CGFloat = 20
        let pinRadius = pinWidth * 0.34
        context.setFillColor(color)

        for fraction in [0.32, 0.65] as [CGFloat] {
            let y = body.minY + body.height * fraction - pinWidth / 2
            for x in [body.minX - pinLength + overlap, body.maxX - overlap] {
                let pin = CGRect(x: x, y: y, width: pinLength, height: pinWidth)
                context.addPath(CGPath(roundedRect: pin, cornerWidth: pinRadius, cornerHeight: pinRadius, transform: nil))
                context.fillPath()
            }
        }
        for fraction in [0.34, 0.66] as [CGFloat] {
            let x = body.minX + body.width * fraction - pinWidth / 2
            let pin = CGRect(x: x, y: body.maxY - overlap, width: pinWidth, height: pinLength * 0.92)
            context.addPath(CGPath(roundedRect: pin, cornerWidth: pinRadius, cornerHeight: pinRadius, transform: nil))
            context.fillPath()
        }

        context.addPath(faceOutline())
        context.fillPath()
    }

    private static func faceOutline() -> CGPath {
        let radius: CGFloat = 66
        let middle = body.midX
        let halfNotchWidth: CGFloat = 173 / 2
        let halfNotchFloor = halfNotchWidth * 0.53
        let floor = body.minY + notchDepth
        let path = CGMutablePath()

        path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
        path.addLine(to: CGPoint(x: middle - halfNotchWidth, y: body.minY))
        path.addCurve(to: CGPoint(x: middle - halfNotchFloor, y: floor),
                      control1: CGPoint(x: middle - halfNotchWidth * 0.69, y: body.minY),
                      control2: CGPoint(x: middle - halfNotchWidth * 0.84, y: floor))
        path.addLine(to: CGPoint(x: middle + halfNotchFloor, y: floor))
        path.addCurve(to: CGPoint(x: middle + halfNotchWidth, y: body.minY),
                      control1: CGPoint(x: middle + halfNotchWidth * 0.84, y: floor),
                      control2: CGPoint(x: middle + halfNotchWidth * 0.69, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX - radius, y: body.minY))
        path.addQuadCurve(to: CGPoint(x: body.maxX, y: body.minY + radius),
                          control: CGPoint(x: body.maxX, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: body.maxX - radius, y: body.maxY),
                          control: CGPoint(x: body.maxX, y: body.maxY))
        path.addLine(to: CGPoint(x: body.minX + radius, y: body.maxY))
        path.addQuadCurve(to: CGPoint(x: body.minX, y: body.maxY - radius),
                          control: CGPoint(x: body.minX, y: body.maxY))
        path.addLine(to: CGPoint(x: body.minX, y: body.minY + radius))
        path.addQuadCurve(to: CGPoint(x: body.minX + radius, y: body.minY),
                          control: CGPoint(x: body.minX, y: body.minY))
        path.closeSubpath()
        return path
    }
}
