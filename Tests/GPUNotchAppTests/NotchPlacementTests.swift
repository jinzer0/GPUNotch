import Foundation
import Testing
@testable import GPUNotchApp

struct NotchPlacementTests {
    @Test func placesBothPanelsBelowAnOffCenterNotch() throws {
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

        let compact = placement.frame(for: CGSize(width: 192, height: 29))
        let dashboard = placement.frame(for: CGSize(width: 420, height: 520))
        #expect(compact.midX == -755)
        #expect(dashboard.midX == compact.midX)
        #expect(dashboard.maxY == 1_062)
        #expect(compact.maxY == dashboard.maxY)
        #expect(visible.contains(dashboard))
    }

    @Test func fitsSmallDisplayAndRespectsDockAndMenuBar() throws {
        let screen = CGRect(x: 0, y: 0, width: 640, height: 480)
        let visible = CGRect(x: 30, y: 38, width: 340, height: 400)
        let placement = try #require(NotchPlacement(
            screenFrame: screen,
            visibleFrame: visible,
            isBuiltIn: true,
            safeAreaTopInset: 30
        ))

        #expect(placement.frame(for: CGSize(width: 420, height: 520)) == visible)
        #expect(placement.frame(for: CGSize(width: 192, height: 29)) == CGRect(x: 178, y: 409, width: 192, height: 29))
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
            visibleFrame: screen,
            isBuiltIn: true,
            safeAreaTopInset: 0
        ) == nil)
    }
}
