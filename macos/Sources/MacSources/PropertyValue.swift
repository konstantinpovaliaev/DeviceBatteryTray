import CoreFoundation
import Foundation

/// A property read from IOKit, CoreAudio or GameController, converted to a plain Swift value so that the
/// rest of the code never handles Core Foundation objects.
public enum PropertyValue: Equatable, Sendable {
    case string(String)
    case integer(Int64)
    case double(Double)
    case bool(Bool)
    /// Raw bytes are never kept: only their length.
    case data(byteCount: Int)
    case array([PropertyValue])
    case dictionary([String: PropertyValue])
    /// A type this code does not convert; only its type name is kept.
    case other(typeName: String)

    /// Converts a value bridged from Core Foundation (`CFString`, `CFNumber`, `CFBoolean`, `CFData`,
    /// `CFArray`, `CFDictionary`).
    public init(_ value: Any) {
        let object = value as AnyObject
        let typeID = CFGetTypeID(object)
        if typeID == CFBooleanGetTypeID() {
            self = .bool(CFBooleanGetValue((object as! CFBoolean)))
        } else if typeID == CFNumberGetTypeID() {
            let number = object as! NSNumber
            if CFNumberIsFloatType((object as! CFNumber)) {
                self = .double(number.doubleValue)
            } else {
                self = .integer(number.int64Value)
            }
        } else if typeID == CFStringGetTypeID() {
            self = .string(object as! String)
        } else if typeID == CFDataGetTypeID() {
            self = .data(byteCount: CFDataGetLength((object as! CFData)))
        } else if typeID == CFArrayGetTypeID() {
            self = .array((object as! [Any]).map(PropertyValue.init))
        } else if typeID == CFDictionaryGetTypeID() {
            self = .dictionary(PropertyValue.dictionary(from: object as! [AnyHashable: Any]))
        } else {
            let typeName: String = CFCopyTypeIDDescription(typeID) as String
            self = .other(typeName: typeName)
        }
    }

    /// Converts a bridged dictionary; non-string keys are skipped.
    public static func dictionary(from dictionary: [AnyHashable: Any]) -> [String: PropertyValue] {
        var result: [String: PropertyValue] = [:]
        for (key, value) in dictionary {
            guard let key = key as? String else { continue }
            result[key] = PropertyValue(value)
        }
        return result
    }

    public var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case let .integer(value): return Int(exactly: value)
        case let .double(value): return value.isFinite ? Int(value.rounded()) : nil
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case let .bool(value): return value
        case let .integer(value): return value != 0
        default: return nil
        }
    }
}

/// Which reader produced a record.
public enum SourceKind: String, Sendable, CaseIterable {
    case accessoryPowerSource = "accessory-power-source"
    case registry = "registry"
    case audio = "audio"
    case controller = "controller"
}

/// One entry read from one source.
public struct SourceRecord: Equatable, Sendable {
    public let source: SourceKind
    /// Identifies the entry while the process runs; may contain identifiers, so never logged as is.
    public let key: String
    public let properties: [String: PropertyValue]

    public init(source: SourceKind, key: String, properties: [String: PropertyValue]) {
        self.source = source
        self.key = key
        self.properties = properties
    }

    public subscript(name: String) -> PropertyValue? { properties[name] }
}
