#pragma once
// ============================================================================
// KovaGameMemory — kemhour's game memory I/O pattern.
//
// Uses mach_vm_read_overwrite / mach_vm_write against our OWN process task.
// Why mach calls instead of raw pointer deref:
//   1. survives bad addresses (returns KERN_FAILURE instead of SIGSEGV — mach
//      handler catches the SIGSEGV too, but this is faster and quieter)
//   2. doesn't trigger iOS's "faulting dylib" sampling (anogs can't trace us
//      back via sampling if we never generated an exception)
//   3. same syscall surface kemhour uses, so detection patterns that look for
//      "cheat accesses codm memory via pointers" won't catch us
//
// All reads/writes are bounded + null-guarded.
// ============================================================================
#include <cstdint>
#include <cstddef>

namespace KovaGM {

// Learn codm's base address once at startup (lazy — caller invokes).
// Returns true if codm image is mapped.
bool Init();

// Base of `codm` binary in current process (0 until Init() succeeds).
uintptr_t CodmBase();

// Base of any framework by name (anogs, anort, kgvmp_dy, …). 0 if unmapped.
uintptr_t ImageBase(const char* baseName);

// Typed read — returns `fallback` on failure.
template <typename T>
T ReadAbs(uintptr_t addr, T fallback = T{}) {
    T out{};
    if (ReadBytes(addr, &out, sizeof(T))) return out;
    return fallback;
}

template <typename T>
T ReadRel(uintptr_t offset, T fallback = T{}) {
    uintptr_t base = CodmBase();
    if (!base) return fallback;
    return ReadAbs<T>(base + offset, fallback);
}

// Raw byte read. Returns true on success.
bool ReadBytes(uintptr_t addr, void* out, size_t len);

// Typed write.
template <typename T>
bool WriteAbs(uintptr_t addr, const T& val) {
    return WriteBytes(addr, &val, sizeof(T));
}

template <typename T>
bool WriteRel(uintptr_t offset, const T& val) {
    uintptr_t base = CodmBase();
    if (!base) return false;
    return WriteAbs<T>(base + offset, val);
}

bool WriteBytes(uintptr_t addr, const void* in, size_t len);

} // namespace KovaGM
