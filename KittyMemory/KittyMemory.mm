#include "KittyMemory.h"
#include <cstring>
#include <cstdio>
#include <unistd.h>
#include <sys/mman.h>
#include <mach/mach.h>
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
    if (!dest || !src || size == 0) return false;

    vm_address_t regionAddr = (vm_address_t)dest;
    vm_size_t regionSize = 0;
    vm_region_basic_info_data_64_t info{};
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t objName = MACH_PORT_NULL;
    kern_return_t rkr = vm_region_64(mach_task_self(), &regionAddr, &regionSize,
                                     VM_REGION_BASIC_INFO_64,
                                     (vm_region_info_t)&info, &count, &objName);
    if (objName != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), objName);

    // If the target range already has write permission (e.g. __DATA / __la_symbol_ptr),
    // write directly without stripping PROT_WRITE or adding PROT_EXEC.
    if (rkr == KERN_SUCCESS &&
        (vm_address_t)dest >= regionAddr &&
        ((vm_address_t)dest + size) <= (regionAddr + regionSize) &&
        (info.protection & VM_PROT_WRITE)) {
        memcpy(dest, src, size);
        return true;
    }

    bool wasExec = (rkr == KERN_SUCCESS) && ((info.protection & VM_PROT_EXECUTE) != 0);
    vm_prot_t origProt = (rkr == KERN_SUCCESS) ? info.protection : (VM_PROT_READ | VM_PROT_EXECUTE);

    if (!wasExec) {
        // Read-only data page (e.g. __DATA_CONST / __got): never request PROT_EXEC.
        if (setAddressProtection(dest, size, PROT_READ | PROT_WRITE) != 0) {
            kern_return_t kr = vm_protect(mach_task_self(), (vm_address_t)dest, size, false,
                                          VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
            if (kr != KERN_SUCCESS) return false;
        }
        memcpy(dest, src, size);
        int restoreProt = ((origProt & VM_PROT_READ) ? PROT_READ : 0) |
                          ((origProt & VM_PROT_WRITE) ? PROT_WRITE : 0);
        if (restoreProt != 0) setAddressProtection(dest, size, restoreProt);
        return true;
    }

    // Code page fallback: make RWX, write, invalidate icache, restore RX.
    if (setAddressProtection(dest, size, PROT_READ | PROT_WRITE | PROT_EXEC) != 0) {
        kern_return_t kr = vm_protect(mach_task_self(), (vm_address_t)dest, size, false,
                                      VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
        if (kr != KERN_SUCCESS) return false;
    }
    memcpy(dest, src, size);
    sys_icache_invalidate(dest, size);
    setAddressProtection(dest, size, PROT_READ | PROT_EXEC);
    return true;
}

} // namespace KittyMemory
