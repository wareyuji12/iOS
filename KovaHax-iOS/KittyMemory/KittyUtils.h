#pragma once

#include <string>
#include <vector>
#include <cstdint>

namespace KittyUtils {
    std::vector<uint8_t> hexStringToBytes(const std::string& hex);
}
