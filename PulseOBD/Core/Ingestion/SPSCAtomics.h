#ifndef SPSCAtomics_h
#define SPSCAtomics_h

#include <stdint.h>
#include <stdatomic.h>

typedef struct {
    _Atomic uint64_t value;
} PulseAtomicUInt64;

static inline void pulse_atomic_init_u64(PulseAtomicUInt64 *obj, uint64_t val) {
    atomic_init(&obj->value, val);
}

static inline uint64_t pulse_atomic_load_acquire_u64(const PulseAtomicUInt64 *obj) {
    return atomic_load_explicit(&obj->value, memory_order_acquire);
}

static inline void pulse_atomic_store_release_u64(PulseAtomicUInt64 *obj, uint64_t val) {
    atomic_store_explicit(&obj->value, val, memory_order_release);
}

static inline uint64_t pulse_atomic_load_relaxed_u64(const PulseAtomicUInt64 *obj) {
    return atomic_load_explicit(&obj->value, memory_order_relaxed);
}

#endif
