#include "Unity.h"
#include "Offsets.h"
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <cstring>

namespace Unity {

// ---- IL2CPP function pointers (resolved lazily) -----------------------------
static bool s_initCalled = false;
static bool s_ready = false;
static void* s_codmHandle = nullptr;
static uintptr_t s_codmBase = 0;

static void* (*p_il2cpp_domain_get)() = nullptr;
static void* (*p_il2cpp_domain_get_assemblies)(void*, size_t*) = nullptr;
static void* (*p_il2cpp_assembly_get_image)(void*) = nullptr;
static const char* (*p_il2cpp_image_get_name)(void*) = nullptr;
static void* (*p_il2cpp_class_from_name)(void*, const char*, const char*) = nullptr;
static void* (*p_il2cpp_class_get_field_from_name)(void*, const char*) = nullptr;
static int32_t (*p_il2cpp_field_get_offset)(void*) = nullptr;
static void* (*p_il2cpp_thread_attach)(void*) = nullptr;

static bool TryResolveImage() {
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; ++i) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* leaf = strrchr(name, '/');
        leaf = leaf ? leaf + 1 : name;
        if (strcmp(leaf, Offsets::kCodmImageLeaf) == 0) {
            s_codmBase = (uintptr_t)_dyld_get_image_header(i);
            NSLog(@"[KovaHax][Unity] codm image resolved: base=%p", (void*)s_codmBase);
            // Open with dlopen so dlsym can look up symbols
            s_codmHandle = dlopen(name, RTLD_NOW | RTLD_NOLOAD);
            if (!s_codmHandle) {
                s_codmHandle = dlopen(nullptr, RTLD_NOW | RTLD_NOLOAD);
            }
            if (!s_codmHandle) {
                NSLog(@"[KovaHax][Unity] dlopen RTLD_NOLOAD failed; trying RTLD_LAZY");
                s_codmHandle = dlopen(name, RTLD_LAZY);
            }
            return true;
        }
    }
    return false;
}

#define RESOLVE(name) do { \
    if (!p_##name) { \
        p_##name = (decltype(p_##name))dlsym(s_codmHandle, #name); \
        if (!p_##name) NSLog(@"[KovaHax][Unity] missing symbol: %s", #name); \
    } \
} while (0)

bool Init() {
    if (s_initCalled) return s_ready;
    s_initCalled = true;

    if (!TryResolveImage()) {
        static bool s_loggedMissing = false;
        if (!s_loggedMissing) {
            NSLog(@"[KovaHax][Unity] codm image not yet mapped");
            s_loggedMissing = true;
        }
        s_initCalled = false;  // allow retry
        return false;
    }
    if (!s_codmHandle) {
        NSLog(@"[KovaHax][Unity] codm dlopen failed — IL2CPP symbol resolution unavailable");
        s_ready = false;
        return false;
    }

    RESOLVE(il2cpp_domain_get);
    RESOLVE(il2cpp_domain_get_assemblies);
    RESOLVE(il2cpp_assembly_get_image);
    RESOLVE(il2cpp_image_get_name);
    RESOLVE(il2cpp_class_from_name);
    RESOLVE(il2cpp_class_get_field_from_name);
    RESOLVE(il2cpp_field_get_offset);
    RESOLVE(il2cpp_thread_attach);

    // Attach a Unity thread to the current pthread so we can call il2cpp safely.
    if (p_il2cpp_thread_attach && p_il2cpp_domain_get) {
        void* dom = p_il2cpp_domain_get();
        if (dom) p_il2cpp_thread_attach(dom);
    }

    s_ready = (p_il2cpp_domain_get != nullptr);
    NSLog(@"[KovaHax][Unity] Init done — ready=%d  (symbol strip=%@)",
          s_ready, s_ready ? @"no" : @"YES — will need static offsets");
    return s_ready;
}

bool Ready() { return s_ready; }

