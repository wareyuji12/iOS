#include "KittyMemory.h"
#include <cstring>
#include <cstdio>
#include <unistd.h>
#include <sys/mman.h>
#include <mach/vm_map.h>
#include <libkern/OSCacheControl.h>

namespace KittyMemory {

const struct mach_header_64* getBaseAddressByName(const std::string& imageName) {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const char* n = _dyld_get_image_name(i);
        if (!n) continue;
        // Match either exact name or trailing filename component
        const char* slash = strrchr(n, '/');
        const char* fname = slash ? slash + 1 : n;
        if (imageName == fname || imageName == n || strstr(n, imageName.c_str())) {
            return (const struct mach_header_64*)_dyld_get_image_header(i);
        }
    }
    return nullptr;
}

uintptr_t imageOffsetToAddress(const std::string& imageName, uintptr_t fileOffset) {
    const struct mach_header_64* hdr = getBaseAddressByName(imageName);
    if (!hdr) return 0;
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        if ((const struct mach_header_64*)_dyld_get_image_header(i) == hdr) {
            intptr_t slide = _dyld_get_image_vmaddr_slide(i);
            return (uintptr_t)hdr + fileOffset - 0; // __TEXT vmaddr is 0 for anogs
            (void)slide;
        }
    }
    return 0;
}

int setAddressProtection(void* address, size_t length, int protection) {
    uintptr_t page = (uintptr_t)address & ~(getpagesize() - 1);
    uintptr_t end = ((uintptr_t)address + length + getpagesize() - 1) & ~(getpagesize() - 1);
    return mprotect((void*)page, end - page, protection);
}

bool memWrite(void* dest, const void* src, size_t size) {
    // Make page RWX, write, restore RX
    if (setAddressProtection(dest, size, PROT_READ | PROT_WRITE | PROT_EXEC) != 0) {
        // vm_protect fallback via Mach API
        vm_address_t addr = (vm_address_t)dest;
        kern_return_t kr = vm_protect(mach_task_self(), addr, size, false,
                                      VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
        if (kr != KERN_SUCCESS) return false;
    }
    memcpy(dest, src, size);
    sys_icache_invalidate(dest, size);
    setAddressProtection(dest, size, PROT_READ | PROT_EXEC);
    return true;
}

} // namespace KittyMemory
