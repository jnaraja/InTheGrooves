import AVFoundation
import SwiftUI
import UIKit

/// Ball spotlight (2026-12-27): where the putt timer last saw the ball, shared with the preview without going through
/// SwiftUI (the timer reports 60 times a second; a SwiftUI refresh that often redraws the whole screen). Written on
/// the main thread by PuttLabModel, read by the preview's display link.
final class BallSpot {
    /// Ball centre in the recording (pixels), nil if not found on the last searched frame.
    var pixel: CGPoint?
    var frameSize = CGSize(width: 1920, height: 1080)
    /// Ball radius in the recording (pixels): ~26 px at 1080p with the phone over the mat (ball ~53 px across).
    var radiusPx: CGFloat = 26
    var seenAt = Date.distantPast
    /// Set and ready: the ball is at rest and the app will take a putt (the ready ping's rule).
    var ready = false
}

/// Live picture from the capture session. Display only: the golfer turns it (quarter turns) and mirrors it until
/// their feet are at the bottom; recordings, calibration and timing keep the sensor's own landscape orientation.
/// (A phone pointing down has no "up" the system can find: the horizon-following preview came out sideways,
/// upside down or mirrored-looking depending on how the phone was mounted.)
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?
    /// Putt direction arrow, in recording coordinates: true = toward the recording's right (+x), false = left,
    /// nil = no arrow. Drawn through the preview layer's own conversion, so it stays right however the preview
    /// is rotated (a phone pointing straight down has no steady "up").
    var arrowTowardRight: Bool? = nil
    /// Height of the arrow in the recording, 0 (top) to 1 (bottom).
    var arrowY: CGFloat = 0.5
    /// Preview turn in degrees (0, 90, 180, 270) and mirror: display only.
    var rotation: Int = 0
    var mirrored = false
    /// Spotlight on the ball while the putt readout runs (nil: none).
    var spot: BallSpot? = nil

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        let arrow = CAShapeLayer()
        let shade = CAShapeLayer()       // dims everything but a circle around the ball
        let ring = CAShapeLayer()        // soft glow ring around the ball
        var spot: BallSpot? { didSet { if (spot == nil) != (oldValue == nil) { spotLink(spot != nil) } } }
        private var link: CADisplayLink?
        private var shown: (c: CGPoint, r: CGFloat)?
        private var spotAlpha: Float = 0
        var arrowTowardRight: Bool?
        var arrowY: CGFloat = 0.5
        var rotation = 0
        var mirrored = false

        func setUpArrow() {
            arrow.strokeColor = UIColor.systemYellow.cgColor
            arrow.fillColor = UIColor.clear.cgColor
            arrow.lineWidth = 6
            arrow.lineCap = .round
            arrow.lineJoin = .round
            layer.addSublayer(arrow)
            shade.fillRule = .evenOdd
            shade.fillColor = UIColor.black.withAlphaComponent(0.5).cgColor
            shade.opacity = 0
            layer.insertSublayer(shade, below: arrow)
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 3
            ring.shadowOpacity = 1
            ring.shadowRadius = 8
            ring.shadowOffset = .zero
            ring.opacity = 0
            layer.insertSublayer(ring, below: arrow)
        }

        private func spotLink(_ on: Bool) {
            link?.invalidate(); link = nil
            guard on else { shade.opacity = 0; ring.opacity = 0; return }
            let l = CADisplayLink(target: self, selector: #selector(stepSpot))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            l.add(to: .main, forMode: .common)
            link = l
        }

        /// Moves the spotlight toward the ball (smoothed a little so it does not shake) and fades it in or out.
        @objc private func stepSpot() {
            guard let sp = spot else { return }
            let seen = sp.pixel != nil && Date().timeIntervalSince(sp.seenAt) < 0.3
            spotAlpha += ((seen ? 1 : 0) - spotAlpha) * 0.25
            if let px = sp.pixel, sp.frameSize.width > 0, sp.frameSize.height > 0 {
                let dev = { (x: CGFloat, y: CGFloat) in
                    self.previewLayer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: x / sp.frameSize.width, y: y / sp.frameSize.height))
                }
                let c = dev(px.x, px.y), e = dev(px.x + sp.radiusPx, px.y)
                let r = max(hypot(e.x - c.x, e.y - c.y) * 2.6, 14)
                if let s0 = shown, hypot(c.x - s0.c.x, c.y - s0.c.y) < 120 {
                    shown = (CGPoint(x: s0.c.x + (c.x - s0.c.x) * 0.6, y: s0.c.y + (c.y - s0.c.y) * 0.6), s0.r + (r - s0.r) * 0.3)
                } else { shown = (c, r) }
            }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            shade.frame = bounds; ring.frame = bounds
            if let s0 = shown {
                let circle = UIBezierPath(ovalIn: CGRect(x: s0.c.x - s0.r, y: s0.c.y - s0.r, width: 2 * s0.r, height: 2 * s0.r))
                let p = UIBezierPath(rect: bounds); p.append(circle)
                shade.path = p.cgPath
                ring.path = circle.cgPath
                let color = sp.ready ? UIColor.systemGreen : UIColor.white
                ring.strokeColor = color.withAlphaComponent(0.95).cgColor
                ring.shadowColor = color.cgColor
            }
            shade.opacity = spotAlpha; ring.opacity = spotAlpha
            CATransaction.commit()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            follow(nil)
            drawArrow()
        }

        func drawArrow() {
            guard let right = arrowTowardRight else { arrow.path = nil; return }
            arrow.frame = bounds
            let y = min(max(arrowY, 0), 1)
            let a = previewLayer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: right ? 0.35 : 0.65, y: y))
            let b = previewLayer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: right ? 0.65 : 0.35, y: y))
            let dx = b.x - a.x, dy = b.y - a.y
            let len = max(hypot(dx, dy), 1)
            let ux = dx / len, uy = dy / len
            let head: CGFloat = 26
            let path = UIBezierPath()
            path.move(to: a); path.addLine(to: b)
            path.move(to: CGPoint(x: b.x - head * (ux - uy * 0.6), y: b.y - head * (uy + ux * 0.6)))
            path.addLine(to: b)
            path.addLine(to: CGPoint(x: b.x - head * (ux + uy * 0.6), y: b.y - head * (uy - ux * 0.6)))
            arrow.path = path.cgPath
        }

        /// Applies the chosen turn and mirror (the connection can be replaced when the camera restarts, so this
        /// runs on every update and layout; it only touches the connection when something differs).
        func follow(_ device: AVCaptureDevice?) {
            guard let conn = previewLayer.connection else { return }
            let angle = CGFloat(rotation)
            if conn.videoRotationAngle != angle, conn.isVideoRotationAngleSupported(angle) {
                conn.videoRotationAngle = angle
            }
            if conn.isVideoMirroringSupported {
                if conn.automaticallyAdjustsVideoMirroring { conn.automaticallyAdjustsVideoMirroring = false }
                if conn.isVideoMirrored != mirrored { conn.isVideoMirrored = mirrored }
            }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        v.setUpArrow()
        v.follow(device)
        return v
    }

    func updateUIView(_ v: PreviewView, context: Context) {
        v.rotation = rotation
        v.mirrored = mirrored
        v.follow(device)
        v.arrowTowardRight = arrowTowardRight
        v.arrowY = arrowY
        v.drawArrow()
        v.spot = spot
    }
}
