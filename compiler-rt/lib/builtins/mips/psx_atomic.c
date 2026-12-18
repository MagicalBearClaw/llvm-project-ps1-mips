//===-- psx_atomic.c - Atomic libcalls for the PlayStation ----------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// The PlayStation CPU (R3000A, MIPS I) has no LL/SC, so the compiler turns
// atomic read-modify-write operations into calls (MIC-23):
//
// * __sync_*_N for 1, 2 and 4 bytes (clang, and GCC's __sync builtins);
// * __atomic_*_N, mostly for 8 bytes (clang), and for every size from GCC's
//   __atomic builtins;
// * __atomic_load/store/exchange/compare_exchange for other sizes.
//
// The PS1 has one CPU, and the only code that can run between two
// instructions of a program is an interrupt handler. Each function here does
// its operation with interrupts masked: save SR, clear IEc (bit 0), do the
// plain loads and stores, then restore SR. Restoring the saved SR rather than
// setting IEc keeps interrupts off when the caller had them off (in a handler
// or a critical section of its own).
//
// The memory order argument is ignored: masking interrupts orders everything,
// and the R3000A has no data cache and executes memory accesses in program
// order, so no barrier instruction is needed (and MIPS I has none).
//
//===----------------------------------------------------------------------===//

#if defined(__mips__) && defined(__psx__)

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Mask interrupts and return the previous SR.
//
// * mfc0 has a load delay: its result is not readable by the next
//   instruction (hazards.md H6).
// * A write to SR takes effect two instructions later (H7), so an interrupt
//   can still be taken in the two slots after the mtc0. They are nops, and the
//   first memory access of the operation comes after them.
static inline uint32_t irq_save(void) {
  uint32_t sr, masked;
  __asm__ volatile(".set push\n\t"
                   ".set noreorder\n\t"
                   "mfc0 %0, $12\n\t"
                   "nop\n\t"
                   "and %1, %0, %2\n\t"
                   "mtc0 %1, $12\n\t"
                   "nop\n\t"
                   "nop\n\t"
                   ".set pop"
                   : "=&r"(sr), "=&r"(masked)
                   : "r"(~UINT32_C(1))
                   : "memory");
  return sr;
}

// Restore SR. The operation's last store is before the mtc0, so it completes
// with interrupts still masked; when IEc goes back to 1 a pending interrupt
// is taken at the latest two instructions later.
static inline void irq_restore(uint32_t sr) {
  __asm__ volatile("mtc0 %0, $12" : : "r"(sr) : "memory");
}

#define PRAGMA(x) _Pragma(#x)
// clang and GCC know the __sync_* names as builtins with generic types and
// refuse definitions of them, so define a local name and rename the symbol.
#define EXTNAME(local, name) PRAGMA(redefine_extname local name)

// __sync_*: full barriers. ------------------------------------------------

#define SYNC_FETCH_OP(n, type, name, expr)                                     \
  EXTNAME(psx_sync_fetch_and_##name##_##n, __sync_fetch_and_##name##_##n)      \
  type psx_sync_fetch_and_##name##_##n(volatile type *p, type v) {             \
    uint32_t sr = irq_save();                                                  \
    type old = *p;                                                             \
    *p = (expr);                                                               \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }                                                                            \
  EXTNAME(psx_sync_##name##_and_fetch_##n, __sync_##name##_and_fetch_##n)      \
  type psx_sync_##name##_and_fetch_##n(volatile type *p, type v) {             \
    uint32_t sr = irq_save();                                                  \
    type old = *p;                                                             \
    type new_ = (expr);                                                        \
    *p = new_;                                                                 \
    irq_restore(sr);                                                           \
    return new_;                                                               \
  }

// min/max have no GCC __sync builtin; LLVM calls these names.
#define SYNC_FETCH_MINMAX(n, type, stype, name, cmp)                           \
  EXTNAME(psx_sync_fetch_and_##name##_##n, __sync_fetch_and_##name##_##n)      \
  type psx_sync_fetch_and_##name##_##n(volatile type *p, type v) {             \
    uint32_t sr = irq_save();                                                  \
    type old = *p;                                                             \
    if (!((stype)old cmp (stype)v))                                            \
      *p = v;                                                                  \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }

