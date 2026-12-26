#include "KittyUtils.h"
#include <cctype>

namespace KittyUtils {

std::vector<uint8_t> hexStringToBytes(const std::string& hex) {
    std::vector<uint8_t> out;
    out.reserve(hex.size() / 2);
    int nibble = -1;
    for (char c : hex) {
        if (c == ' ' || c == '\t' || c == '\n') continue;
        int v;
        if (c >= '0' && c <= '9') v = c - '0';
        else if (c >= 'a' && c <= 'f') v = 10 + (c - 'a');
        else if (c >= 'A' && c <= 'F') v = 10 + (c - 'A');
        else continue;
        if (nibble < 0) {
            nibble = v;
        } else {
            out.push_back((uint8_t)((nibble << 4) | v));
            nibble = -1;
        }
    }
    return out;
}

} // namespace KittyUtils
