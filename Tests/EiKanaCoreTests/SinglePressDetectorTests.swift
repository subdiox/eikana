import EiKanaCore
import Testing

struct SinglePressDetectorTests {
    private let t0 = ContinuousClock.now

    private func at(_ milliseconds: Int) -> ContinuousClock.Instant {
        t0.advanced(by: .milliseconds(milliseconds))
    }

    @Test(arguments: [CommandSide.left, .right])
    func singlePressFires(side: CommandSide) {
        var detector = SinglePressDetector()
        #expect(detector.handle(.commandDown(side, otherCommandHeld: false), at: at(0)) == nil)
        #expect(detector.handle(.commandUp(side), at: at(100)) == side)
    }

    @Test func shortcutDoesNotFire() {
        var detector = SinglePressDetector()
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(0))
        _ = detector.handle(.otherInput, at: at(50)) // ⌘C の C、⌘クリックなど
        #expect(detector.handle(.commandUp(.left), at: at(100)) == nil)
    }

    @Test func longPressDoesNotFire() {
        var detector = SinglePressDetector(maxPressDuration: .milliseconds(500))
        _ = detector.handle(.commandDown(.right, otherCommandHeld: false), at: at(0))
        #expect(detector.handle(.commandUp(.right), at: at(501)) == nil)
    }

    @Test func pressAtExactLimitFires() {
        var detector = SinglePressDetector(maxPressDuration: .milliseconds(500))
        _ = detector.handle(.commandDown(.right, otherCommandHeld: false), at: at(0))
        #expect(detector.handle(.commandUp(.right), at: at(500)) == .right)
    }

    @Test func bothCommandsHeldDoesNotFire() {
        var detector = SinglePressDetector()
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(0))
        _ = detector.handle(.commandDown(.right, otherCommandHeld: true), at: at(50))
        #expect(detector.handle(.commandUp(.right), at: at(100)) == nil)
        #expect(detector.handle(.commandUp(.left), at: at(150)) == nil)
    }

    @Test func releasingWithoutPressDoesNotFire() {
        var detector = SinglePressDetector()
        #expect(detector.handle(.commandUp(.left), at: at(0)) == nil)
    }

    @Test func firesOnlyOncePerPress() {
        var detector = SinglePressDetector()
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(0))
        #expect(detector.handle(.commandUp(.left), at: at(50)) == .left)
        #expect(detector.handle(.commandUp(.left), at: at(60)) == nil)
    }

    @Test func resetDiscardsCandidate() {
        var detector = SinglePressDetector()
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(0))
        detector.reset()
        #expect(detector.handle(.commandUp(.left), at: at(50)) == nil)
    }

    @Test func nextPressAfterCancelledOneFires() {
        var detector = SinglePressDetector()
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(0))
        _ = detector.handle(.otherInput, at: at(10))
        _ = detector.handle(.commandUp(.left), at: at(20))
        _ = detector.handle(.commandDown(.left, otherCommandHeld: false), at: at(100))
        #expect(detector.handle(.commandUp(.left), at: at(150)) == .left)
    }
}