#define SYNC_ALL(n, type, stype)                                               \
  SYNC_FETCH_OP(n, type, add, old + v)                                         \
  SYNC_FETCH_OP(n, type, sub, old - v)                                         \
  SYNC_FETCH_OP(n, type, and, old & v)                                         \
  SYNC_FETCH_OP(n, type, or, old | v)                                          \
  SYNC_FETCH_OP(n, type, xor, old ^ v)                                         \
  SYNC_FETCH_OP(n, type, nand, ~(old & v))                                     \
  SYNC_FETCH_MINMAX(n, type, stype, min, <=)                                   \
  SYNC_FETCH_MINMAX(n, type, stype, max, >=)                                   \
  SYNC_FETCH_MINMAX(n, type, type, umin, <=)                                   \
  SYNC_FETCH_MINMAX(n, type, type, umax, >=)                                   \
                                                                               \
  EXTNAME(psx_sync_val_compare_and_swap_##n,                                   \
          __sync_val_compare_and_swap_##n)                                     \
  type psx_sync_val_compare_and_swap_##n(volatile type *p, type expected,      \
                                         type desired) {                       \
    uint32_t sr = irq_save();                                                  \
    type old = *p;                                                             \
    if (old == expected)                                                       \
      *p = desired;                                                            \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }                                                                            \
                                                                               \
  EXTNAME(psx_sync_bool_compare_and_swap_##n,                                  \
          __sync_bool_compare_and_swap_##n)                                    \
  bool psx_sync_bool_compare_and_swap_##n(volatile type *p, type expected,     \
                                          type desired) {                      \
    uint32_t sr = irq_save();                                                  \
    bool swapped = *p == expected;                                             \
    if (swapped)                                                               \
      *p = desired;                                                            \
    irq_restore(sr);                                                           \
    return swapped;                                                            \
  }                                                                            \
                                                                               \
  EXTNAME(psx_sync_lock_test_and_set_##n, __sync_lock_test_and_set_##n)        \
  type psx_sync_lock_test_and_set_##n(volatile type *p, type v) {              \
    uint32_t sr = irq_save();                                                  \
    type old = *p;                                                             \
    *p = v;                                                                    \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }                                                                            \
                                                                               \
  EXTNAME(psx_sync_lock_release_##n, __sync_lock_release_##n)                  \
  void psx_sync_lock_release_##n(volatile type *p) {                           \
    uint32_t sr = irq_save();                                                  \
    *p = 0;                                                                    \
    irq_restore(sr);                                                           \
  }

SYNC_ALL(1, uint8_t, int8_t)
SYNC_ALL(2, uint16_t, int16_t)
SYNC_ALL(4, uint32_t, int32_t)
SYNC_ALL(8, uint64_t, int64_t)

EXTNAME(psx_sync_synchronize, __sync_synchronize)
void psx_sync_synchronize(void) { __asm__ volatile("" : : : "memory"); }

// __atomic_*_N: the libatomic ABI. ---------------------------------------

#define ATOMIC_FETCH_OP(n, type, name, expr)                                   \
  type __atomic_fetch_##name##_##n(volatile void *p, type v, int order) {      \
    (void)order;                                                               \
    volatile type *q = (volatile type *)p;                                     \
    uint32_t sr = irq_save();                                                  \
    type old = *q;                                                             \
    *q = (expr);                                                               \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }                                                                            \
  type __atomic_##name##_fetch_##n(volatile void *p, type v, int order) {      \
    (void)order;                                                               \
    volatile type *q = (volatile type *)p;                                     \
    uint32_t sr = irq_save();                                                  \
    type old = *q;                                                             \
    type new_ = (expr);                                                        \
    *q = new_;                                                                 \
    irq_restore(sr);                                                           \
    return new_;                                                               \
  }

