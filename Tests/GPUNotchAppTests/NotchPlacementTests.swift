import Foundation
import Testing
@testable import GPUNotchApp

struct NotchPlacementTests {
    @Test func growsAroundTheMeasuredOffCenterCutout() throws {
        let screen = CGRect(x: -1_600, y: 100, width: 1_600, height: 1_000)
        let visible = CGRect(x: -1_600, y: 160, width: 1_600, height: 940)
        let left = CGRect(x: -1_600, y: 1_062, width: 740, height: 38)
        let right = CGRect(x: -650, y: 1_062, width: 650, height: 38)
        let placement = try #require(NotchPlacement(
            screenFrame: screen,
            visibleFrame: visible,
            isBuiltIn: true,
            safeAreaTopInset: 38,
            auxiliaryTopLeftArea: left,
            auxiliaryTopRightArea: right
        ))

        let layout = placement.layout
        let compact = layout.compactFrame
        let dashboard = layout.expandedFrame
        #expect(compact.midX == -755)
        #expect(dashboard.midX == compact.midX)
        #expect(dashboard.maxY == screen.maxY)
        #expect(compact.maxY == dashboard.maxY)
        #expect(compact.minX == left.maxX)
        #expect(compact.maxX == right.minX)
        #expect(dashboard.width == 420)
        #expect(dashboard.height == 558)
        #expect(dashboard.minX < left.maxX)
        #expect(dashboard.maxX > right.minX)
        #expect(layout.cameraHeight == 38)
        #expect(layout.bridgeHeight == 38)
        #expect(layout.frame(for: .hidden) == CGRect(x: left.maxX, y: 1_062, width: compact.width, height: 38))
        let dashboardBodyFrame = layout.dashboardContentFrame
        #expect(visible.contains(dashboardBodyFrame))
        #expect(dashboardBodyFrame.maxY == 1_062)

        let camera = CGPoint(x: compact.midX, y: screen.maxY - 10)
        let approach = CGPoint(x: compact.midX, y: compact.minY - 16)
        let summary = CGPoint(x: compact.midX, y: compact.minY + 6)
        let nearMenu = CGPoint(x: compact.minX - 1, y: camera.y)
        let farMenu = CGPoint(x: compact.minX - 27, y: camera.y)
        let dashboardBody = CGPoint(x: compact.maxX + 12, y: dashboard.minY + 30)
        #expect(dashboard.contains(nearMenu))
        #expect(!dashboardBodyFrame.contains(nearMenu))
        #expect(layout.isPointerOnNotch(CGPoint(x: compact.midX, y: screen.maxY)))
        #expect(layout.hoverPresentation(at: camera, retainingDashboard: false) == .expanded)
        #expect(layout.hoverPresentation(at: approach, retainingDashboard: false) == .compact)
        #expect(layout.hoverPresentation(at: summary, retainingDashboard: false) == .compact)
        #expect(layout.hoverPresentation(at: summary, retainingDashboard: true) == .expanded)
        #expect(layout.hoverPresentation(at: nearMenu, retainingDashboard: true) == .compact)
        #expect(layout.hoverPresentation(at: farMenu, retainingDashboard: true) == .hidden)
        #expect(layout.hoverPresentation(at: dashboardBody, retainingDashboard: false) == .hidden)
        #expect(layout.hoverPresentation(at: dashboardBody, retainingDashboard: true) == .expanded)
        #expect(layout.hoverPresentation(at: camera, retainingDashboard: false, suppressingExpansion: true) == .compact)
    }

    @Test func bridgesMenuBarGapWithTheBodyCenteredInTheUsableArea() throws {
        let screen = CGRect(x: 0, y: 0, width: 640, height: 480)
        let visible = CGRect(x: 30, y: 38, width: 460, height: 400)
        let placement = try #require(NotchPlacement(
            screenFrame: screen,
            visibleFrame: visible,
            isBuiltIn: true,
            safeAreaTopInset: 30
        ))

        let layout = placement.layout
        #expect(layout.cameraHeight == 0)
        #expect(layout.bridgeHeight == 12)
        #expect(layout.expandedFrame == CGRect(x: 150, y: 38, width: 340, height: 412))
        #expect(layout.compactFrame == CGRect(x: 242, y: 410, width: 156, height: 40))
        #expect(layout.dashboardContentFrame.maxY == visible.maxY)
        #expect(layout.hoverPresentation(at: CGPoint(x: 320, y: 470), retainingDashboard: false) == .hidden)
    }

    @Test func fallsBackToTheMenuBarOnExternalAndUnnotchedDisplays() {
        let screen = CGRect(x: 0, y: 0, width: 1_600, height: 1_000)
        #expect(NotchPlacement(
            screenFrame: screen,
            visibleFrame: screen,
            isBuiltIn: false,
            safeAreaTopInset: 40
        ) == nil)
        #expect(NotchPlacement(
            screenFrame: screen,
            visibleFrame: CGRect(x: 0, y: 0, width: 900, height: 960),
            isBuiltIn: true,
            safeAreaTopInset: 40
        ) == nil)
        #expect(NotchPlacement(
            screenFrame: screen,
            visibleFrame: screen,
            isBuiltIn: true,
            safeAreaTopInset: 0
        ) == nil)
    }
}
