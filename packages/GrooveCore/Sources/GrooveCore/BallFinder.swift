// Stationary ball finder: Swift port of lab/ballfinder.py v1 (validated 2026-12-19 on clip 065739Z).
// Each step mirrors the OpenCV call it replaces, including rounding and edge handling, so the Python output in
// lab/expected/*.python-v1-*.{csv,json} is the expected result for this code.
import CoreVideo
import Foundation

// MARK: - Grey image

public struct GrayImage {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: UInt8 = 0) {
        self.init(width: width, height: height, pixels: [UInt8](repeating: fill, count: width * height))
    }

    public subscript(x: Int, y: Int) -> UInt8 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    public func crop(x: Int, y: Int, width w: Int, height h: Int) -> GrayImage {
        var out = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for row in 0..<h {
                    let s = (y + row) * width + x
                    for col in 0..<w { dst[row * w + col] = src[s + col] }
                }
            }
        }
        return GrayImage(width: w, height: h, pixels: out)
    }

    /// From the luma plane of a bi-planar YUV buffer (420v or 420f). Video range is rescaled to 0-255, which
    /// matches OpenCV's BGR-to-grey on the same decoded frame to within a level or two.
    public init?(luma pb: CVPixelBuffer) { self.init(luma: pb, region: nil) }

    /// As init(luma:), but only the given part of the picture (clamped to it); nil region = all of it.
    public init?(luma pb: CVPixelBuffer, region: PixelRect?) {
        guard CVPixelBufferIsPlanar(pb), CVPixelBufferGetPlaneCount(pb) >= 2 else { return nil }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base0 = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return nil }
        let fw = CVPixelBufferGetWidthOfPlane(pb, 0), fh = CVPixelBufferGetHeightOfPlane(pb, 0)
        let rx = max(0, min(fw, region?.x ?? 0)), ry = max(0, min(fh, region?.y ?? 0))
        let w = region.map { min(fw, $0.x + $0.width) - rx } ?? fw, h = region.map { min(fh, $0.y + $0.height) - ry } ?? fh
        guard w > 0, h > 0 else { return nil }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let videoRange = CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        var lut = [UInt8](repeating: 0, count: 256)
        for v in 0..<256 {
            lut[v] = videoRange ? UInt8(max(0, min(255, (Double(v - 16) * 255 / 219).rounded()))) : UInt8(v)
        }
        var out = [UInt8](repeating: 0, count: w * h)
        let src = base0.assumingMemoryBound(to: UInt8.self) + ry * stride + rx
        out.withUnsafeMutableBufferPointer { dst in
            for y in 0..<h {
                let row = src + y * stride
                for x in 0..<w { dst[y * w + x] = lut[Int(row[x])] }
            }
        }
        self.init(width: w, height: h, pixels: out)
    }
}

// MARK: - Image steps matching OpenCV

enum ImageOps {
    /// OpenCV's size rule for resize with a scale factor: round half to even.
    static func scaledSize(_ n: Int, _ f: Double) -> Int { Int((Double(n) * f).rounded(.toNearestOrEven)) }

    /// cv2.resize INTER_AREA for shrinking: each output pixel is the coverage-weighted mean of its source area.
    static func resizeArea(_ src: GrayImage, width dw: Int, height dh: Int) -> GrayImage {
        func weights(_ n: Int, _ dn: Int) -> [[(Int, Float)]] {
            let s = Double(n) / Double(dn)
            return (0..<dn).map { i in
                let a = Double(i) * s, b = Double(i + 1) * s
                var list: [(Int, Float)] = []
                var j = Int(a.rounded(.down))
                while Double(j) < b && j < n {
                    let w = min(b, Double(j + 1)) - max(a, Double(j))
                    if w > 1e-9 { list.append((j, Float(w / s))) }
                    j += 1
                }
                return list
            }
        }
        let wx = weights(src.width, dw), wy = weights(src.height, dh)
        var tmp = [Float](repeating: 0, count: dw * src.height)
        src.pixels.withUnsafeBufferPointer { p in
            for y in 0..<src.height {
                let row = y * src.width
                for x in 0..<dw {
                    var acc: Float = 0
                    for (j, w) in wx[x] { acc += Float(p[row + j]) * w }
                    tmp[y * dw + x] = acc
                }
            }
        }
        var out = [UInt8](repeating: 0, count: dw * dh)
        for y in 0..<dh {
            for x in 0..<dw {
                var acc: Float = 0
                for (j, w) in wy[y] { acc += tmp[j * dw + x] * w }
                out[y * dw + x] = UInt8(max(0, min(255, acc.rounded())))
            }
        }
        return GrayImage(width: dw, height: dh, pixels: out)
    }

