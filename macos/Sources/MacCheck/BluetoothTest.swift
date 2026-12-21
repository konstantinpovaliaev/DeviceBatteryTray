import CoreBluetooth
import Foundation

/// The 10-second listening test for the AirPods advertisement fallback (only in the copy without the
/// sandbox, only after the tester allowed it). Records the shape of Apple "proximity pairing" adverts
/// (manufacturer 0x004C, type 0x07): length, the plaintext bytes that carry levels and the left-bud bit, and
/// whether macOS gives the peripheral a name. Peripherals become salted tags. Nothing is connected or read.
final class BluetoothTest: NSObject, CBCentralManagerDelegate {
    static let duration: TimeInterval = 10
    static let maxDevices = 20

    private var central: CBCentralManager?
    private var seen: [String: String] = [:] // peripheral tag -> summary
    private let redactor: Redactor
    private let ownNameTags: Set<String>
    private var completion: ((String) -> Void)?

    /// - Parameter ownNameTags: name tags of the accessories in the accessory power sources, to tell the
    ///   tester's own AirPods from strangers'.
    init(redactor: Redactor, ownNameTags: Set<String>) {
        self.redactor = redactor
        self.ownNameTags = ownNameTags
    }

    func run(completion: @escaping (String) -> Void) {
        self.completion = completion
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { [weak self] in self?.finish() }
        case .unauthorized:
            finish(with: "Bluetooth permission refused")
        case .poweredOff:
            finish(with: "Bluetooth is off")
        case .unsupported:
            finish(with: "Bluetooth LE unsupported")
        default:
            break // .unknown and .resetting are followed by another update
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              data.count >= 4, data[data.startIndex] == 0x4C, data[data.startIndex + 1] == 0x00,
              data[data.startIndex + 2] == 0x07
        else { return }
        let tag = redactor.tag(peripheral.identifier.uuidString)
        guard seen[tag] != nil || seen.count < Self.maxDevices else { return }
        let bytes = [UInt8](data)
        let plaintext = bytes.prefix(11).map { String(format: "%02x", $0) }.joined(separator: " ")
        let tail = bytes.count > 18 ? bytes[16...18].map { String(format: "%02x", $0) }.joined(separator: " ") : "-"
        let name = peripheral.name
        let own = name.map { ownNameTags.contains(redactor.tag($0)) } ?? false
        seen[tag] = "\(tag) len=\(bytes.count) head=[\(plaintext)] bytes16-18=[\(tail)] rssi=\(RSSI) "
            + "name=\(name == nil ? "no" : "yes") own=\(own ? "yes" : "no")"
    }

    private func finish(with problem: String? = nil) {
        guard let completion else { return }
        self.completion = nil
        central?.stopScan()
        central = nil
        if let problem {
            completion(problem)
        } else {
            completion("\(seen.count) Apple proximity adverts: " + seen.values.sorted().joined(separator: " | "))
        }
    }
}
