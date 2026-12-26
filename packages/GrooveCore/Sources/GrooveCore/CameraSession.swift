// A running camera: fixed format and frame rate, live timing stats, and an optional recorder fed every frame.
// Setup order follows the tested probe: hold the configuration lock through startRunning, ask the output for the
// native size and pixel format, then read back what the camera actually uses.
import AVFoundation
import CoreMedia

public struct LiveStats {
    public var framesTotal = 0
    public var driverDrops = 0
    /// Why the camera dropped them: our frame callback was too slow ("late"), no free picture buffers (frames held
    /// too long by the encoder or by us), or another reason.
    public var dropsLate = 0, dropsOutOfBuffers = 0, dropsOther = 0
    /// Frame rate over the last ~2 s of timestamps.
    public var recentFPS = 0.0
    /// Standard deviation of frame intervals over the same window, in ms.
    public var recentIntervalStdMs = 0.0
    public var lastFrameHostTime = 0.0
    /// Mean luma (0-255) inside the meter region, sampled every 15th frame. See LightCheck.
    public var meanLuma = 0.0

    public init() {}
}

public struct ActiveCameraSettings {
    public let deviceName: String
    public let deviceUniqueID: String
    public let width: Int
    public let height: Int
    public let pixelFormat: String
    public let fps: Double
}