    /// cv2.resize INTER_LINEAR: half-pixel centres, edges clamped.
    static func resizeLinear(_ src: GrayImage, width dw: Int, height dh: Int) -> GrayImage {
        func taps(_ n: Int, _ dn: Int) -> [(Int, Int, Float)] {
            let s = Double(n) / Double(dn)
            return (0..<dn).map { i in
                var f = (Double(i) + 0.5) * s - 0.5
                var i0 = Int(f.rounded(.down))
                f -= Double(i0)
                if i0 < 0 { i0 = 0; f = 0 }
                if i0 >= n - 1 { i0 = n - 1; f = 0 }
                return (i0, min(i0 + 1, n - 1), Float(f))
            }
        }
        let tx = taps(src.width, dw), ty = taps(src.height, dh)
        var out = [UInt8](repeating: 0, count: dw * dh)
        src.pixels.withUnsafeBufferPointer { p in
            for y in 0..<dh {
                let (y0, y1, fy) = ty[y]
                for x in 0..<dw {
                    let (x0, x1, fx) = tx[x]
                    let top = Float(p[y0 * src.width + x0]) * (1 - fx) + Float(p[y0 * src.width + x1]) * fx
                    let bot = Float(p[y1 * src.width + x0]) * (1 - fx) + Float(p[y1 * src.width + x1]) * fx
                    out[y * dw + x] = UInt8(max(0, min(255, (top * (1 - fy) + bot * fy).rounded())))
                }
            }
        }
        return GrayImage(width: dw, height: dh, pixels: out)
    }

