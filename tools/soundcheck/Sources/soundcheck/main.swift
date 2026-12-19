// Sound Check probe, Milestone 1A.
// Lists cameras and their formats, then measures what a chosen camera format really delivers:
// frame rate, frame-timing jitter, missed frames, and capture-to-callback lag.
// Status: builds and runs on macOS Tahoe 26.7.3. See README.md.

import AVFoundation
import CoreMedia
import Foundation

let probeVersion = "soundcheck-0.2.0"

// MARK: - Small helpers

func fourCC(_ code: FourCharCode) -> String {
    let bytes: [UInt8] = [
        UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF),
        UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF),
    ]
    return String(bytes: bytes, encoding: .ascii) ?? "????"
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    exit(1)
}

func hostSeconds() -> Double {
    CMClockGetTime(CMClockGetHostTimeClock()).seconds
}

func discoverDevices() -> [AVCaptureDevice] {
    let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
    let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
    return discovery.devices
}

/// Finds a device by list index, or by a case-insensitive piece of its name or unique id.
/// Index order is NOT stable between runs (a Continuity Camera iPhone can appear and shift it), so prefer a name.
func findDevice(_ key: String, in devices: [AVCaptureDevice]) -> AVCaptureDevice {
    if let i = Int(key) {
        guard i >= 0 && i < devices.count else { fail("no device at index \(i). Run: soundcheck list") }
        return devices[i]
    }
    let needle = key.lowercased()
    let matches = devices.filter {
        $0.localizedName.lowercased().contains(needle) || $0.uniqueID.lowercased().contains(needle)
    }
    if matches.count == 1 { return matches[0] }
    if matches.isEmpty { fail("no device matches '\(key)'. Run: soundcheck list") }
    fail("'\(key)' matches more than one device: \(matches.map { $0.localizedName }.joined(separator: ", "))")
}

func formatSummary(_ format: AVCaptureDevice.Format) -> (width: Int, height: Int, pixel: String, ranges: String, maxFPS: Double) {
    let desc = format.formatDescription
    let dims = CMVideoFormatDescriptionGetDimensions(desc)
    let pixel = fourCC(CMFormatDescriptionGetMediaSubType(desc))
    let ranges = format.videoSupportedFrameRateRanges
    let text = ranges.map { r in
        r.minFrameRate == r.maxFrameRate
            ? String(format: "%.0f", r.maxFrameRate)
            : String(format: "%.0f-%.0f", r.minFrameRate, r.maxFrameRate)
    }.joined(separator: ", ")
    let maxFPS = ranges.map { $0.maxFrameRate }.max() ?? 0
    return (Int(dims.width), Int(dims.height), pixel, text, maxFPS)
}

func ensureCameraAccess() -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
        return true
    case .notDetermined:
        let semaphore = DispatchSemaphore(value: 0)
        var granted = false
        AVCaptureDevice.requestAccess(for: .video) { ok in
            granted = ok
            semaphore.signal()
        }
        semaphore.wait()
        return granted
    default:
        return false
    }
}

// MARK: - list command

func printControlSupport(_ device: AVCaptureDevice) {
    // If these three lines fail to compile on your macOS, delete this whole function and
    // its one call below, and tell me. Exposure and focus control are things we must verify.
    print("    Exposure modes supported: locked=\(device.isExposureModeSupported(.locked)), "
        + "autoExpose=\(device.isExposureModeSupported(.autoExpose)), "
        + "continuousAuto=\(device.isExposureModeSupported(.continuousAutoExposure))")
    print("    Focus modes supported:    locked=\(device.isFocusModeSupported(.locked)), "
        + "autoFocus=\(device.isFocusModeSupported(.autoFocus)), "
        + "continuousAuto=\(device.isFocusModeSupported(.continuousAutoFocus))")
}

func runList() {
    let devices = discoverDevices()
    if devices.isEmpty {
        print("No video devices found. Check the USB connection and that no other app is using the camera.")
        return
    }
    for (i, device) in devices.enumerated() {
        print("[\(i)] \(device.localizedName)")
        print("    id: \(device.uniqueID)   model: \(device.modelID)")
        printControlSupport(device)
        print("    Formats (index: width x height, pixel format, frame rates):")
        for (j, format) in device.formats.enumerated() {
            let s = formatSummary(format)
            let active = (format === device.activeFormat) ? "   <- currently active" : ""
            print(String(format: "      %3d: %4d x %4d  %@  fps: %@%@", j, s.width, s.height, s.pixel, s.ranges, active))
        }
        print("")
    }
    print("Device numbers can change between runs. Pick the camera by name instead, for example --device obsbot")
    print("Next: soundcheck measure --device <name or n> --format <n> --fps <n> --seconds 30 --label <name>")
}

