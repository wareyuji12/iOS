#pragma once
// ============================================================================
// Phase 2 — Unity / IL2CPP bridge
// Resolves il2cpp_* symbols at runtime via dlsym on the codm image.
// Provides minimal typed wrappers for the game bridge.
// Every call is null-guarded and logged on first-failure.
// ============================================================================
#import <Foundation/Foundation.h>
#include <cstdint>

namespace Unity {

struct Vector3 { float x, y, z; };
struct Quaternion { float x, y, z, w; };

// ---- Base resolution ----
// Resolve codm image base + Unity base. Logs each result once.
bool Init();

// True once codm image + at least one IL2CPP symbol has been resolved.
bool Ready();

// Attach the calling thread to IL2CPP's domain. REQUIRED (per kemhour)
// before any IL2CPP method call on a thread we didn't come from managed
// code on — e.g., CADisplayLink's main thread. Idempotent per-thread.
void ThreadAttach();

// True only when MatchGame is non-null (= we're in an actual match, not
// in menu/lobby). Checked each tick; no IL2CPP spam before this flips.
bool InMatch();

// Opaque — returns the raw pointer to the MatchGame singleton (or null).
// Used by ESP for logging the live match base.
void* MatchGamePtr();

// ---- IL2CPP class / field lookup helpers ----
// Returns a class handle (void* to Il2CppClass) or NULL if not found.
void* FindClass(const char* assemblyName, const char* nameSpace, const char* className);

// Returns byte offset of a field within an instance, or -1 on failure.
int32_t FieldOffset(void* klass, const char* fieldName);

// ---- Camera world→screen ----
// Returns {x, y, z=depth} in SCREEN POINTS (not pixels). z < 0 means behind camera.
Vector3 WorldToScreen(Vector3 world);

// ---- Player list enumeration ----
// Fills out a bounded C array; returns count. Caller must own enough slots.
int EnumerateOtherPlayers(void** outPlayers, int capacity);

// Accessors into a Player instance (uses Offsets::table + reflection).
Vector3  PlayerPosition(void* player);     // feet (via Transform.get_position)
Vector3  PlayerHeadPosition(void* player); // head (Pawn.get_HeadPosition)
float    PlayerHealth(void* player);
int32_t  PlayerTeam(void* player);
bool     PlayerIsDead(void* player);
bool     PlayerIsLocal(void* player);
bool     PlayerIsBot(void* player);        // true if NPC bot
NSString* PlayerName(void* player);

// Local player convenience
void* LocalPlayer();
int32_t LocalTeam();

} // namespace Unity
