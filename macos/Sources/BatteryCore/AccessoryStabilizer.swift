// Smooths accessory power sources between reads.
//
// The hardware check (2026-12-21, AirPods on a MacBook Pro M1) showed that macOS keeps re-adding the entries
// of AirPods while they sit in the case: every few seconds the buds switch between "Left" + "Right" and one
// "Combined" entry, each time under a new power-source id, and single parts (one bud, the case) drop out for a
// read or two. Shown as is, the menu and the icon would flicker. The stabilizer keeps each part that was seen
// within the grace period, and per device shows the buds either as Left + Right or as Combined, never both.

public struct AccessoryStabilizer: Sendable {
    /// How long a part that is no longer reported is still shown, in seconds.
    public static let defaultGrace: Double = 300

    public let grace: Double

    private struct Seen: Sendable {
        var part: AccessoryPart
        var time: Double
    }

    /// Last reading of each part kind, per device key (see `AccessoryGrouping.deviceKey`).
    private var seen: [String: [PartKind: Seen]] = [:]
    /// Device keys in order of first appearance, so that the output order is stable.
    private var order: [String] = []

    public init(grace: Double = AccessoryStabilizer.defaultGrace) {
        self.grace = max(grace, 0)
    }

    /// Takes the parts read at `now` (seconds on any monotonic clock) and returns the parts to show.
    public mutating func stabilize(_ parts: [AccessoryPart], at now: Double) -> [AccessoryPart] {
        var fresh: [String: [PartKind: AccessoryPart]] = [:]
        for part in parts {
            let key = AccessoryGrouping.deviceKey(of: part)
            if seen[key] == nil && !order.contains(key) { order.append(key) }
            if fresh[key]?[part.part] == nil { fresh[key, default: [:]][part.part] = part }
            seen[key, default: [:]][part.part] = Seen(part: part, time: now)
        }
        for (key, kinds) in seen {
            let kept = kinds.filter { now - $0.value.time <= grace }
            seen[key] = kept.isEmpty ? nil : kept
        }
        order.removeAll { seen[$0] == nil }

        var result: [AccessoryPart] = []
        for key in order {
            guard let kinds = seen[key] else { continue }
            result += Self.select(kinds, fresh: fresh[key] ?? [:])
        }
        return result
    }

    /// The earliest time at which a kept part expires, so that the caller can read again then.
    public var nextExpiry: Double? {
        seen.values.flatMap { $0.values.map { $0.time + grace } }.min()
    }

    /// One device: the case and single parts as kept, the buds in one representation. The representation is
    /// the one read now; if neither was read now, the one read last.
    private static func select(_ kinds: [PartKind: Seen], fresh: [PartKind: AccessoryPart]) -> [AccessoryPart] {
        let useSeparateBuds: Bool
        if fresh[.left] != nil || fresh[.right] != nil {
            useSeparateBuds = true
        } else if fresh[.combined] != nil {
            useSeparateBuds = false
        } else {
            let separate = [kinds[.left]?.time, kinds[.right]?.time].compactMap { $0 }.max()
            let combined = kinds[.combined]?.time
            switch (separate, combined) {
            case let (separate?, combined?): useSeparateBuds = separate >= combined
            case (_?, nil): useSeparateBuds = true
            default: useSeparateBuds = false
            }
        }
        let wanted: [PartKind] = useSeparateBuds ? [.left, .right, .caseUnit, .single]
                                                 : [.combined, .caseUnit, .single]
        return wanted.compactMap { kinds[$0]?.part }
    }
}