    /// cv2.GaussianBlur with ksize 3 or 5 and sigma 0: fixed kernels [1 2 1]/4 or [1 4 6 4 1]/16,
    /// mirrored edges (BORDER_REFLECT_101), one rounding at the end.
    static func gaussian(_ src: GrayImage, size: Int) -> GrayImage {
        let k: [Int] = size == 3 ? [1, 2, 1] : [1, 4, 6, 4, 1]
        let r = k.count / 2
        let scale = k.reduce(0, +) * k.reduce(0, +)
        let w = src.width, h = src.height
        func reflect(_ i: Int, _ n: Int) -> Int {
            if n == 1 { return 0 }
            var j = i
            while j < 0 || j >= n { j = j < 0 ? -j : 2 * n - 2 - j }
            return j
        }
        var tmp = [Int](repeating: 0, count: w * h)
        src.pixels.withUnsafeBufferPointer { p in
            for y in 0..<h {
                for x in 0..<w {
                    var acc = 0
                    for t in -r...r { acc += k[t + r] * Int(p[y * w + reflect(x + t, w)]) }
                    tmp[y * w + x] = acc
                }
            }
        }
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var acc = 0
                for t in -r...r { acc += k[t + r] * tmp[reflect(y + t, h) * w + x] }
                out[y * w + x] = UInt8(min(255, (acc + scale / 2) / scale))
            }
        }
        return GrayImage(width: w, height: h, pixels: out)
    }

    /// Grey opening with a k x k square (erode then dilate); pixels outside the image are ignored, as in OpenCV.
    static func openRect(_ src: GrayImage, k: Int) -> GrayImage {
        func pass(_ img: GrayImage, takeMin: Bool) -> GrayImage {
            let w = img.width, h = img.height, r = k / 2
            var tmp = [UInt8](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    var v: UInt8 = takeMin ? 255 : 0
                    for xx in max(0, x - r)...min(w - 1, x + r) {
                        let p = img.pixels[y * w + xx]
                        v = takeMin ? min(v, p) : max(v, p)
                    }
                    tmp[y * w + x] = v
                }
            }
            var out = [UInt8](repeating: 0, count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    var v: UInt8 = takeMin ? 255 : 0
                    for yy in max(0, y - r)...min(h - 1, y + r) {
                        let p = tmp[yy * w + x]
                        v = takeMin ? min(v, p) : max(v, p)
                    }
                    out[y * w + x] = v
                }
            }
            return GrayImage(width: w, height: h, pixels: out)
        }
        return pass(pass(src, takeMin: true), takeMin: false)
    }

    /// Binary erode or dilate with a small structuring element given as offsets; outside pixels ignored.
    static func morph(_ m: [Bool], _ w: Int, _ h: Int, _ offsets: [(Int, Int)], erode: Bool) -> [Bool] {
        var out = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var v = erode
                for (dx, dy) in offsets {
                    let xx = x + dx, yy = y + dy
                    if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
                    let p = m[yy * w + xx]
                    if erode { if !p { v = false; break } } else { if p { v = true; break } }
                }
                out[y * w + x] = v
            }
        }
        return out
    }

    static let cross3: [(Int, Int)] = [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)]
    static let ellipse5: [(Int, Int)] = {
        var o: [(Int, Int)] = [(0, -2), (0, 2)]
        for dy in -1...1 { for dx in -2...2 { o.append((dx, dy)) } }
        return o
    }()

    /// cv2.distanceTransform(DIST_L2, maskSize 5): 5x5 chamfer with weights 1, 1.4, 2.1969; outside the image
    /// counts as "not background", so a blob touching the edge is not cut short.
    static func distance(_ m: [Bool], _ w: Int, _ h: Int) -> [Float] {
        let a: Float = 1, b: Float = 1.4, c: Float = 2.1969
        let inf: Float = 1e9
        var d = m.map { $0 ? inf : 0 }
        let fwd: [(Int, Int, Float)] = [(-1, -2, c), (1, -2, c), (-2, -1, c), (-1, -1, b), (0, -1, a), (1, -1, b), (2, -1, c), (-1, 0, a)]
        let bwd: [(Int, Int, Float)] = fwd.map { (-$0.0, -$0.1, $0.2) }
        for y in 0..<h {
            for x in 0..<w where d[y * w + x] > 0 {
                var v = d[y * w + x]
                for (dx, dy, wt) in fwd {
                    let xx = x + dx, yy = y + dy
                    if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
                    v = min(v, d[yy * w + xx] + wt)
                }
                d[y * w + x] = v
            }
        }
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in stride(from: w - 1, through: 0, by: -1) where d[y * w + x] > 0 {
                var v = d[y * w + x]
                for (dx, dy, wt) in bwd {
                    let xx = x + dx, yy = y + dy
                    if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
                    v = min(v, d[yy * w + xx] + wt)
                }
                d[y * w + x] = v
            }
        }
        return d
    }

    struct Component { var minX: Int; var minY: Int; var maxX: Int; var maxY: Int; var area: Int }

    /// 8-connected components; label 0 is background.
    static func components(_ m: [Bool], _ w: Int, _ h: Int) -> (labels: [Int32], comps: [Component]) {
        var labels = [Int32](repeating: 0, count: w * h)
        var comps: [Component] = []
        var stack: [Int] = []
        for start in 0..<(w * h) where m[start] && labels[start] == 0 {
            let lab = Int32(comps.count + 1)
            var c = Component(minX: start % w, minY: start / w, maxX: start % w, maxY: start / w, area: 0)
            labels[start] = lab
            stack.append(start)
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                c.area += 1
                c.minX = min(c.minX, x); c.maxX = max(c.maxX, x)
                c.minY = min(c.minY, y); c.maxY = max(c.maxY, y)
                for dy in -1...1 {
                    for dx in -1...1 {
                        let xx = x + dx, yy = y + dy
                        if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
                        let j = yy * w + xx
                        if m[j] && labels[j] == 0 { labels[j] = lab; stack.append(j) }
                    }
                }
            }
            comps.append(c)
        }
        return (labels, comps)
    }

    /// numpy.percentile (linear interpolation) on 8-bit values, via a histogram.
    static func percentile(_ hist: [Int], _ n: Int, _ q: Double) -> Double {
        let pos = q / 100 * Double(n - 1)
        let lo = Int(pos.rounded(.down)), hi = min(n - 1, lo + 1)
        func kth(_ k: Int) -> Double {
            var seen = 0
            for v in 0..<256 {
                seen += hist[v]
                if seen > k { return Double(v) }
            }
            return 255
        }
        let a = kth(lo), b = kth(hi)
        return a + (b - a) * (pos - Double(lo))
    }
}

// MARK: - Ball finder

