#pragma once

#include <string>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <sys/types.h>

namespace KittyMemory {
    // Find mach_header_64 for an image by name (e.g. "anogs").
    // Returns NULL if not loaded.
    const struct mach_header_64* getBaseAddressByName(const std::string& imageName);

    // Convert file offset (from Mach-O __TEXT) to runtime slide-adjusted address.
    uintptr_t imageOffsetToAddress(const std::string& imageName, uintptr_t fileOffset);

    // mprotect / vm_protect wrapper
    int setAddressProtection(void* address, size_t length, int protection);

    // memcpy that uses vm_write for RX pages
    bool memWrite(void* dest, const void* src, size_t size);
}
