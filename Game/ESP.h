#pragma once
// ============================================================================
// ESP — populates a list of draw primitives each frame.
// KovaESPView (Obj-C) reads this list and renders via CAShapeLayer + CGPath.
// ============================================================================
#include <cstdint>
#include <vector>

namespace ESP {

enum PrimKind : uint8_t {
    PRIM_BOX    = 0,   // rect outline  : x,y,w,h  stroke width
    PRIM_LINE   = 1,   // line segment  : x1,y1,x2,y2
    PRIM_RECTFILL = 2, // filled rect   : x,y,w,h
    PRIM_TEXT   = 3,   // text (ascii)  : x,y     + text[]
};

struct Prim {
    uint8_t kind;
    uint32_t rgba;        // packed 0xRRGGBBAA
    float    x, y, w, h;
    float    thickness;
    char     text[32];
};

// Populate `out` with ESP primitives for this frame. Clears `out` first.
// screen size is in POINTS (not pixels), origin top-left.
void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt);

const char* LastSkipReason();
float MaxDistance();
void SetMaxDistance(float meters);

} // namespace ESP
