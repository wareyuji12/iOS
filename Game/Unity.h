#pragma once
#import <Foundation/Foundation.h>
#include <cstdint>

namespace Unity {

struct Vector3 { float x, y, z; };
struct Quaternion { float x, y, z, w; };

bool Init();

bool Ready();

void ThreadAttach();

bool InMatch();

void* MatchGamePtr();

void* FindClass(const char* assemblyName, const char* nameSpace, const char* className);

int32_t FieldOffset(void* klass, const char* fieldName);

Vector3 WorldToScreen(Vector3 world);

int EnumerateOtherPlayers(void** outPlayers, int capacity);

Vector3  PlayerPosition(void* player);
Vector3  PlayerHeadPosition(void* player);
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