public struct BallFinderParams: Codable, Equatable {
    public var minDiameterPx = 36.0
    public var maxDiameterPx = 140.0
    public var scale = 0.5
    public var minRelativeContrast = 0.35
    public var maxSurroundCover = 0.72
    public var stillTolerancePx = 4.0
    public var stillMinSeconds = 0.5
    /// Centre below the half-size grid step: "none" (validated Milestone 2 centre) or "vpeak" (V-shaped peak of the
    /// distance map), as lab/ballfinder.py subpixel_centre. Being tried in Milestone 6.
    public var subpixel = "none"
    public init() {}
}

public struct BallCandidate: Equatable {
    public var x: Double
    public var y: Double
    public var diameter: Double
    public var surroundCover: Double
    public var contrast: Double
    public var score: Double { min(contrast, 1) * (1 - surroundCover) }
}

public enum BallFinder {
    /// Candidate balls in a full-resolution grey frame, best first. `roi` is the mat area in full-res pixels.
    public static func find(in frame: GrayImage, params p: BallFinderParams = BallFinderParams(), roi: PixelRect? = nil) -> [BallCandidate] {
        if let roi {
            let m = Int(p.maxDiameterPx / 2)
            let x0 = max(0, roi.x - m), y0 = max(0, roi.y - m)
            let x1 = min(frame.width, roi.x + roi.width + m), y1 = min(frame.height, roi.y + roi.height + m)
            let found = find(in: frame.crop(x: x0, y: y0, width: x1 - x0, height: y1 - y0), params: p)
            return found.map { var d = $0; d.x += Double(x0); d.y += Double(y0); return d }
                .filter {
                    Double(roi.x) <= $0.x && $0.x <= Double(roi.x + roi.width) &&
                        Double(roi.y) <= $0.y && $0.y <= Double(roi.y + roi.height)
                }
        }

        var gray = frame
        if p.scale != 1 {
            gray = ImageOps.resizeArea(gray, width: ImageOps.scaledSize(gray.width, p.scale), height: ImageOps.scaledSize(gray.height, p.scale))
        }
        gray = ImageOps.gaussian(gray, size: 3)
        let w = gray.width, h = gray.height

        // Background: grey opening at 1/4 size, blurred, scaled back; top-hat = image minus background.
        let small = ImageOps.resizeArea(gray, width: ImageOps.scaledSize(w, 0.25), height: ImageOps.scaledSize(h, 0.25))
        let k = max(3, Int((p.maxDiameterPx * p.scale * 0.25 * 1.3).rounded(.toNearestOrEven)) | 1)
        let bg = ImageOps.resizeLinear(ImageOps.gaussian(ImageOps.openRect(small, k: k), size: 5), width: w, height: h)
        var tophat = [UInt8](repeating: 0, count: w * h)
        var hist = [Int](repeating: 0, count: 256)
        for i in 0..<(w * h) {
            let v = gray.pixels[i] > bg.pixels[i] ? gray.pixels[i] - bg.pixels[i] : 0
            tophat[i] = v
            hist[Int(v)] += 1
        }
        let lo = ImageOps.percentile(hist, w * h, 50)
        let hi = ImageOps.percentile(hist, w * h, 99.9)
        let span = max(hi - lo, 4.0)
        let cut = p.minRelativeContrast * span

        var mask = tophat.map { Double($0) - lo >= cut }
        mask = ImageOps.morph(ImageOps.morph(mask, w, h, ImageOps.cross3, erode: true), w, h, ImageOps.cross3, erode: false)
        mask = ImageOps.morph(ImageOps.morph(mask, w, h, ImageOps.ellipse5, erode: false), w, h, ImageOps.ellipse5, erode: true)

        let dist = ImageOps.distance(mask, w, h)
        let (labels, comps) = ImageOps.components(mask, w, h)
        let rMin = p.minDiameterPx * p.scale / 2, rMax = p.maxDiameterPx * p.scale / 2
        var out: [BallCandidate] = []
        for (idx, c) in comps.enumerated() {
            if Double(c.area) < Double.pi * rMin * rMin * 0.8 { continue }
            let lab = Int32(idx + 1)
            var r: Float = -1
            var cx = 0, cy = 0
            for y in c.minY...c.maxY {
                for x in c.minX...c.maxX where labels[y * w + x] == lab && dist[y * w + x] > r {
                    r = dist[y * w + x]; cx = x; cy = y
                }
            }
            let rd = Double(r)
            if rd < rMin || rd > rMax { continue }
            let R = Int((rd * 1.3).rounded(.up)) + 1
            var ringN = 0, ringOn = 0, insideN = 0
            var insideSum = 0.0
            for y in max(0, cy - R)..<min(h, cy + R + 1) {
                for x in max(0, cx - R)..<min(w, cx + R + 1) {
                    let rr = ((Double(x - cx) * Double(x - cx)) + Double(y - cy) * Double(y - cy)).squareRoot()
                    if rr > rd + 1 && rr <= rd * 1.3 {
                        ringN += 1
                        if mask[y * w + x] { ringOn += 1 }
                    }
                    if rr <= rd {
                        insideN += 1
                        insideSum += Double(tophat[y * w + x])
                    }
                }
            }
            if ringN == 0 { continue }
            let cover = Double(ringOn) / Double(ringN)
            if cover > p.maxSurroundCover { continue }
            let contrast = (insideSum / Double(insideN) - lo) / span
            var fx = Double(cx), fy = Double(cy)
            if p.subpixel == "vpeak" {
                func val(_ y: Int, _ x: Int) -> Double {
                    (0..<w).contains(x) && (0..<h).contains(y) && labels[y * w + x] == lab ? Double(dist[y * w + x]) : 0
                }
                func off(_ fm: Double, _ f0: Double, _ fp: Double) -> Double {
                    let den = 2 * (f0 - min(fm, fp))
                    return den > 0 ? min(0.5, max(-0.5, (fp - fm) / den)) : 0
                }
                fx += off(val(cy, cx - 1), val(cy, cx), val(cy, cx + 1))
                fy += off(val(cy - 1, cx), val(cy, cx), val(cy + 1, cx))
            }
            out.append(BallCandidate(x: fx / p.scale, y: fy / p.scale, diameter: 2 * rd / p.scale,
                                     surroundCover: cover, contrast: contrast))
        }
        return out.sorted { $0.score > $1.score }
    }
}

