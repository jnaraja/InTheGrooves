import XCTest
@testable import GrooveCore

/// Synthetic frames: a dark green-ish mat (grey 70) with optional painted lines (grey 220) and a ball (grey 235).
final class BallFinderTests: XCTestCase {
    func makeFrame(ball: (Double, Double, Double)? = nil, lineY: Int? = nil, numeralAt: (Int, Int)? = nil) -> GrayImage {
        var img = GrayImage(width: 1920, height: 1080, fill: 70)
        if let ly = lineY { for y in ly..<(ly + 12) { for x in 100..<1800 { img[x, y] = 220 } } }
        if let (nx, ny) = numeralAt { for y in ny..<(ny + 40) { for x in nx..<(nx + 12) { img[x, y] = 220 } } }
        if let (cx, cy, d) = ball {
            let r = d / 2
            for y in Int(cy - r)...Int(cy + r) {
                for x in Int(cx - r)...Int(cx + r) where ((Double(x) - cx) * (Double(x) - cx) + (Double(y) - cy) * (Double(y) - cy)) <= r * r {
                    img[x, y] = 235
                }
            }
        }
        return img
    }

    func testFindsALoneBall() {
        let found = BallFinder.find(in: makeFrame(ball: (900, 500, 60)))
        let best = try! XCTUnwrap(found.first)
        XCTAssertEqual(best.x, 900, accuracy: 3)
        XCTAssertEqual(best.y, 500, accuracy: 3)
        XCTAssertEqual(best.diameter, 60, accuracy: 6)
    }

    func testFindsABallTouchingALineAndIgnoresTheLine() {
        // Ball centre 30 px above the line's top edge: the ball overlaps the painted line.
        let found = BallFinder.find(in: makeFrame(ball: (700, 470, 60), lineY: 490, numeralAt: (300, 400)))
        let best = try! XCTUnwrap(found.first)
        XCTAssertEqual(best.x, 700, accuracy: 4)
        XCTAssertEqual(best.y, 470, accuracy: 4)
        XCTAssertEqual(found.count, 1, "the line and the numeral must not count as balls")
    }

    func testEmptyMatGivesNothing() {
        XCTAssertTrue(BallFinder.find(in: makeFrame(lineY: 490, numeralAt: (300, 400))).isEmpty)
    }

    func testMatAreaExcludesABallOutsideIt() {
        let frame = makeFrame(ball: (300, 900, 60))
        XCTAssertFalse(BallFinder.find(in: frame).isEmpty)
        XCTAssertTrue(BallFinder.find(in: frame, roi: PixelRect(x: 100, y: 300, width: 1700, height: 400)).isEmpty)
    }

    func testRestTrackerMatchesOfflineRule() {
        var tracker = RestTracker()
        let a = BallCandidate(x: 100, y: 100, diameter: 60, surroundCover: 0.5, contrast: 1)
        XCTAssertFalse(tracker.update(time: 0, best: a).atRest)
        XCTAssertFalse(tracker.update(time: 0.4, best: a).atRest)
        XCTAssertTrue(tracker.update(time: 0.5, best: a).atRest)
        let moved = BallCandidate(x: 120, y: 100, diameter: 60, surroundCover: 0.5, contrast: 1)
        XCTAssertFalse(tracker.update(time: 0.6, best: moved).atRest, "a move restarts the clock")
        XCTAssertFalse(tracker.update(time: 0.7, best: nil).atRest)
    }

    func testRestSegmentsSplitOnMoveAndMergeBlips() {
        let a = BallCandidate(x: 100, y: 100, diameter: 60, surroundCover: 0.5, contrast: 1)
        let b = BallCandidate(x: 400, y: 100, diameter: 60, surroundCover: 0.5, contrast: 1)
        var times: [Double] = [], best: [BallCandidate?] = []
        for i in 0..<60 { times.append(Double(i) / 60); best.append(a) }          // 1 s at A
        for i in 60..<70 { times.append(Double(i) / 60); best.append(nil) }       // hand: nothing
        for i in 70..<130 { times.append(Double(i) / 60); best.append(b) }        // 1 s at B
        let segs = RestFinder.segments(times: times, best: best)
        XCTAssertEqual(segs.count, 2)
        XCTAssertEqual(segs[0].x, 100)
        XCTAssertEqual(segs[1].x, 400)
    }
}
