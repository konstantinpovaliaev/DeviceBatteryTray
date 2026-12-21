import Foundation
import MacSources

/// `--self-test`: used by CI on every runner. Reads each source once (controllers included), prints the
/// redacted records, and exits 0 if nothing crashed. It asks for no permission and writes no file or setting.
@MainActor
enum SourceReader {
    static func readAll(includeControllers: Bool) -> [SourceRecord] {
        var records = AccessoryPowerSource.read() + RegistrySource.read() + AudioConnectionSource.read()
        if includeControllers { records += ControllerSource.read() }
        return records
    }
}

@MainActor
enum SelfTest {
    static func run() -> Int32 {
        let redactor = Redactor(salt: Data(repeating: 0, count: 16))
        let records = SourceReader.readAll(includeControllers: true)
        print("\(Variant.name) \(Variant.version) build \(Variant.buildTag), generation \(Variant.generation)")
        print("bundle \(Variant.bundleID), sandbox \(Variant.isSandboxed ? "yes" : "no")")
        print("macOS \(Variant.macOSVersion), \(Variant.model), \(Variant.architecture)")
        for kind in SourceKind.allCases {
            print("\(kind.rawValue): \(records.filter { $0.source == kind }.count) records")
        }
        for record in records.map(redactor.redact) {
            let properties = record.properties.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            print("  \(record.source) \(record.key): " + properties.joined(separator: "; "))
        }
        print("self-test passed")
        return 0
    }
}
