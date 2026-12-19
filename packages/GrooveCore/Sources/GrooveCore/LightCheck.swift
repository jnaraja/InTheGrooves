// Light level check. Groove Vision needs normal room light (decision 2026-12-19).
import CoreGraphics
import CoreVideo

public enum LightCheck {
    /// Minimum mean luma (0-255) on the mat. PROVISIONAL: set from two clips only. Room light measured 73-81,
    /// a very dim room measured about 2 and lost a ball. 25 is about a third of room light.
    public static let minimumMatLuma = 25.0

    public static func isTooDark(_ meanLuma: Double) -> Bool { meanLuma < minimumMatLuma }
}

/// Mean luma on a 0-255 scale inside a normalized region (origin top-left), sampling every 8th pixel.
/// Works for bi-planar YUV (420v/420f), where plane 0 is luma. Returns 0 for other layouts.
public func meanLuma(of pb: CVPixelBuffer, in region: CGRect) -> Double {
    guard CVPixelBufferIsPlanar(pb), CVPixelBufferGetPlaneCount(pb) >= 2 else { return 0 }
    CVPixelBufferLockBaseAddress(pb, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return 0 }
    let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
    let stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
    let r = region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    guard !r.isNull, r.width > 0, r.height > 0 else { return 0 }
    let x0 = Int(r.minX * CGFloat(w)), x1 = max(x0 + 1, Int(r.maxX * CGFloat(w)))
    let y0 = Int(r.minY * CGFloat(h)), y1 = max(y0 + 1, Int(r.maxY * CGFloat(h)))
    let bytes = base.assumingMemoryBound(to: UInt8.self)
    var sum = 0, count = 0
    for y in Swift.stride(from: y0, to: min(y1, h), by: 8) {
        let row = bytes + y * stride
        for x in Swift.stride(from: x0, to: min(x1, w), by: 8) {
            sum += Int(row[x])
            count += 1
        }
    }
    guard count > 0 else { return 0 }
    let mean = Double(sum) / Double(count)
    // Video-range formats (420v) put black at 16 and white at 235; rescale to 0-255 so the threshold
    // matches the 0-255 grey levels it was measured in (OpenCV on decoded clips).
    if CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange {
        return min(255, max(0, (mean - 16) * 255 / 219))
    }
    return mean
}
