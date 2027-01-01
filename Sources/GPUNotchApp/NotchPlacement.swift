import Foundation

struct NotchPlacement {
    let layout: NotchLayout

    init?(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        isBuiltIn: Bool,
        safeAreaTopInset: CGFloat,
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil
    ) {
        guard isBuiltIn, safeAreaTopInset > 0, safeAreaTopInset < screenFrame.height else { return nil }

        var safeFrame = screenFrame
        safeFrame.size.height -= safeAreaTopInset
        let bounds = visibleFrame.intersection(safeFrame)
        guard !bounds.isEmpty else { return nil }

        let centerX: CGFloat
        let notchWidth: CGFloat
        let cameraHeight: CGFloat
        if let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea,
           !left.isEmpty, !right.isEmpty,
           screenFrame.minX < left.maxX, left.maxX < right.minX, right.minX < screenFrame.maxX {
            notchWidth = right.minX - left.maxX
            centerX = left.maxX + notchWidth / 2
            cameraHeight = safeAreaTopInset
        } else {
            centerX = screenFrame.midX
            notchWidth = 156
            cameraHeight = 0
        }

        // Use the same center for both sizes, including when the Dock reduces the usable width.
        let availableWidth = 2 * min(centerX - bounds.minX, bounds.maxX - centerX)
        guard availableWidth >= 300 else { return nil }

        let dashboardWidth = min(NotchLayout.dashboardSize.width, availableWidth)
        let compactWidth = min(dashboardWidth, notchWidth)
        // Both rectangles start at the bezel when the camera cutout is measured.
        let anchorY = safeFrame.maxY + cameraHeight
        let bridgeHeight = anchorY - bounds.maxY

        func frame(width: CGFloat, contentHeight: CGFloat) -> CGRect {
            let height = bridgeHeight + min(bounds.height, contentHeight)
            return CGRect(x: centerX - width / 2, y: anchorY - height, width: width, height: height)
        }

        layout = NotchLayout(
            compactFrame: frame(width: compactWidth, contentHeight: NotchLayout.compactHeight),
            expandedFrame: frame(width: dashboardWidth, contentHeight: NotchLayout.dashboardSize.height),
            cameraHeight: cameraHeight,
            bridgeHeight: bridgeHeight
        )
    }
}

enum NotchPresentation {
    case hidden, compact, expanded
}

struct NotchLayout {
    static let compactHeight: CGFloat = 28
    static let dashboardSize = CGSize(width: 420, height: 520)

    let compactFrame: CGRect
    let expandedFrame: CGRect
    let cameraHeight: CGFloat
    let bridgeHeight: CGFloat

    var dashboardContentFrame: CGRect {
        var frame = expandedFrame
        frame.size.height -= bridgeHeight
        return frame
    }

    func frame(for presentation: NotchPresentation) -> CGRect {
        switch presentation {
        case .hidden:
            let height = max(1, cameraHeight)
            return CGRect(x: compactFrame.minX, y: compactFrame.maxY - height, width: compactFrame.width, height: height)
        case .compact:
            return compactFrame
        case .expanded:
            return expandedFrame
        }
    }

    func isPointerOnNotch(_ point: CGPoint) -> Bool {
        let cameraBottom = cameraHeight > 0 ? compactFrame.maxY - cameraHeight : compactFrame.minY
        return point.x >= compactFrame.minX && point.x < compactFrame.maxX
            && point.y >= cameraBottom && point.y <= compactFrame.maxY
    }

    func hoverPresentation(
        at point: CGPoint,
        retainingDashboard: Bool,
        suppressingExpansion: Bool = false
    ) -> NotchPresentation {
        if !suppressingExpansion {
            if isPointerOnNotch(point) { return .expanded }
            if retainingDashboard && (compactFrame.contains(point) || dashboardContentFrame.contains(point)) {
                return .expanded
            }
        }

        let nearNotch = compactFrame.insetBy(dx: -26, dy: 0)
        if point.x >= nearNotch.minX, point.x < nearNotch.maxX,
           point.y >= nearNotch.minY - 32, point.y <= nearNotch.maxY {
            return .compact
        }
        return .hidden
    }
}