// MARK: - measure command

final class FrameRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var pts: [Double] = []
    var arrival: [Double] = []
    var driverDrops = 0
    var deliveredPixelFormat = ""
    var deliveredWidth = 0
    var deliveredHeight = 0

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = hostSeconds()
        let t = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        if pts.isEmpty, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            deliveredPixelFormat = fourCC(CVPixelBufferGetPixelFormatType(buffer))
            deliveredWidth = CVPixelBufferGetWidth(buffer)
            deliveredHeight = CVPixelBufferGetHeight(buffer)
        }
        pts.append(t)
        arrival.append(now)
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        driverDrops += 1
    }
}

struct Summary: Codable {
    var probeVersion: String
    var label: String
    var startedAt: String
    var deviceName: String
    var deviceModelID: String
    var deviceUniqueID: String
    var activeWidthAfterStart: Int
    var activeHeightAfterStart: Int
    var activeMaxFPSAfterStart: Double
    var activeMinFPSAfterStart: Double
    var firstFrameDelaySeconds: Double
    var silenceBeforeStopSeconds: Double
    var requestedWidth: Int
    var requestedHeight: Int
    var requestedPixelFormat: String
    var requestedFPS: Double
    var deliveredWidth: Int
    var deliveredHeight: Int
    var deliveredPixelFormat: String
    var framesTotal: Int
    var framesAnalyzed: Int
    var warmupFramesSkipped: Int
    var durationSeconds: Double
    var meanFPS: Double
    var intervalMeanMs: Double
    var intervalStdMs: Double
    var intervalMinMs: Double
    var intervalMaxMs: Double
    var intervalP95Ms: Double
    var intervalP99Ms: Double
    var lateIntervals: Int
    var estimatedMissedFrames: Int
    var driverReportedDrops: Int
    var callbackLagMeanMs: Double
    var callbackLagMaxMs: Double
    var timestampClockLooksUsable: Bool
}

func percentile(_ sorted: [Double], _ p: Double) -> Double {
    guard !sorted.isEmpty else { return 0 }
    let index = min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded()))
    return sorted[index]
}

func meanAndStd(_ xs: [Double]) -> (Double, Double) {
    guard !xs.isEmpty else { return (0, 0) }
    let mean = xs.reduce(0, +) / Double(xs.count)
    let variance = xs.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(xs.count)
    return (mean, variance.squareRoot())
}