// MARK: - At rest

public struct RestSegment: Codable, Equatable {
    public var startS: Double
    public var endS: Double
    public var x: Double
    public var y: Double
    public var diameter: Double
    public var frames: Int
}

public enum RestFinder {
    static func median(_ v: [Double]) -> Double {
        let s = v.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    /// Periods where the best candidate stays put. times[i] in seconds; best[i] nil when nothing was found.
    public static func segments(times: [Double], best: [BallCandidate?], params p: BallFinderParams = BallFinderParams()) -> [RestSegment] {
        var segs: [RestSegment] = []
        var run: [(Double, BallCandidate)] = []
        func closeRun() {
            guard run.count >= 2, run.last!.0 - run.first!.0 >= p.stillMinSeconds else { return }
            segs.append(RestSegment(startS: run.first!.0, endS: run.last!.0, x: median(run.map { $0.1.x }),
                                    y: median(run.map { $0.1.y }), diameter: median(run.map { $0.1.diameter }), frames: run.count))
        }
        for (t, d) in zip(times, best) {
            guard let d else { closeRun(); run = []; continue }
            if !run.isEmpty {
                let tail = run.suffix(15)
                let ax = median(tail.map { $0.1.x }), ay = median(tail.map { $0.1.y })
                if ((d.x - ax) * (d.x - ax) + (d.y - ay) * (d.y - ay)).squareRoot() > p.stillTolerancePx {
                    closeRun(); run = []
                }
            }
            run.append((t, d))
        }
        closeRun()

        var merged: [RestSegment] = []
        for s in segs {
            if let m = merged.last, s.startS - m.endS <= 0.2,
               ((s.x - m.x) * (s.x - m.x) + (s.y - m.y) * (s.y - m.y)).squareRoot() <= p.stillTolerancePx {
                let total = Double(m.frames + s.frames)
                merged[merged.count - 1] = RestSegment(
                    startS: m.startS, endS: s.endS,
                    x: (m.x * Double(m.frames) + s.x * Double(s.frames)) / total,
                    y: (m.y * Double(m.frames) + s.y * Double(s.frames)) / total,
                    diameter: (m.diameter * Double(m.frames) + s.diameter * Double(s.frames)) / total,
                    frames: m.frames + s.frames)
            } else {
                merged.append(s)
            }
        }
        return merged
    }
}
