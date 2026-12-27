import AVFoundation
import SwiftUI
import UIKit

/// Live picture from the capture session. Rotated for the screen only (iOS 17 rotation coordinator);
/// recordings keep the sensor's own landscape orientation, like Groove Lab's.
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
        var coordinator: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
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
            guard let device, coordinator?.device != device else { return }
            observation = nil
            let c = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            coordinator = c
            apply(c.videoRotationAngleForHorizonLevelPreview)
            observation = c.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] c, _ in
                let angle = c.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { self?.apply(angle) }
            }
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