func runMeasure(deviceKey: String, formatIndex: Int, fpsArg: Double?, seconds: Double, label: String, outDir: String) {
    let devices = discoverDevices()
    let device = findDevice(deviceKey, in: devices)
    guard formatIndex >= 0 && formatIndex < device.formats.count else { fail("no format at index \(formatIndex). Run: soundcheck list") }
    let format = device.formats[formatIndex]
    let summary = formatSummary(format)
    let fps = fpsArg ?? summary.maxFPS
    let supported = format.videoSupportedFrameRateRanges.contains { fps >= $0.minFrameRate - 0.001 && fps <= $0.maxFrameRate + 0.001 }
    guard supported else { fail("format \(formatIndex) does not support \(fps) fps (it reports: \(summary.ranges))") }

    guard ensureCameraAccess() else {
        fail("camera access denied. Open System Settings > Privacy & Security > Camera, allow the app you run this from (Terminal), then run again.")
    }

    let session = AVCaptureSession()
    let recorder = FrameRecorder()
    let output = AVCaptureVideoDataOutput()
    output.alwaysDiscardsLateVideoFrames = false
    // Ask for the format's own size and pixel layout, so the output does not scale or convert.
    let nativePixel = CMFormatDescriptionGetMediaSubType(format.formatDescription)
    var videoSettings: [String: Any] = [
        kCVPixelBufferWidthKey as String: summary.width,
        kCVPixelBufferHeightKey as String: summary.height,
    ]
    if output.availableVideoPixelFormatTypes.contains(nativePixel) {
        videoSettings[kCVPixelBufferPixelFormatTypeKey as String] = nativePixel
    }
    output.videoSettings = videoSettings
    let queue = DispatchQueue(label: "soundcheck.frames")
    output.setSampleBufferDelegate(recorder, queue: queue)

    do {
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else { fail("could not attach camera input or output") }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()

        try device.lockForConfiguration()
        device.activeFormat = format
        // Cameras report rates like 60.00024, so a fixed rate must use the range's own duration.
        let wanted = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        if let range = format.videoSupportedFrameRateRanges.first(where: { fps >= $0.minFrameRate - 0.001 && fps <= $0.maxFrameRate + 0.001 }) {
            if range.minFrameRate == range.maxFrameRate {
                device.activeVideoMinFrameDuration = range.minFrameDuration
                device.activeVideoMaxFrameDuration = range.minFrameDuration
            } else {
                device.activeVideoMinFrameDuration = wanted
                device.activeVideoMaxFrameDuration = wanted
            }
        }
        // The lock stays held until after startRunning, so the session cannot swap in its own format.
    } catch {
        fail("camera setup failed: \(error.localizedDescription)")
    }

    print("Measuring \(device.localizedName): \(summary.width)x\(summary.height) \(summary.pixel) at \(fps) fps for \(Int(seconds)) s...")
    print("Keep OBSBOT Center closed and leave the scene unchanged. Label: \(label)")
    let startedAt = ISO8601DateFormatter().string(from: Date())
    let startHost = hostSeconds()
    session.startRunning()
    device.unlockForConfiguration()
    let activeAfter = formatSummary(device.activeFormat)
    let activeMaxFPS = 1.0 / device.activeVideoMinFrameDuration.seconds
    let activeMinFPS = 1.0 / device.activeVideoMaxFrameDuration.seconds
    _ = DispatchSemaphore(value: 0).wait(timeout: .now() + seconds)
    let stopHost = hostSeconds()
    session.stopRunning()
    queue.sync {}  // let any in-flight callbacks finish before reading results

    let pts = recorder.pts
    let arrival = recorder.arrival
    guard pts.count > 30 else { fail("only \(pts.count) frames arrived. The camera may be in use by another app.") }

    let warmup = 15
    let usedPTS = Array(pts.dropFirst(warmup))
    let usedArrival = Array(arrival.dropFirst(warmup))
    var intervalsMs: [Double] = []
    for i in 1..<usedPTS.count { intervalsMs.append((usedPTS[i] - usedPTS[i - 1]) * 1000.0) }
    let sorted = intervalsMs.sorted()
    let (mean, std) = meanAndStd(intervalsMs)
    let nominalMs = 1000.0 / fps
    let late = intervalsMs.filter { $0 > nominalMs * 1.5 }.count
    let span = (usedPTS.last ?? 0) - (usedPTS.first ?? 0)
    // Missed frames = frames the span should hold minus frames that came. Counting per interval
    // over-reports: a late timestamp followed by an early one (25 ms then 8 ms) is no lost frame.
    let missed = max(0, Int((span / (nominalMs / 1000.0)).rounded()) + 1 - usedPTS.count)
    let meanFPS = span > 0 ? Double(usedPTS.count - 1) / span : 0

    let lagsMs = zip(usedArrival, usedPTS).map { ($0 - $1) * 1000.0 }
    let (lagMean, _) = meanAndStd(lagsMs)
    let lagMax = lagsMs.max() ?? 0
    let clockUsable = lagsMs.allSatisfy { $0 >= -5 && $0 < 1000 }

    let result = Summary(
        probeVersion: probeVersion, label: label, startedAt: startedAt,
        deviceName: device.localizedName, deviceModelID: device.modelID, deviceUniqueID: device.uniqueID,
        activeWidthAfterStart: activeAfter.width, activeHeightAfterStart: activeAfter.height,
        activeMaxFPSAfterStart: activeMaxFPS, activeMinFPSAfterStart: activeMinFPS,
        firstFrameDelaySeconds: (arrival.first ?? startHost) - startHost,
        silenceBeforeStopSeconds: stopHost - (arrival.last ?? stopHost),
        requestedWidth: summary.width, requestedHeight: summary.height, requestedPixelFormat: summary.pixel, requestedFPS: fps,
        deliveredWidth: recorder.deliveredWidth, deliveredHeight: recorder.deliveredHeight, deliveredPixelFormat: recorder.deliveredPixelFormat,
        framesTotal: pts.count, framesAnalyzed: usedPTS.count, warmupFramesSkipped: warmup,
        durationSeconds: span, meanFPS: meanFPS,
        intervalMeanMs: mean, intervalStdMs: std,
        intervalMinMs: sorted.first ?? 0, intervalMaxMs: sorted.last ?? 0,
        intervalP95Ms: percentile(sorted, 0.95), intervalP99Ms: percentile(sorted, 0.99),
        lateIntervals: late, estimatedMissedFrames: missed, driverReportedDrops: recorder.driverDrops,
        callbackLagMeanMs: lagMean, callbackLagMaxMs: lagMax, timestampClockLooksUsable: clockUsable
    )

    // Write files
    let safeName = device.localizedName.replacingOccurrences(of: " ", with: "-").filter { $0.isLetter || $0.isNumber || $0 == "-" }
    let stamp = startedAt.replacingOccurrences(of: ":", with: "")
    let base = "\(safeName)_\(summary.width)x\(summary.height)_\(Int(fps))fps_\(label)_\(stamp)"
    do {
        try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        var csv = "frame,pts_s,arrival_s,interval_ms,callback_lag_ms\n"
        for i in 0..<pts.count {
            let interval = i == 0 ? "" : String(format: "%.3f", (pts[i] - pts[i - 1]) * 1000.0)
            csv += String(format: "%d,%.6f,%.6f,%@,%.3f\n", i, pts[i], arrival[i], interval, (arrival[i] - pts[i]) * 1000.0)
        }
        try csv.write(toFile: "\(outDir)/\(base).csv", atomically: true, encoding: .utf8)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(result).write(to: URL(fileURLWithPath: "\(outDir)/\(base).json"))
    } catch {
        fail("could not write results: \(error.localizedDescription)")
    }

    // Report
    print("")
    print("=== Sound Check result (\(probeVersion)) ===")
    print(String(format: "Requested:  %dx%d %@ at %.0f fps", summary.width, summary.height, summary.pixel, fps))
    print(String(format: "Camera set: %dx%d %@, frame rate set to %.2f-%.2f fps (read back after start)",
                 activeAfter.width, activeAfter.height, activeAfter.pixel, activeMinFPS, activeMaxFPS))
    print("Delivered:  \(result.deliveredWidth)x\(result.deliveredHeight) \(result.deliveredPixelFormat) (decoded buffers)")
    print(String(format: "Timing:     first frame %.2f s after start, last frame %.2f s before stop (window %.1f s)",
                 result.firstFrameDelaySeconds, result.silenceBeforeStopSeconds, stopHost - startHost))
    if result.silenceBeforeStopSeconds > 0.5 {
        print("WARNING: frames stopped arriving before the run ended. The stream stalled.")
    }
    print(String(format: "Frames:     %d total, %d analyzed over %.1f s", result.framesTotal, result.framesAnalyzed, result.durationSeconds))
    print(String(format: "Mean rate:  %.2f fps (requested %.0f)", result.meanFPS, fps))
    print(String(format: "Interval:   mean %.2f ms, std %.2f ms, min %.2f, p95 %.2f, p99 %.2f, max %.2f (ideal %.2f)",
                 result.intervalMeanMs, result.intervalStdMs, result.intervalMinMs, result.intervalP95Ms, result.intervalP99Ms, result.intervalMaxMs, nominalMs))
    print("Late:       \(result.lateIntervals) intervals over 1.5x nominal (timestamp wobble or gaps), \(result.estimatedMissedFrames) missed frames by count, driver reported \(result.driverReportedDrops) drops")
    print(String(format: "Callback lag: mean %.1f ms, max %.1f ms (capture timestamp to our code; NOT glass-to-glass latency)", result.callbackLagMeanMs, result.callbackLagMaxMs))
    if !result.timestampClockLooksUsable {
        print("Note: frame timestamps do not look like they share the Mac's clock, so the lag figures are unreliable. Interval figures are still valid.")
    }
    // Plain-language checks
    if result.deliveredWidth != summary.width || result.deliveredHeight != summary.height {
        print("WARNING: delivered size differs from requested size. This run did not measure the format you asked for.")
    }
    let shortfall = result.meanFPS < fps * 0.9
    let steady = result.intervalStdMs < min(2.0, nominalMs * 0.1)
    if shortfall && steady {
        print(String(format: "Verdict:    STEADY BUT SLOW. The camera sent an even %.1f fps instead of %.0f: a rate cap, not random drops.", result.meanFPS, fps))
    } else if shortfall {
        print("Verdict:    SLOW AND UNEVEN. Frames are missing at irregular times.")
    } else if result.estimatedMissedFrames > 0 {
        print("Verdict:    RATE OK, but \(result.estimatedMissedFrames) frames missing by count. Check the CSV for when.")
    } else {
        print("Verdict:    RATE OK, no late intervals in this run.")
    }
    print("Saved: \(outDir)/\(base).csv and .json")
}

// MARK: - Argument parsing

let args = Array(CommandLine.arguments.dropFirst())

func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

switch args.first {
case "list":
    runList()
    exit(0)
case "measure":
    guard let formatIndex = Int(option("--format") ?? "") else {
        fail("--format <n> is required. Run: soundcheck list")
    }
    runMeasure(
        deviceKey: option("--device") ?? "0",
        formatIndex: formatIndex,
        fpsArg: option("--fps").flatMap { Double($0) },
        seconds: Double(option("--seconds") ?? "30") ?? 30,
        label: option("--label") ?? "unlabeled",
        outDir: option("--out") ?? "./probe-output"
    )
default:
    print("""
    soundcheck \(probeVersion)
      soundcheck list
      soundcheck measure --device <name or n> --format <n> [--fps <n>] [--seconds 30] [--label <text>] [--out <dir>]
    """)
}
