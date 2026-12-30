import CoreGraphics
import Testing
@testable import QuothCore

@Suite struct EarshotPlacementTests {
    /// Screens without their menu bar and Dock: a laptop, a small one with the Dock on the left, and one up and to the left.
    let screens = [CGRect(x: 0, y: 85, width: 1728, height: 999), CGRect(x: 90, y: 0, width: 934, height: 615),
                   CGRect(x: -1920, y: 1117, width: 1920, height: 1055)]
    /// "Cancelled", "Download the AI models first: Quoth → Setup", a system error, and more than fits on one line.
    let messages = [CGSize(width: 85.5, height: 32), CGSize(width: 288.5, height: 32), CGSize(width: 692.5, height: 32),
                    CGSize(width: 1902, height: 61)]
    /// Saved positions: left to right, and from the bottom to higher than any of these screens.
    let positions: [[Double]] = [0, 0.02, 0.25, 0.5, 0.97, 1].flatMap { x in [0, 12, 532, 5000].map { y in [x, y] } }

    @Test func pillStartsInTheMiddle() {
        #expect(EarshotPlacement.pill(at: nil, in: screens[0]) == CGRect(x: 754, y: 97, width: 220, height: 44))
    }

    @Test func shortMessageFitsThePillsWindow() {
        for pill in positions.map({ EarshotPlacement.pill(at: $0, in: screens[0]) }) {
            #expect(EarshotPlacement.window(for: messages[0], around: pill, in: screens[0]) == pill)
        }
    }

    @Test func longerMessageOpensAroundThePill() {
        let pill = EarshotPlacement.pill(at: nil, in: screens[0])
        #expect(EarshotPlacement.window(for: messages[1], around: pill, in: screens[0]) == CGRect(x: 712, y: 97, width: 305, height: 44))
    }

    @Test func messageStaysOnTheScreen() {
        for screen in screens {
            for pill in positions.map({ EarshotPlacement.pill(at: $0, in: screen) }) {
                for message in messages {
                    let w = EarshotPlacement.window(for: message, around: pill, in: screen)
                    #expect(screen.contains(w))
                    #expect(w.width >= min(message.width, screen.width) && w.height >= message.height)
                    // Around the pill, unless the edge of the screen is in the way.
                    #expect(abs(w.midX - pill.midX) <= 0.5 || w.minX == screen.minX || w.maxX == screen.maxX)
                    #expect(w.minY == pill.minY || w.maxY == screen.maxY)
                }
            }
        }
    }

    @Test func savedPositionComesBack() {
        for screen in screens {
            for pill in positions.map({ EarshotPlacement.pill(at: $0, in: screen) }) {
                #expect(EarshotPlacement.pill(at: EarshotPlacement.saved(pill.origin, in: screen), in: screen) == pill)
            }
        }
        // Dropped past the edges: back on the screen.
        let lost = EarshotPlacement.saved(CGPoint(x: 1700, y: -30), in: screens[0])
        #expect(EarshotPlacement.pill(at: lost, in: screens[0]) == CGRect(x: 1508, y: 85, width: 220, height: 44))
    }
}
