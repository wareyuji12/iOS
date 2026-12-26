#pragma once

#include <string>
#include <vector>
#include <cstdint>
#include "KittyMemory.h"

class MemoryPatch {
public:
    static MemoryPatch createWithHex(const std::string& imageName, uintptr_t offset, const std::string& hexString);

    bool Modify();
    bool Restore();

private:
    uintptr_t targetAddress = 0;
    std::vector<uint8_t> newBytes;
    std::vector<uint8_t> originalBytes;
    size_t patchSize = 0;
};
