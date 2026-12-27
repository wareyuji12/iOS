#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <string.h>

// <mach/mach_vm.h> is macOS-only. Declare the 64-bit mach_vm_* calls we need;
// libSystem links them fine on iOS.
extern "C" {
typedef uint64_t mach_vm_address_t;
typedef uint64_t mach_vm_size_t;
kern_return_t mach_vm_read_overwrite(vm_map_t, mach_vm_address_t, mach_vm_size_t,
                                      mach_vm_address_t, mach_vm_size_t*);
kern_return_t mach_vm_write(vm_map_t, mach_vm_address_t, vm_offset_t,
                             mach_msg_type_number_t);
kern_return_t mach_vm_protect(vm_map_t, mach_vm_address_t, mach_vm_size_t,
                               boolean_t, vm_prot_t);
}

namespace KovaGM {

static uintptr_t s_codmBase = 0;
static bool s_inited = false;

uintptr_t ImageBase(const char* baseName) {
    if (!baseName) return 0;
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char* p = _dyld_get_image_name(i);
        if (!p) continue;
        const char* b = strrchr(p, '/');
        b = b ? b + 1 : p;
        if (strcmp(b, baseName) == 0) {
            return (uintptr_t)_dyld_get_image_header(i);
        }
    }
    return 0;
}

bool Init() {
    if (s_inited && s_codmBase) return true;
    s_codmBase = ImageBase("codm");
    s_inited = true;
    NSLog(@"[sys][GM] codm base = 0x%lx", (unsigned long)s_codmBase);
    return s_codmBase != 0;
}

uintptr_t CodmBase() {
    if (!s_inited) Init();
    return s_codmBase;
}

bool ReadBytes(uintptr_t addr, void* out, size_t len) {
    if (!out || !len || !addr) return false;
    mach_vm_size_t got = 0;
    kern_return_t kr = mach_vm_read_overwrite(mach_task_self(),
                                                (mach_vm_address_t)addr,
                                                (mach_vm_size_t)len,
                                                (mach_vm_address_t)out,
                                                &got);
    return kr == KERN_SUCCESS && got == len;
}

bool WriteBytes(uintptr_t addr, const void* in, size_t len) {
    if (!in || !len || !addr) return false;

    // First make the page writable.
    mach_vm_address_t pageStart = addr & ~((mach_vm_address_t)0xFFF);
    mach_vm_size_t    pageLen   = ((addr + len) - pageStart + 0xFFF) & ~((mach_vm_address_t)0xFFF);

    kern_return_t kr = mach_vm_protect(mach_task_self(),
                                        pageStart, pageLen, FALSE,
                                        VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) {
        // Try without VM_PROT_COPY (non __TEXT regions)
        kr = mach_vm_protect(mach_task_self(),
                              pageStart, pageLen, FALSE,
                              VM_PROT_READ | VM_PROT_WRITE);
        if (kr != KERN_SUCCESS) return false;
    }

    kr = mach_vm_write(mach_task_self(),
                       (mach_vm_address_t)addr,
                       (vm_offset_t)in,
                       (mach_msg_type_number_t)len);
    bool ok = (kr == KERN_SUCCESS);

    // Restore original protection (RX — common for __TEXT, R only for __DATA_CONST).
    // We don't know the original, so just pin to RX. For __DATA regions this is
    // harmless (readable + executable data).
    (void)mach_vm_protect(mach_task_self(),
                          pageStart, pageLen, FALSE,
                          VM_PROT_READ | VM_PROT_EXECUTE);
    return ok;
}

} // namespace KovaGM
