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
