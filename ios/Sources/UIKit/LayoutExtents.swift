#if os(WASI)
import Foundation

/// A layout can locate visible items without storing a frame for every estimated item.
struct LayoutExtents {
    let count: Int
    private let estimate: CGFloat
    private let slots: [Int]
    private let offsets: [CGFloat]

    init(count: Int, estimate: CGFloat, measured: [Int: CGFloat]) {
        self.count = count
        self.estimate = estimate
        slots = measured.keys.sorted()
        var offsets: [CGFloat] = [0]
        for slot in slots {
            offsets.append((offsets.last ?? 0) + (measured[slot] ?? estimate) - estimate)
        }
        self.offsets = offsets
    }

    func offset(at slot: Int) -> CGFloat {
        let measured = partitionPoint(slots.count) { slots[$0] >= slot }
        return CGFloat(slot) * estimate + offsets[measured]
    }

    func intersecting(from start: CGFloat, to end: CGFloat) -> Range<Int> {
        let first = partitionPoint(count) { offset(at: $0 + 1) > start }
        let last = partitionPoint(count) { offset(at: $0) >= end }
        return first..<max(first, last)
    }

    private func partitionPoint(_ count: Int, condition: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = low + (high - low) / 2
            if condition(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

#endif