#define ATOMIC_ALL(n, type)                                                    \
  type __atomic_load_##n(const volatile void *p, int order) {                  \
    (void)order;                                                               \
    uint32_t sr = irq_save();                                                  \
    type v = *(const volatile type *)p;                                        \
    irq_restore(sr);                                                           \
    return v;                                                                  \
  }                                                                            \
                                                                               \
  void __atomic_store_##n(volatile void *p, type v, int order) {               \
    (void)order;                                                               \
    uint32_t sr = irq_save();                                                  \
    *(volatile type *)p = v;                                                   \
    irq_restore(sr);                                                           \
  }                                                                            \
                                                                               \
  type __atomic_exchange_##n(volatile void *p, type v, int order) {            \
    (void)order;                                                               \
    volatile type *q = (volatile type *)p;                                     \
    uint32_t sr = irq_save();                                                  \
    type old = *q;                                                             \
    *q = v;                                                                    \
    irq_restore(sr);                                                           \
    return old;                                                                \
  }                                                                            \
                                                                               \
  bool __atomic_compare_exchange_##n(volatile void *p, void *expected,         \
                                     type desired, int success, int failure) { \
    (void)success;                                                             \
    (void)failure;                                                             \
    volatile type *q = (volatile type *)p;                                     \
    type *e = (type *)expected;                                                \
    uint32_t sr = irq_save();                                                  \
    type old = *q;                                                             \
    bool swapped = old == *e;                                                  \
    if (swapped)                                                               \
      *q = desired;                                                            \
    irq_restore(sr);                                                           \
    if (!swapped)                                                              \
      *e = old;                                                                \
    return swapped;                                                            \
  }                                                                            \
                                                                               \
  ATOMIC_FETCH_OP(n, type, add, old + v)                                       \
  ATOMIC_FETCH_OP(n, type, sub, old - v)                                       \
  ATOMIC_FETCH_OP(n, type, and, old & v)                                       \
  ATOMIC_FETCH_OP(n, type, or, old | v)                                        \
  ATOMIC_FETCH_OP(n, type, xor, old ^ v)                                       \
  ATOMIC_FETCH_OP(n, type, nand, ~(old & v))

ATOMIC_ALL(1, uint8_t)
ATOMIC_ALL(2, uint16_t)
ATOMIC_ALL(4, uint32_t)
ATOMIC_ALL(8, uint64_t)

// Generic __atomic_* for any size, used for objects that are not 1, 2, 4 or 8
// bytes or not naturally aligned. ------------------------------------------

// Byte copies, so the builtins do not need a libc.
static void copy(volatile void *dest, const volatile void *src, size_t size) {
  volatile uint8_t *d = (volatile uint8_t *)dest;
  const volatile uint8_t *s = (const volatile uint8_t *)src;
  for (size_t i = 0; i < size; ++i)
    d[i] = s[i];
}

static bool equal(const volatile void *a, const volatile void *b, size_t size) {
  const volatile uint8_t *x = (const volatile uint8_t *)a;
  const volatile uint8_t *y = (const volatile uint8_t *)b;
  for (size_t i = 0; i < size; ++i)
    if (x[i] != y[i])
      return false;
  return true;
}

EXTNAME(psx_atomic_load, __atomic_load)
void psx_atomic_load(size_t size, const volatile void *src, void *dest,
                     int order) {
  (void)order;
  uint32_t sr = irq_save();
  copy(dest, src, size);
  irq_restore(sr);
}

EXTNAME(psx_atomic_store, __atomic_store)
void psx_atomic_store(size_t size, volatile void *dest, void *src, int order) {
  (void)order;
  uint32_t sr = irq_save();
  copy(dest, src, size);
  irq_restore(sr);
}

EXTNAME(psx_atomic_exchange, __atomic_exchange)
void psx_atomic_exchange(size_t size, volatile void *ptr, void *val, void *old,
                         int order) {
  (void)order;
  uint32_t sr = irq_save();
  copy(old, ptr, size);
  copy(ptr, val, size);
  irq_restore(sr);
}

EXTNAME(psx_atomic_compare_exchange, __atomic_compare_exchange)
bool psx_atomic_compare_exchange(size_t size, volatile void *ptr,
                                 void *expected, void *desired, int success,
                                 int failure) {
  (void)success;
  (void)failure;
  uint32_t sr = irq_save();
  bool swapped = equal(ptr, expected, size);
  if (swapped)
    copy(ptr, desired, size);
  else
    copy(expected, ptr, size);
  irq_restore(sr);
  return swapped;
}

// Nothing here waits for another thread. The sizes with __atomic_*_N
// functions count as lock-free when naturally aligned; larger objects are
// copied byte by byte with interrupts masked, which is not what lock-free code
// expects to pay.
EXTNAME(psx_atomic_is_lock_free, __atomic_is_lock_free)
bool psx_atomic_is_lock_free(size_t size, const volatile void *ptr) {
  switch (size) {
  case 1:
  case 2:
  case 4:
  case 8:
    return ((uintptr_t)ptr & (size - 1)) == 0;
  default:
    return false;
  }
}

#endif // defined(__mips__) && defined(__psx__)
