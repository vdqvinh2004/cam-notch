import CoreGraphics
import Testing
@testable import CamNotchCore

@Test func fullScreenNeedsACoveringWindowAndNoMenuBar() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    let menuBar = FullScreenDetection.Window(layer: 24, ownerPID: 1, bounds: CGRect(x: 0, y: 0, width: 1710, height: 38))
    let video = FullScreenDetection.Window(layer: 0, ownerPID: 42, bounds: CGRect(x: 0, y: 38, width: 1710, height: 1074))
    let zoomed = FullScreenDetection.Window(layer: 0, ownerPID: 42, bounds: CGRect(x: 0, y: 38, width: 1710, height: 1000))
    let ours = FullScreenDetection.Window(layer: 0, ownerPID: 7, bounds: screen)
    let other = CGRect(x: 1710, y: 0, width: 1920, height: 1080)
    func fills(_ windows: [FullScreenDetection.Window], on display: CGRect = screen) -> Bool {
        FullScreenDetection.fills(display, windows: windows, ownPID: 7, menuBarLayer: 24, housing: 38)
    }
    #expect(fills([video]))                  // a full-screen Space: the menu bar is hidden
    #expect(!fills([menuBar, video]))        // the desktop with a window as large as the screen allows
    #expect(!fills([zoomed]))                // above the Dock
    #expect(!fills([ours]))                  // never our own windows
    #expect(!fills([video], on: other))      // another display
}

@Test func theAppsOwnAnswerOverridesTheBounds() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    let window = FullScreenDetection.Window(layer: 0, ownerPID: 42, bounds: CGRect(x: 0, y: 38, width: 1710, height: 1074))
    func fills(_ answer: Bool?) -> Bool {
        FullScreenDetection.fills(screen, windows: [window], ownPID: 7, menuBarLayer: 24, housing: 38) { _ in answer }
    }
    #expect(!fills(false)) // zoomed under a menu bar set to hide: not full screen
    #expect(fills(true))
    #expect(fills(nil))    // no access, or a borderless player: the bounds decide
    // macOS 27 keeps its menu bar window listed over a full-screen Space: the app's answer still counts.
    let menuBar = FullScreenDetection.Window(layer: 24, ownerPID: 1, bounds: CGRect(x: 0, y: 0, width: 1710, height: 38))
    #expect(FullScreenDetection.fills(screen, windows: [menuBar, window], ownPID: 7, menuBarLayer: 24, housing: 38) { _ in true })
    #expect(!FullScreenDetection.fills(screen, windows: [menuBar, window], ownPID: 7, menuBarLayer: 24, housing: 38) { _ in nil })
    // Without Accessibility: the title bar AppKit parks above the display (as recorded for YouTube in full screen).
    let parked = FullScreenDetection.Window(layer: 0, ownerPID: 42, bounds: CGRect(x: 0, y: -75, width: 1710, height: 38))
    #expect(FullScreenDetection.fills(screen, windows: [menuBar, parked, window], ownPID: 7, menuBarLayer: 24, housing: 38))
    let elsewhere = FullScreenDetection.Window(layer: 0, ownerPID: 9, bounds: CGRect(x: 0, y: -75, width: 1710, height: 38))
    #expect(!FullScreenDetection.fills(screen, windows: [menuBar, elsewhere, window], ownPID: 7, menuBarLayer: 24, housing: 38))
}

@Test func missionControlIsADockWindowOverTheWholeDisplay() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    let overlay = FullScreenDetection.Window(layer: 20, ownerPID: 5, bounds: screen)
    let dockBar = FullScreenDetection.Window(layer: 20, ownerPID: 5, bounds: CGRect(x: 300, y: 1040, width: 1100, height: 72))
    func shown(_ windows: [FullScreenDetection.Window], on display: CGRect = screen) -> Bool {
        FullScreenDetection.missionControl(on: display, windows: windows, dockPID: 5, dockLayer: 20)
    }
    #expect(shown([overlay]))
    #expect(!shown([dockBar]))
    #expect(!shown([FullScreenDetection.Window(layer: 20, ownerPID: 9, bounds: screen)])) // another app's window
    #expect(!shown([overlay], on: CGRect(x: 1710, y: 0, width: 1920, height: 1080))) // another display
}

@Test func aWindowAboveTheIslandTakesThePointer() {
    let point = CGPoint(x: 855, y: 10)
    let shot = FullScreenDetection.Window(layer: 1498, ownerPID: 9, bounds: CGRect(x: 0, y: 0, width: 1710, height: 1112))
    let menu = FullScreenDetection.Window(layer: 101, ownerPID: 9, bounds: CGRect(x: 1289, y: 38, width: 352, height: 157))
    let menuBar = FullScreenDetection.Window(layer: 24, ownerPID: 2, bounds: CGRect(x: 0, y: 0, width: 1710, height: 38))
    let ours = FullScreenDetection.Window(layer: 1498, ownerPID: 7, bounds: CGRect(x: 0, y: 0, width: 1710, height: 1112))
    func covers(_ windows: [FullScreenDetection.Window]) -> Bool {
        FullScreenDetection.covers(point, windows: windows, ownPID: 7, above: 25)
    }
    #expect(covers([shot]))
    #expect(!covers([menu]))    // elsewhere on screen
    #expect(!covers([menuBar])) // below the island
    #expect(!covers([ours]))
}
