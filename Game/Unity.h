#pragma once
#import <Foundation/Foundation.h>
#include <cstdint>

namespace Unity {

struct Vector3 { float x, y, z; };
struct Quaternion { float x, y, z, w; };

enum BoneId {
    BONE_HEAD = 0,
    BONE_NECK,
    BONE_CHEST,
    BONE_PELVIS,
    BONE_L_SHOULDER,
    BONE_L_ELBOW,
    BONE_L_HAND,
    BONE_R_SHOULDER,
    BONE_R_ELBOW,
    BONE_R_HAND,
    BONE_L_THIGH,
    BONE_L_KNEE,
    BONE_L_FOOT,
    BONE_R_THIGH,
    BONE_R_KNEE,
    BONE_R_FOOT,
    BONE_COUNT
};

bool Init();

bool Ready();

void ThreadAttach();

bool BeginFrame(float uiW, float uiH);
bool FrameMatchValid();
void ClearFrameCaches();

bool InMatch();

void* MatchGamePtr();

void* FindClass(const char* assemblyName, const char* nameSpace, const char* className);

int32_t FieldOffset(void* klass, const char* fieldName);

Vector3 WorldToScreen(Vector3 world);
bool    ProjectUIKit(Vector3 world, float screenWpt, float screenHpt, Vector3& outUIKit);

int EnumerateOtherPlayers(void** outPlayers, int capacity);

Vector3  PlayerPosition(void* player);
Vector3  PlayerHeadPosition(void* player);
int      PlayerSkeleton(void* player, Vector3 outWorld[BONE_COUNT], bool outValid[BONE_COUNT]);
float    PlayerHealth(void* player);
float    PlayerMaxHealth(void* player);
int32_t  PlayerTeam(void* player);
bool     PlayerIsDead(void* player);
bool     PlayerIsLocal(void* player);
bool     PlayerIsBot(void* player);
NSString* PlayerName(void* player);

void* LocalPlayer();
int32_t LocalTeam();

// Drive the local pawn's aim: writes directly into m_AimRotation via
// Pawn.SetAimRotation (virtual slot 294 in the game's Pawn vtable).
// Returns false if the IL2CPP method pointer isn't resolved yet.
bool SetPawnAimRotation(void* pawn, Quaternion q);

// Build the Quaternion that points `from` at `to` using Unity's YXZ Euler
// convention (yaw around Y, pitch around X, no roll). Pure math — no IL2CPP.
Quaternion LookRotationYawPitch(Vector3 from, Vector3 to);

// Spherical lerp between two unit quaternions; t in [0, 1].
Quaternion SlerpQuat(Quaternion a, Quaternion b, float t);

// Read local pawn's cached aim rotation (for smoothing against the current
// value). Returns identity if unavailable.
Quaternion GetPawnAimRotation(void* pawn);

// Zero the punch-angle cluster on the pawn's currently-active hitscan fire
// component so firing doesn't kick the aim upward. Safely no-ops on
// projectile / grenade / melee fire components whose layout differs.
// Returns true when it zeroed something, false otherwise.
bool KillPawnRecoil(void* pawn);

void SetTimeScale(float value);

// True if the straight line from `from` to `to` is unobstructed by any
// Unity collider (i.e. enemy is visible). Falls back to true when the
// Physics.Raycast offset hasn't resolved yet.
bool IsVisible(Vector3 from, Vector3 to);

}