public final class CameraSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    public let session = AVCaptureSession()
    public private(set) var active: ActiveCameraSettings?

    /// Called on the frame queue about 4 times a second. Hop to the main thread before touching UI.
    public var onStats: ((LiveStats) -> Void)?

    /// Optional live ball finder, offered every frame (it skips frames while busy).
    public var ballTracker: LiveBallTracker?

    /// Optional live putt timer, offered every frame (it copies the mat area and returns at once).
    public var puttTimer: LivePuttTimer?

    private let output = AVCaptureVideoDataOutput()
    // Frame delivery above the processing queues (putt timer, ball finder), so a slow search cannot hold frames.
    private let queue = DispatchQueue(label: "groovecore.camera.frames", qos: .userInteractive)
    private var input: AVCaptureDeviceInput?
    // Touched only on `queue`:
    private var recorder: ClipRecorder?
    private var stats = LiveStats()
    private var recentPTS: [Double] = []
    private var meterRegion = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Region (normalized 0-1, origin top-left) the light meter averages over, usually the mat.
    public func setMeterRegion(_ region: CGRect?) {
        let r = region ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        queue.async { self.meterRegion = r }
    }

    public override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = false  // a recording needs every frame
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// Blocks while the camera starts (about 2 s for the OBSBOT). Call off the main thread.
    public func start(device: AVCaptureDevice, format: AVCaptureDevice.Format, fps: Double) throws {
        guard CameraCatalog.supports(format, fps: fps) else {
            throw GrooveError.unsupportedRate(fps, FormatInfo(format).ratesText)
        }
        stop()
        let info = FormatInfo(format)

        session.beginConfiguration()
        if let old = input { session.removeInput(old) }
        let newInput: AVCaptureDeviceInput
        do { newInput = try AVCaptureDeviceInput(device: device) } catch {
            session.commitConfiguration()
            throw GrooveError.setupFailed(error.localizedDescription)
        }
        guard session.canAddInput(newInput) else {
            session.commitConfiguration()
            throw GrooveError.setupFailed("cannot attach \(device.localizedName)")
        }
        session.addInput(newInput)
        input = newInput
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                throw GrooveError.setupFailed("cannot attach frame output")
            }
            session.addOutput(output)
        }
        #if os(macOS)
        var settings: [String: Any] = [
            kCVPixelBufferWidthKey as String: info.width,
            kCVPixelBufferHeightKey as String: info.height,
        ]
        #else
        var settings: [String: Any] = [:]  // iOS output takes the pixel format only; size comes from activeFormat
        #endif
        let native = CMFormatDescriptionGetMediaSubType(format.formatDescription)
        if output.availableVideoPixelFormatTypes.contains(native) {
            settings[kCVPixelBufferPixelFormatTypeKey as String] = native
        }
        output.videoSettings = settings
        session.commitConfiguration()

        do { try device.lockForConfiguration() } catch { throw GrooveError.setupFailed(error.localizedDescription) }
        device.activeFormat = format
        if let range = format.videoSupportedFrameRateRanges.first(where: { fps >= $0.minFrameRate - 0.001 && fps <= $0.maxFrameRate + 0.001 }) {
            // Cameras report rates like 60.00024, so a fixed-rate range must use its own duration.
            let duration = range.minFrameRate == range.maxFrameRate
                ? range.minFrameDuration
                : CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        }
        queue.sync {
            stats = LiveStats()
            recentPTS.removeAll()
        }
        session.startRunning()
        device.unlockForConfiguration()
        // Some cameras fall back to their default rate when the session starts: check, and set it once more if so.
        if abs(1.0 / device.activeVideoMinFrameDuration.seconds - fps) > 0.5,
           let range = format.videoSupportedFrameRateRanges.first(where: { fps >= $0.minFrameRate - 0.001 && fps <= $0.maxFrameRate + 0.001 }),
           (try? device.lockForConfiguration()) != nil {
            if device.activeFormat != format { device.activeFormat = format }
            let duration = range.minFrameRate == range.maxFrameRate ? range.minFrameDuration : CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
        }

        let after = FormatInfo(device.activeFormat)
        active = ActiveCameraSettings(
            deviceName: device.localizedName, deviceUniqueID: device.uniqueID,
            width: after.width, height: after.height, pixelFormat: after.pixelFormat,
            fps: 1.0 / device.activeVideoMinFrameDuration.seconds)
    }

    public func stop() {
        if session.isRunning { session.stopRunning() }
        active = nil
    }

    /// Starts feeding every frame to the recorder.
    public func attach(_ newRecorder: ClipRecorder) {
        queue.sync { recorder = newRecorder }
    }

    /// Stops feeding frames and hands back the recorder so the caller can finish it.
    public func detach() -> ClipRecorder? {
        queue.sync {
            let r = recorder
            recorder = nil
            return r
        }
    }

    // MARK: Frame callbacks (on `queue`)

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let arrival = hostSeconds()
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        recorder?.append(sampleBuffer, arrival: arrival)
        ballTracker?.offer(sampleBuffer)
        puttTimer?.offer(sampleBuffer)

        stats.framesTotal += 1
        stats.lastFrameHostTime = arrival
        recentPTS.append(pts)
        if recentPTS.count > 121 { recentPTS.removeFirst(recentPTS.count - 121) }
        if stats.framesTotal % 15 == 0, recentPTS.count > 2 {
            if let pb = CMSampleBufferGetImageBuffer(sampleBuffer) {
                stats.meanLuma = meanLuma(of: pb, in: meterRegion)
            }
            let span = recentPTS.last! - recentPTS.first!
            stats.recentFPS = span > 0 ? Double(recentPTS.count - 1) / span : 0
            let intervals = zip(recentPTS.dropFirst(), recentPTS).map { ($0 - $1) * 1000 }
            let mean = intervals.reduce(0, +) / Double(intervals.count)
            let variance = intervals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(intervals.count)
            stats.recentIntervalStdMs = variance.squareRoot()
            onStats?(stats)
        }
    }

    public func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        stats.driverDrops += 1
        let reason = CMGetAttachment(sampleBuffer, key: kCMSampleBufferAttachmentKey_DroppedFrameReason,
                                     attachmentModeOut: nil) as? String
        if reason == (kCMSampleBufferDroppedFrameReason_FrameWasLate as String) {
            stats.dropsLate += 1; recorder?.noteDriverDrop(.late)
        } else if reason == (kCMSampleBufferDroppedFrameReason_OutOfBuffers as String) {
            stats.dropsOutOfBuffers += 1; recorder?.noteDriverDrop(.outOfBuffers)
        } else {
            stats.dropsOther += 1; recorder?.noteDriverDrop(.other)
        }
    }
}
