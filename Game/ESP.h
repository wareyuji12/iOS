#pragma once
#include <cstdint>
#include <vector>

namespace ESP {

enum PrimKind : uint8_t {
    PRIM_BOX    = 0,
    PRIM_LINE   = 1,
    PRIM_RECTFILL = 2,
    PRIM_TEXT   = 3,
};

struct Prim {
    uint8_t kind;
    uint32_t rgba;
    float    x, y, w, h;
    float    thickness;
    char     text[32];
};

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt);

void StartSnapshot();
void StopSnapshot();

const char* LastSkipReason();
float MaxDistance();
void SetMaxDistance(float meters);

}
