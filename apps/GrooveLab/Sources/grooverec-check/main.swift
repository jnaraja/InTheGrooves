// grooverec-check --device obsbot --seconds 10 --out <folder>
// Records through the same GrooveCore path the Groove Lab app uses, without a window, and prints the result.
// Does not touch data/manifest.csv.
import Foundation
import AVFoundation
import GrooveCore

let args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(1) }

let key = option("--device") ?? "obsbot"
let seconds = Double(option("--seconds") ?? "10") ?? 10
let fps = Double(option("--fps") ?? "60") ?? 60
let out = URL(fileURLWithPath: option("--out") ?? FileManager.default.temporaryDirectory.appendingPathComponent("grooverec-check").path)

let device: AVCaptureDevice
do { device = try CameraCatalog.find(key) } catch { fail(error.localizedDescription) }
guard let format = CameraCatalog.format(on: device, width: 1920, height: 1080, fps: fps) else { fail("no 1920x1080 format at \(fps) fps") }

let camera = CameraSession()
let started = DispatchSemaphore(value: 0)
Task { if !(await CameraCatalog.ensureAccess()) { fail("camera access denied") }; started.signal() }
started.wait()
do { try camera.start(device: device, format: format, fps: fps) } catch { fail(error.localizedDescription) }
guard let a = camera.active else { fail("camera did not report its settings") }
print(String(format: "Camera set: %@ %dx%d %@ at %.2f fps", a.deviceName, a.width, a.height, a.pixelFormat, a.fps))

Thread.sleep(forTimeInterval: 3)  // the OBSBOT sends its first frame about 2.2 s after start
let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
let recorder: ClipRecorder
do {
    recorder = try ClipRecorder(clipID: "\(stamp)_check", folder: out, width: a.width, height: a.height, fps: a.fps.rounded(),
                                deviceName: a.deviceName, deviceUniqueID: a.deviceUniqueID)
} catch { fail(error.localizedDescription) }
camera.attach(recorder)
print("Recording \(Int(seconds)) s...")
Thread.sleep(forTimeInterval: seconds)
_ = camera.detach()
camera.stop()

let done = DispatchSemaphore(value: 0)
Task {
    do {
        let c = try await recorder.finish()
        print(String(format: "Frames: %d received, %d written, %d skipped by encoder, %d driver drops",
                     c.framesReceived, c.framesWritten, c.framesSkippedByWriter, c.driverDrops))
        print(String(format: "Span: %.2f s, mean %.2f fps, missed by count %d", c.durationSeconds, c.meanFPS, c.missedFramesByCount))
        print(String(format: "File: %.1f MB (%.1f Mbit/s), sha256 %@", Double(c.fileBytes) / 1e6,
                     Double(c.fileBytes) * 8 / 1e6 / max(c.durationSeconds, 0.001), String(c.sha256.prefix(12))))
        print("Saved: \(recorder.movieURL.path)")
    } catch { fail(error.localizedDescription) }
    done.signal()
}
done.wait()
