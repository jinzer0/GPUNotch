import Foundation

struct NotchPlacement {
    private let bounds: CGRect
    private let centerX: CGFloat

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
        self.bounds = bounds

        if let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea,
           !left.isEmpty, !right.isEmpty, left.maxX < right.minX {
            centerX = left.maxX + (right.minX - left.maxX) / 2
        } else {
            centerX = screenFrame.midX
        }
    }

    func frame(for preferredSize: CGSize) -> CGRect {
        let width = min(preferredSize.width, bounds.width)
        let height = min(preferredSize.height, bounds.height)
        let left = min(max(centerX - width / 2, bounds.minX), bounds.maxX - width)

        return CGRect(x: left, y: bounds.maxY - height, width: width, height: height)
    }
}
