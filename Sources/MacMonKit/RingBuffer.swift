/// The last `capacity` values, oldest first (S-015, the menu bar CPU graph).
/// Storage is allocated once in `init`; `append` never allocates.
public struct RingBuffer: Sendable {
    public let capacity: Int
    public private(set) var count = 0
    private var storage: [Double]
    private var next = 0

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage = Array(repeating: 0, count: capacity)
    }

    public mutating func append(_ value: Double) {
        storage[next] = value
        next = (next + 1) % capacity
        count = min(count + 1, capacity)
    }

    /// The value at `index`, 0 being the oldest kept.
    public subscript(index: Int) -> Double {
        precondition(index >= 0 && index < count)
        return storage[(next - count + index + capacity) % capacity]
    }

    public var values: [Double] { (0..<count).map { self[$0] } }

    /// The address of the storage, so tests can check `append` never reallocates.
    var storageAddress: UnsafeRawPointer? {
        storage.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) }
    }
}
