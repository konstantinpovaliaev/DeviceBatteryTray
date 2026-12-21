import Foundation

/// One line of the recording: a snapshot of every source, or a note (a test result, an answer).
struct RecordedEvent: Codable {
    let time: Date
    let kind: String // "snapshot" or "note"
    var triggers: [String]?
    var records: [RedactedRecord]?
    var text: String?
}

/// Stores snapshots that differ from the previous one, as JSON lines in the app's own Application Support
/// folder (inside the container for the sandboxed copy). The file is capped at 1 MB; after that only the
/// counters in `Stats` keep growing.
final class Recorder {
    static let capBytes = 1_000_000
    private static let capNoteKey = "RecorderCapReached"

    let fileURL: URL
    private(set) var lastRecords: [RedactedRecord]?
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent(Variant.bundleID, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("recording.jsonl")
        lastRecords = readEvents().last { $0.kind == "snapshot" }?.records
    }

    /// True if the recording file exists and can be read (checked after the update test).
    var isReadable: Bool { FileManager.default.isReadableFile(atPath: fileURL.path) }

    /// Stores the snapshot if it differs from the last stored one. Returns true if it was stored.
    @discardableResult
    func recordSnapshot(_ records: [RedactedRecord], triggers: [String], at time: Date = Date()) -> Bool {
        let sorted = records.sorted { ($0.source, $0.key) < ($1.source, $1.key) }
        guard sorted != lastRecords else { return false }
        lastRecords = sorted
        return append(RecordedEvent(time: time, kind: "snapshot", triggers: triggers, records: sorted))
    }

    @discardableResult
    func note(_ text: String, at time: Date = Date()) -> Bool {
        append(RecordedEvent(time: time, kind: "note", text: text))
    }

    func readEvents() -> [RecordedEvent] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { line in
            try? decoder.decode(RecordedEvent.self, from: Data(line))
        }
    }

    var sizeBytes: Int {
        ((try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// Deletes the recording ("Finish test").
    func delete() {
        try? FileManager.default.removeItem(at: fileURL)
        UserDefaults.standard.removeObject(forKey: Self.capNoteKey)
        lastRecords = nil
    }

    private func append(_ event: RecordedEvent) -> Bool {
        guard var line = try? encoder.encode(event) else { return false }
        line.append(UInt8(ascii: "\n"))
        if sizeBytes + line.count > Self.capBytes {
            guard !UserDefaults.standard.bool(forKey: Self.capNoteKey) else { return false }
            UserDefaults.standard.set(true, forKey: Self.capNoteKey)
            guard var capLine = try? encoder.encode(RecordedEvent(
                time: Date(), kind: "note", text: "Recording reached 1 MB; later snapshots are counted only."))
            else { return false }
            capLine.append(UInt8(ascii: "\n"))
            return write(capLine)
        }
        return write(line)
    }

    private func write(_ data: Data) -> Bool {
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            return FileManager.default.createFile(atPath: fileURL.path, contents: data)
        }
        guard let handle = try? FileHandle(forWritingTo: fileURL) else { return false }
        defer { try? handle.close() }
        do {
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }
}
