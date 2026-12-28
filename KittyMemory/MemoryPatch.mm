#include "MemoryPatch.h"
#include "KittyUtils.h"
#include <cstring>
#include <cstdio>

MemoryPatch MemoryPatch::createWithHex(const std::string& imageName, uintptr_t offset, const std::string& hexString) {
    MemoryPatch p;
    p.newBytes = KittyUtils::hexStringToBytes(hexString);
    p.patchSize = p.newBytes.size();
    p.targetAddress = KittyMemory::imageOffsetToAddress(imageName, offset);
    if (p.targetAddress != 0 && p.patchSize > 0) {
        vm_address_t regionAddr = (vm_address_t)p.targetAddress;
        vm_size_t regionSize = 0;
        vm_region_basic_info_data_64_t info{};
        mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t objName = MACH_PORT_NULL;
        kern_return_t kr = vm_region_64(mach_task_self(), &regionAddr, &regionSize,
                                        VM_REGION_BASIC_INFO_64,
                                        (vm_region_info_t)&info, &count, &objName);
        if (objName != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), objName);
        if (kr == KERN_SUCCESS &&
            (vm_address_t)p.targetAddress >= regionAddr &&
            ((vm_address_t)p.targetAddress + p.patchSize) <= (regionAddr + regionSize) &&
            (info.protection & VM_PROT_READ)) {
            p.originalBytes.resize(p.patchSize);
            memcpy(p.originalBytes.data(), (void*)p.targetAddress, p.patchSize);
        } else {
            p.targetAddress = 0;
        }
    }
    return p;
}

bool MemoryPatch::Modify() {
    if (targetAddress == 0 || patchSize == 0) return false;
    return KittyMemory::memWrite((void*)targetAddress, newBytes.data(), patchSize);
}

bool MemoryPatch::Restore() {
    if (targetAddress == 0 || originalBytes.empty()) return false;
    return KittyMemory::memWrite((void*)targetAddress, originalBytes.data(), originalBytes.size());
}
