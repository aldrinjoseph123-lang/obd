import Foundation

/// Fixed-size inline 64-byte payload buffer (zero heap allocation on the hot BLE I/O path).
struct InlinePayload64: Sendable, Equatable {
    var storage: (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )

    static func == (lhs: InlinePayload64, rhs: InlinePayload64) -> Bool {
        withUnsafeBytes(of: lhs.storage) { lBuf in
            withUnsafeBytes(of: rhs.storage) { rBuf in
                lBuf.elementsEqual(rBuf)
            }
        }
    }
}

/// Self-describing schema-on-read raw frame layout (`monotonicNs`, `wallClockOffsetMs`, `protocolId`, `direction`, `commandId`, `payloadLen`, `payload[64]`).
struct RawOBDFrame: Sendable, Equatable {
    var monotonicNs: UInt64 = 0
    var wallClockOffsetMs: Int64 = 0
    var protocolId: UInt8 = 0
    var direction: TransportDirection = .incomingNotify
    var commandId: UInt32 = 0
    var payloadLen: UInt8 = 0
    var payload = InlinePayload64()

    init() {}

    init(
        monotonicNs: UInt64 = DispatchTime.now().uptimeNanoseconds,
        wallClockOffsetMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0),
        protocolId: UInt8 = 6,
        direction: TransportDirection,
        commandId: UInt32 = 0,
        data: Data
    ) {
        self.monotonicNs = monotonicNs
        self.wallClockOffsetMs = wallClockOffsetMs
        self.protocolId = protocolId
        self.direction = direction
        self.commandId = commandId
        let copyCount = min(data.count, 64)
        self.payloadLen = UInt8(copyCount)
        if copyCount > 0 {
            withUnsafeMutableBytes(of: &self.payload.storage) { dst in
                data.copyBytes(to: dst.bindMemory(to: UInt8.self).baseAddress!, count: copyCount)
            }
        }
    }

    func extractData() -> Data {
        let len = Int(min(payloadLen, 64))
        guard len > 0 else { return Data() }
        return withUnsafeBytes(of: payload.storage) { raw in
            Data(bytes: raw.baseAddress!, count: len)
        }
    }
}

/// Pre-allocated lock-free Single-Producer Single-Consumer (SPSC) ring buffer using C11 acquire/release atomics.
/// Producer exclusively writes `writeIdx`; Consumer exclusively writes `readIdx`.
/// Per-slot generation counters guarantee tear-free reads even when `overwriteOldest` laps a slow consumer.
final class SPSCRingBuffer<Element>: @unchecked Sendable {
    let capacity: Int
    private let mask: UInt64
    private let storage: UnsafeMutableBufferPointer<Element>
    private let slotSeq: UnsafeMutableBufferPointer<PulseAtomicUInt64>

    private let writeIdxPtr: UnsafeMutablePointer<PulseAtomicUInt64>
    private let readIdxPtr: UnsafeMutablePointer<PulseAtomicUInt64>
    private let droppedCountPtr: UnsafeMutablePointer<PulseAtomicUInt64>

    init(capacityPowerOfTwo: Int = 4096, defaultValue: Element) {
        precondition(capacityPowerOfTwo >= 2 && (capacityPowerOfTwo & (capacityPowerOfTwo - 1)) == 0, "Capacity must be power of two")
        self.capacity = capacityPowerOfTwo
        self.mask = UInt64(capacityPowerOfTwo - 1)
        self.storage = UnsafeMutableBufferPointer<Element>.allocate(capacity: capacityPowerOfTwo)
        self.storage.initialize(repeating: defaultValue)

        self.slotSeq = UnsafeMutableBufferPointer<PulseAtomicUInt64>.allocate(capacity: capacityPowerOfTwo)
        for i in 0..<capacityPowerOfTwo {
            pulse_atomic_init_u64(slotSeq.baseAddress!.advanced(by: i), 0)
        }

        self.writeIdxPtr = UnsafeMutablePointer<PulseAtomicUInt64>.allocate(capacity: 1)
        self.readIdxPtr = UnsafeMutablePointer<PulseAtomicUInt64>.allocate(capacity: 1)
        self.droppedCountPtr = UnsafeMutablePointer<PulseAtomicUInt64>.allocate(capacity: 1)
        pulse_atomic_init_u64(writeIdxPtr, 0)
        pulse_atomic_init_u64(readIdxPtr, 0)
        pulse_atomic_init_u64(droppedCountPtr, 0)
    }

