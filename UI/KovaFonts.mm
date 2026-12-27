#import <Foundation/Foundation.h>
#include "KovaFonts.h"

#include "Fonts/XuiRegularFont.h"
#include "Fonts/XuiMediumFont.h"
#include "Fonts/XuiSemiBoldFont.h"
#include "Fonts/XuiBoldFont.h"
#include "Fonts/XuiHeroFont.h"
#include "Fonts/XuiIconFont.h"
#include "Fonts/auto_techno.h"

#include <cmath>

namespace KovaFonts {

static ImFont* AddCompressedManrope(ImGuiIO& io, const void* data, unsigned int size,
                                    float ptSize, float scale, int oversampleH) {
    if (!data || size == 0 || !io.Fonts) return nullptr;
    ImFontConfig cfg;
    cfg.SizePixels = roundf(ptSize * scale);
    cfg.OversampleH = oversampleH;
    cfg.OversampleV = 1;
    cfg.PixelSnapH = true;
    return io.Fonts->AddFontFromMemoryCompressedTTF(
        data, (int)size, cfg.SizePixels, &cfg, io.Fonts->GetGlyphRangesDefault());
}

bool BuildAtlas(ImGuiIO& io, float scale) {
    float s = (scale >= 1.0f && scale <= 4.0f) ? scale : 1.0f;
    int oversampleH = (s >= 2.0f) ? 1 : 2;

    Regular = nullptr;
    Medium = nullptr;
    SemiBold = nullptr;
    Bold = nullptr;
    Hero = nullptr;
    Brand = nullptr;
    Icons = nullptr;
    Loaded = false;

    io.Fonts->Clear();
    io.Fonts->TexDesiredWidth = 2048;

    Regular  = AddCompressedManrope(io, XuiRegularFont_compressed_data,  XuiRegularFont_compressed_size,  14.0f, s, oversampleH);
    Medium   = AddCompressedManrope(io, XuiMediumFont_compressed_data,   XuiMediumFont_compressed_size,   12.0f, s, oversampleH);
    SemiBold = AddCompressedManrope(io, XuiSemiBoldFont_compressed_data, XuiSemiBoldFont_compressed_size, 14.0f, s, oversampleH);
    Bold     = AddCompressedManrope(io, XuiBoldFont_compressed_data,     XuiBoldFont_compressed_size,     16.0f, s, oversampleH);
    Hero     = AddCompressedManrope(io, XuiHeroFont_compressed_data,     XuiHeroFont_compressed_size,     19.5f, s, 1);

    // auto_techno is a static array in .rodata; keep ownership outside ImGui.
    {
        ImFontConfig brandCfg;
        brandCfg.SizePixels = roundf(15.5f * s);
        brandCfg.OversampleH = oversampleH;
        brandCfg.OversampleV = 1;
        brandCfg.PixelSnapH = true;
        brandCfg.FontDataOwnedByAtlas = false;
        Brand = io.Fonts->AddFontFromMemoryTTF(
            (void*)auto_techno, (int)auto_techno_size,
            brandCfg.SizePixels, &brandCfg, io.Fonts->GetGlyphRangesDefault());
    }

    // FontAwesome 5 Solid vector icons (standalone font so icon weights never bloat Latin atlases).
    {
        static const ImWchar kFaRanges[] = { ICON_MIN_FA, ICON_MAX_FA, 0 };
        ImFontConfig iconCfg;
        iconCfg.SizePixels = roundf(13.5f * s);
        iconCfg.OversampleH = 1;
        iconCfg.OversampleV = 1;
        iconCfg.PixelSnapH = true;
        Icons = io.Fonts->AddFontFromMemoryCompressedTTF(
            XuiIconFont_compressed_data, (int)XuiIconFont_compressed_size,
            iconCfg.SizePixels, &iconCfg, kFaRanges);
    }

    bool allPrimaryLoaded = (Regular && Medium && SemiBold && Bold && Hero && Brand && Icons);

    if (io.Fonts->Fonts.empty()) {
        ImFontConfig defCfg;
        defCfg.SizePixels = roundf(14.0f * s);
        defCfg.OversampleH = oversampleH;
        defCfg.OversampleV = 1;
        defCfg.PixelSnapH = true;
        Regular = io.Fonts->AddFontDefault(&defCfg);
    }

    if (!io.Fonts->Build() || !io.Fonts->IsBuilt()) {
        NSLog(@"[KovaHax][UI] WARNING: Custom font atlas build failed — falling back to default font");
        io.Fonts->Clear();
        ImFontConfig defCfg;
        defCfg.SizePixels = roundf(14.0f * s);
        defCfg.OversampleH = 2;
        defCfg.OversampleV = 1;
        defCfg.PixelSnapH = true;
        Regular = io.Fonts->AddFontDefault(&defCfg);
        io.Fonts->Build();
        Medium = Regular;
        SemiBold = Regular;
        Bold = Regular;
        Hero = Regular;
        Brand = Regular;
        Icons = Regular;
        io.FontDefault = Regular;
        Loaded = false;
        return false;
    }

    if (!Regular)  Regular  = io.Fonts->Fonts[0];
    if (!Medium)   Medium   = Regular;
    if (!SemiBold) SemiBold = Regular;
    if (!Bold)     Bold     = SemiBold;
    if (!Hero)     Hero     = Bold;
    if (!Brand)    Brand    = Bold;
    if (!Icons)    Icons    = SemiBold;

    io.FontDefault = Regular;
    Loaded = allPrimaryLoaded;

    NSLog(@"[KovaHax][UI] fonts built (scale=%.1f, atlas=%dx%d, custom=%@)",
          s, io.Fonts->TexWidth, io.Fonts->TexHeight, Loaded ? @"YES" : @"PARTIAL");
    return Loaded;
}

} // namespace KovaFonts
