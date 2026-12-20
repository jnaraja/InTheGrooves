// AprilTag 36h11 detection through the vendored AprilTag C library (v3.4.5, BSD 2-Clause).
// Corner order and pixel convention are converted to match the Python lab (OpenCV aruco):
// corners go top-left, top-right, bottom-right, bottom-left of the tag as printed, and pixel (0, 0) is the
// centre of the top-left pixel. Both conversions are checked against Python on real card frames by tag-check.
import CAprilTag
import Foundation

public struct TagDetection {
    public let id: Int
    /// Four corners in full-res pixels, OpenCV aruco order.
    public let corners: [(x: Double, y: Double)]
    public let hamming: Int
    public let decisionMargin: Double
}

public final class TagDetector {
    private let family: UnsafeMutablePointer<apriltag_family_t>
    private let detector: UnsafeMutablePointer<apriltag_detector_t>
    /// Conversion from AprilTag's corner order to OpenCV aruco's: aruco corner k = AprilTag corner cornerMap[k].
    /// Set from the tag-check comparison on real frames (see CHANGELOG).
    public static var cornerMap = [1, 0, 3, 2]
    /// Added to AprilTag's pixel coordinates to match OpenCV's pixel-centre convention (checked by tag-check).
    public static var pixelOffset = -0.5

    public init(decimate: Float = 1.0, threads: Int32 = 4) {
        family = tag36h11_create()
        detector = apriltag_detector_create()
        apriltag_detector_add_family_bits(detector, family, 2)
        detector.pointee.quad_decimate = decimate
        detector.pointee.quad_sigma = 0
        detector.pointee.refine_edges = true
        detector.pointee.nthreads = threads
    }

    deinit {
        apriltag_detector_destroy(detector)
        tag36h11_destroy(family)
    }

    public func detect(_ image: GrayImage) -> [TagDetection] {
        var pixels = image.pixels
        return pixels.withUnsafeMutableBufferPointer { buf -> [TagDetection] in
            var im = image_u8_t(width: Int32(image.width), height: Int32(image.height),
                                stride: Int32(image.width), buf: buf.baseAddress)
            guard let dets = apriltag_detector_detect(detector, &im) else { return [] }
            defer { apriltag_detections_destroy(dets) }
            var out: [TagDetection] = []
            let n = Int(dets.pointee.size)
            let elt = Int(dets.pointee.el_sz)
            for i in 0..<n {
                let raw = dets.pointee.data!.advanced(by: i * elt)
                let det = raw.withMemoryRebound(to: UnsafeMutablePointer<apriltag_detection_t>.self, capacity: 1) {
                    $0.pointee
                }
                var p: [(Double, Double)] = []
                withUnsafeBytes(of: det.pointee.p) { b in
                    let d = b.bindMemory(to: Double.self)
                    for k in 0..<4 { p.append((d[2 * k], d[2 * k + 1])) }
                }
                let c = Self.cornerMap.map { (x: p[$0].0 + Self.pixelOffset, y: p[$0].1 + Self.pixelOffset) }
                out.append(TagDetection(id: Int(det.pointee.id), corners: c, hamming: Int(det.pointee.hamming),
                                        decisionMargin: Double(det.pointee.decision_margin)))
            }
            return out.sorted { $0.id < $1.id }
        }
    }
}