    deinit {
        storage.deinitialize()
        storage.deallocate()
        slotSeq.deallocate()
        writeIdxPtr.deallocate()
        readIdxPtr.deallocate()
        droppedCountPtr.deallocate()
    }

    var overwrittenCount: UInt64 {
        pulse_atomic_load_acquire_u64(droppedCountPtr)
    }

    var availableToRead: Int {
        let w = pulse_atomic_load_acquire_u64(writeIdxPtr)
        let r = pulse_atomic_load_acquire_u64(readIdxPtr)
        return w >= r ? Int(min(UInt64(capacity), w - r)) : 0
    }

    /// Producer-only push.
    @discardableResult
    func push(_ element: Element, overwriteOldest: Bool = true) -> Bool {
        let w = pulse_atomic_load_relaxed_u64(writeIdxPtr)
        let r = pulse_atomic_load_acquire_u64(readIdxPtr)

        if w &- r >= UInt64(capacity) {
            let drops = pulse_atomic_load_relaxed_u64(droppedCountPtr)
            pulse_atomic_store_release_u64(droppedCountPtr, drops &+ 1)
            if !overwriteOldest {
                return false
            }
        }

        let slot = Int(w & mask)
        let seqPtr = slotSeq.baseAddress!.advanced(by: slot)
        let gen = (w &+ 1) &* 2 // even committed generation, odd while writing
        pulse_atomic_store_release_u64(seqPtr, gen &- 1)
        storage[slot] = element
        pulse_atomic_store_release_u64(seqPtr, gen)
        pulse_atomic_store_release_u64(writeIdxPtr, w &+ 1)
        return true
    }

    /// Consumer-only pop.
    func pop() -> Element? {
        var r = pulse_atomic_load_relaxed_u64(readIdxPtr)
        while true {
            let w = pulse_atomic_load_acquire_u64(writeIdxPtr)
            guard r < w else { return nil }

            if w &- r > UInt64(capacity) {
                r = w &- UInt64(capacity)
            }

            let slot = Int(r & mask)
            let seqPtr = slotSeq.baseAddress!.advanced(by: slot)
            let seqBefore = pulse_atomic_load_acquire_u64(seqPtr)
            if (seqBefore & 1) == 1 || seqBefore == 0 {
                // Producer is actively overwriting this slot; advance past overwritten window
                r &+= 1
                continue
            }

            let item = storage[slot]
            let seqAfter = pulse_atomic_load_acquire_u64(seqPtr)
            if seqBefore != seqAfter {
                // Slot was overwritten mid-read; retry from newest valid window
                r &+= 1
                continue
            }

            pulse_atomic_store_release_u64(readIdxPtr, r &+ 1)
            return item
        }
    }

    func drainBatch(maxCount: Int = 256) -> [Element] {
        var out: [Element] = []
        out.reserveCapacity(min(maxCount, availableToRead))
        while out.count < maxCount, let item = pop() {
            out.append(item)
        }
        return out
    }
}

/// Lock-free double-buffered snapshot container for decoupled VSync / UI reads.
final class AtomicDoubleBuffer<T>: @unchecked Sendable {
    private var slots: [T]
    private let activeIdxPtr: UnsafeMutablePointer<PulseAtomicUInt64>

    init(initial: T) {
        self.slots = [initial, initial]
        self.activeIdxPtr = UnsafeMutablePointer<PulseAtomicUInt64>.allocate(capacity: 1)
        pulse_atomic_init_u64(activeIdxPtr, 0)
    }

    deinit {
        activeIdxPtr.deallocate()
    }

    func writeAndSwap(_ value: T) {
        let current = Int(pulse_atomic_load_relaxed_u64(activeIdxPtr))
        let back = 1 - current
        slots[back] = value
        pulse_atomic_store_release_u64(activeIdxPtr, UInt64(back))
    }

    func readLatest() -> T {
        let current = Int(pulse_atomic_load_acquire_u64(activeIdxPtr))
        return slots[current]
    }
}
