// Smooths accessory power sources between reads.
//
// The hardware check (2026-12-21, AirPods on a MacBook Pro M1) showed that macOS keeps re-adding the entries
// of AirPods while they sit in the case: every few seconds the buds switch between "Left" + "Right" and one
// "Combined" entry, each time under a new power-source id, and single parts (one bud, the case) drop out for a
// read or two. Shown as is, the menu and the icon would flicker. The stabilizer keeps each part that was seen
// within the grace period, and per device shows the buds either as Left + Right or as Combined, never both,
// preferring Left + Right so that the representation does not switch back and forth.

public struct AccessoryStabilizer: Sendable {
    /// How long a part that is no longer reported is still shown, in seconds.
    public static let defaultGrace: Double = 300
    /// How long the buds are still shown as Left and Right after the last read of either, in seconds.
    public static let defaultBudWindow: Double = 120

    public let grace: Double
    public let budWindow: Double

    private struct Seen: Sendable {
        var part: AccessoryPart
        var time: Double
    }

    /// Last reading of each part kind, per device key (see `AccessoryGrouping.deviceKey`).
    private var seen: [String: [PartKind: Seen]] = [:]
    /// Device keys in order of first appearance, so that the output order is stable.
    private var order: [String] = []

    public init(grace: Double = AccessoryStabilizer.defaultGrace,
                budWindow: Double = AccessoryStabilizer.defaultBudWindow) {
        self.grace = max(grace, 0)
        self.budWindow = min(max(budWindow, 0), self.grace)
    }

    /// Takes the parts read at `now` (seconds on any monotonic clock) and returns the parts to show.
    public mutating func stabilize(_ parts: [AccessoryPart], at now: Double) -> [AccessoryPart] {
        for part in parts {
            let key = AccessoryGrouping.deviceKey(of: part)
            if seen[key] == nil && !order.contains(key) { order.append(key) }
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
            result += select(kinds, now: now)
        }
        return result
    }

    /// The earliest time after `now` at which the output changes without a new read (a kept part expires or
    /// the buds switch to Combined), so that the caller can read again then.
    public func nextChange(after now: Double) -> Double? {
        var times = seen.values.flatMap { $0.values.map { $0.time + grace } }
        for kinds in seen.values {
            if let lastBud = [kinds[.left]?.time, kinds[.right]?.time].compactMap({ $0 }).max() {
                times.append(lastBud + budWindow)
            }
        }
        return times.filter { $0 > now }.min()
    }

    /// One device: the case and single parts as kept, the buds in one representation. Left and Right win
    /// while either bud was seen within `budWindow`, because macOS reports AirPods in the case as Left + Right
    /// and as Combined in turn, every few seconds; Combined is shown only when no bud was seen for that long.
    private func select(_ kinds: [PartKind: Seen], now: Double) -> [AccessoryPart] {
        let lastBud = [kinds[.left]?.time, kinds[.right]?.time].compactMap { $0 }.max()
        let useSeparateBuds: Bool
        if let lastBud, now - lastBud <= budWindow {
            useSeparateBuds = true
        } else if let combined = kinds[.combined]?.time {
            useSeparateBuds = lastBud.map { $0 > combined } ?? false
        } else {
            useSeparateBuds = true
        }
        let wanted: [PartKind] = useSeparateBuds ? [.left, .right, .caseUnit, .single]
                                                 : [.combined, .caseUnit, .single]
        return wanted.compactMap { kinds[$0]?.part }
    }
}
