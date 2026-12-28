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

}