void* FindClass(const char* assemblyName, const char* nameSpace, const char* className) {
    if (!s_ready || !p_il2cpp_domain_get || !p_il2cpp_domain_get_assemblies ||
        !p_il2cpp_assembly_get_image || !p_il2cpp_image_get_name ||
        !p_il2cpp_class_from_name) return nullptr;

    void* dom = p_il2cpp_domain_get();
    if (!dom) return nullptr;

    size_t count = 0;
    void** assemblies = (void**)p_il2cpp_domain_get_assemblies(dom, &count);
    if (!assemblies) return nullptr;
    for (size_t i = 0; i < count; ++i) {
        void* img = p_il2cpp_assembly_get_image(assemblies[i]);
        if (!img) continue;
        const char* nm = p_il2cpp_image_get_name(img);
        if (!nm) continue;
        if (strcmp(nm, assemblyName) == 0) {
            return p_il2cpp_class_from_name(img, nameSpace ? nameSpace : "", className);
        }
    }
    return nullptr;
}

int32_t FieldOffset(void* klass, const char* fieldName) {
    if (!s_ready || !klass || !p_il2cpp_class_get_field_from_name || !p_il2cpp_field_get_offset)
        return -1;
    void* fld = p_il2cpp_class_get_field_from_name(klass, fieldName);
    if (!fld) return -1;
    return p_il2cpp_field_get_offset(fld);
}

// ---- Camera / WorldToScreen ----
// NOTE: WorldToScreen needs a camera instance + static WorldToScreenPoint method.
// Until Offsets::table.Camera_main is resolved via campaign, this returns
// a sentinel (z = -1) so ESP will skip rendering.
Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    if (!Offsets::table.Camera_main || !Offsets::table.Camera_WorldToScreenPoint) {
        return sentinel;
    }
    // Real implementation: call Camera.main then invoke WorldToScreenPoint.
    // Placeholder until wiring is verified on-device.
    (void)world;
    return sentinel;
}

// ---- Player enumeration ----
// Returns 0 until PlayerManager offsets are resolved.
int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0) return 0;
    if (!Offsets::table.PlayerManager_instance || !Offsets::table.PlayerManager_playerList)
        return 0;
    // Real implementation walks the managed List<PlayerCharacter> _items array.
    return 0;
}

Vector3  PlayerPosition(void* player) {
    if (!player || Offsets::table.PlayerCharacter_position == 0) return {0, 0, 0};
    return *(Vector3*)((uintptr_t)player + Offsets::table.PlayerCharacter_position);
}

float PlayerHealth(void* player) {
    if (!player || Offsets::table.PlayerCharacter_health == 0) return 0;
    return *(float*)((uintptr_t)player + Offsets::table.PlayerCharacter_health);
}

int32_t PlayerTeam(void* player) {
    if (!player || Offsets::table.PlayerCharacter_team == 0) return -1;
    return *(int32_t*)((uintptr_t)player + Offsets::table.PlayerCharacter_team);
}

bool PlayerIsDead(void* player) {
    if (!player || Offsets::table.PlayerCharacter_isDead == 0) return true;
    return *(bool*)((uintptr_t)player + Offsets::table.PlayerCharacter_isDead);
}

bool PlayerIsLocal(void* player) {
    if (!player || Offsets::table.PlayerCharacter_isLocal == 0) return false;
    return *(bool*)((uintptr_t)player + Offsets::table.PlayerCharacter_isLocal);
}

NSString* PlayerName(void* player) {
    (void)player;
    return @"?";  // String marshalling requires MonoString; left to Phase 6.
}

void* LocalPlayer() {
    void* list[64] = {};
    int n = EnumerateOtherPlayers(list, 64);
    for (int i = 0; i < n; ++i) if (PlayerIsLocal(list[i])) return list[i];
    return nullptr;
}

int32_t LocalTeam() {
    return PlayerTeam(LocalPlayer());
}

} // namespace Unity
