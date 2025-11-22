import Foundation

extension Array {
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let sourceItems = source.compactMap { self.indices.contains($0) ? self[$0] : nil }

        for offset in source.reversed() {
            if self.indices.contains(offset) {
                self.remove(at: offset)
            }
        }

        let actualDestination = destination > source.first ?? 0 ? destination - source.count : destination
        let insertIndex = Swift.max(0, Swift.min(actualDestination, self.count))

        for (index, item) in sourceItems.enumerated() {
            let insertAt = insertIndex + index
            if insertAt <= self.count {
                self.insert(item, at: insertAt)
            }
        }
    }

    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [Array(self)] }
        return stride(from: 0, to: count, by: size).map { start in
            let end = Swift.min(start + size, count)
            return Array(self[start..<end])
        }
    }
}
