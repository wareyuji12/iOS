#pragma once
#include <cstdint>
#include <cstddef>

namespace KovaGM {

bool Init();

uintptr_t CodmBase();

uintptr_t ImageBase(const char* baseName);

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

bool ReadBytes(uintptr_t addr, void* out, size_t len);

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

}
