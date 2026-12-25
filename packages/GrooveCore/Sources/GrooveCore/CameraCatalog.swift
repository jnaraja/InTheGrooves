// Finding cameras and their formats. Ported from the tested Sound Check probe (tools/soundcheck 0.2.0).
import AVFoundation
import CoreMedia

public enum GrooveError: LocalizedError {
    case noDevice(String)
    case ambiguousDevice(String, [String])
    case unsupportedRate(Double, String)
    case cameraAccessDenied
    case setupFailed(String)
    case recordingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noDevice(let key): return "No camera matches '\(key)'."
        case .ambiguousDevice(let key, let names): return "'\(key)' matches more than one camera: \(names.joined(separator: ", "))."
        case .unsupportedRate(let fps, let ranges): return "That format does not support \(fps) fps (it reports: \(ranges))."
        case .cameraAccessDenied: return "Camera access denied. Allow it in System Settings > Privacy & Security > Camera for the app you launch from (Terminal)."
        case .setupFailed(let why): return "Camera setup failed: \(why)"
        case .recordingFailed(let why): return "Recording failed: \(why)"
        }
    }
}

public func fourCC(_ code: FourCharCode) -> String {
    let bytes: [UInt8] = [
        UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF),
        UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF),
    ]
    return String(bytes: bytes, encoding: .ascii) ?? "????"
}

/// The Mac's host clock in seconds; camera timestamps on macOS use the same clock.
public func hostSeconds() -> Double {
    CMClockGetTime(CMClockGetHostTimeClock()).seconds
}

public struct FormatInfo: Hashable {
    public let width: Int
    public let height: Int
    public let pixelFormat: String
    public let maxFPS: Double
    public let ratesText: String

    public init(_ format: AVCaptureDevice.Format) {
        let desc = format.formatDescription
        let dims = CMVideoFormatDescriptionGetDimensions(desc)
        width = Int(dims.width)
        height = Int(dims.height)
        pixelFormat = fourCC(CMFormatDescriptionGetMediaSubType(desc))
        let ranges = format.videoSupportedFrameRateRanges
        maxFPS = ranges.map { $0.maxFrameRate }.max() ?? 0
        ratesText = ranges.map { r in
            r.minFrameRate == r.maxFrameRate
                ? String(format: "%.0f", r.maxFrameRate)
                : String(format: "%.0f-%.0f", r.minFrameRate, r.maxFrameRate)
        }.joined(separator: ", ")
    }

    public var label: String { "\(width) x \(height) \(pixelFormat), up to \(Int(maxFPS.rounded())) fps" }
}

public enum CameraCatalog {
    /// Device order is NOT stable between runs. Store and match by uniqueID or name, never by index.
    public static func devices() -> [AVCaptureDevice] {
        #if os(macOS)
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        #else
        // iPhone: each back lens on its own (main, ultra wide, telephoto), so formats and rates are per lens.
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera]
        #endif
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    }

    /// Matches a case-insensitive piece of the name or unique id.
    public static func find(_ key: String, in devices: [AVCaptureDevice] = devices()) throws -> AVCaptureDevice {
        let needle = key.lowercased()
        let matches = devices.filter {
            $0.localizedName.lowercased().contains(needle) || $0.uniqueID.lowercased().contains(needle)
        }
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty { throw GrooveError.noDevice(key) }
        throw GrooveError.ambiguousDevice(key, matches.map { $0.localizedName })
    }

    /// The format with this size that supports the rate, preferring 420v (what the tested runs used).
    public static func format(on device: AVCaptureDevice, width: Int, height: Int, fps: Double) -> AVCaptureDevice.Format? {
        let fits = device.formats.filter { f in
            let info = FormatInfo(f)
            return info.width == width && info.height == height && supports(f, fps: fps)
        }
        return fits.first { FormatInfo($0).pixelFormat == "420v" } ?? fits.first
    }

    public static func supports(_ format: AVCaptureDevice.Format, fps: Double) -> Bool {
        format.videoSupportedFrameRateRanges.contains { fps >= $0.minFrameRate - 0.001 && fps <= $0.maxFrameRate + 0.001 }
    }

    public static func ensureAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}
