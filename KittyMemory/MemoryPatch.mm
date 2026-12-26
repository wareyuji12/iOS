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
        p.originalBytes.resize(p.patchSize);
        memcpy(p.originalBytes.data(), (void*)p.targetAddress, p.patchSize);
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
