import AVFoundation
import SwiftUI
import UIKit

/// Live picture from the capture session, shown exactly as recorded: the sensor's own landscape orientation, like
/// the recordings and the calibration. (Until 2026-12-26 it followed the horizon via the rotation coordinator; with
/// the phone pointing down that turned the picture sideways or upside down and wasted the small Dance Floor window.)
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let device: AVCaptureDevice?
    /// Putt direction arrow, in recording coordinates: true = toward the recording's right (+x), false = left,
    /// nil = no arrow. Drawn through the preview layer's own conversion, so it stays right however the preview
    /// is rotated (a phone pointing straight down has no steady "up").
    var arrowTowardRight: Bool? = nil
    /// Height of the arrow in the recording, 0 (top) to 1 (bottom).
    var arrowY: CGFloat = 0.5

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        let arrow = CAShapeLayer()
        var arrowTowardRight: Bool?
        var arrowY: CGFloat = 0.5

        func setUpArrow() {
            arrow.strokeColor = UIColor.systemYellow.cgColor
            arrow.fillColor = UIColor.clear.cgColor
            arrow.lineWidth = 6
            arrow.lineCap = .round
            arrow.lineJoin = .round
            layer.addSublayer(arrow)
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

        func follow(_ device: AVCaptureDevice?) {
            // The connection can be replaced when the camera (re)starts: keep it at the recording's orientation.
            if let conn = previewLayer.connection, conn.videoRotationAngle != 0 { apply(0) }
        }

        private func apply(_ angle: CGFloat) {
            guard let conn = previewLayer.connection, conn.isVideoRotationAngleSupported(angle) else { return }
            conn.videoRotationAngle = angle
            drawArrow()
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
        v.follow(device)
        v.arrowTowardRight = arrowTowardRight
        v.arrowY = arrowY
        v.drawArrow()
    }
}
