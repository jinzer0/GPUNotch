import AppKit

@MainActor
enum MenuBarIcon {
    static let image = makeImage()

    private static func makeImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let artwork = NotchedChipArtwork.bounds
            let available = frame.insetBy(dx: 1, dy: 1)
            let scale = min(available.width / artwork.width, available.height / artwork.height)
            let ink = CGColor(gray: 0, alpha: 1)

            context.saveGState()
            context.translateBy(x: frame.midX, y: frame.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -artwork.midX, y: -artwork.midY)

            context.saveGState()
            context.setAlpha(0.48)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            NotchedChipArtwork.drawBackplate(in: context, color: ink)
            context.endTransparencyLayer()
            context.restoreGState()

            NotchedChipArtwork.drawFace(in: context, color: ink)
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GPUNotch"
        return image
    }
}
