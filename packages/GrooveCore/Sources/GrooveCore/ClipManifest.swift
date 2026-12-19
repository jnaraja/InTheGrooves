// Appends one row per recorded clip to data/manifest.csv.
// Columns are fixed by the manifest header: clip_id,date,camera,resolution,fps,mounting,lighting,ball,scene,set,sha256,notes
import Foundation

public struct ManifestRow {
    public var clipID: String
    public var date: String
    public var camera: String
    public var resolution: String
    public var fps: String
    public var mounting: String
    public var lighting: String
    public var ball: String
    public var scene: String
    /// "dev" (used to build and tune algorithms) or "validation" (held back to check them). Never mix.
    public var set: String
    public var sha256: String
    public var notes: String

    public init(clipID: String, date: String, camera: String, resolution: String, fps: String, mounting: String,
                lighting: String, ball: String, scene: String, set: String, sha256: String, notes: String) {
        self.clipID = clipID; self.date = date; self.camera = camera; self.resolution = resolution; self.fps = fps
        self.mounting = mounting; self.lighting = lighting; self.ball = ball; self.scene = scene; self.set = set
        self.sha256 = sha256; self.notes = notes
    }

    public var csvLine: String {
        [clipID, date, camera, resolution, fps, mounting, lighting, ball, scene, set, sha256, notes]
            .map(ClipManifest.escape).joined(separator: ",")
    }
}

public enum ClipManifest {
    public static let header = "clip_id,date,camera,resolution,fps,mounting,lighting,ball,scene,set,sha256,notes"

    public static func escape(_ field: String) -> String {
        let clean = field.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        if clean.contains(",") || clean.contains("\"") {
            return "\"" + clean.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return clean
    }

    /// Refuses to write if the file's header is not the expected one, so a changed manifest is never corrupted.
    public static func append(_ row: ManifestRow, to url: URL) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        guard text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) == header else {
            throw GrooveError.recordingFailed("manifest header differs from the expected columns; row not written")
        }
        let prefix = text.hasSuffix("\n") ? "" : "\n"
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((prefix + row.csvLine + "\n").utf8))
    }

    /// Walks up from `start` to the folder holding data/manifest.csv (the repo root).
    public static func findRepoRoot(from start: URL) -> URL? {
        var dir = start.standardizedFileURL
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("data/manifest.csv").path) { return dir }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        return nil
    }
}
