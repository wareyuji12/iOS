#pragma once
#ifdef __cplusplus
extern "C" {
#endif

// Installs a Mach exception port on the current task so SIGSEGV/SIGBUS/SIGILL/SIGFPE
// that come from our dylib's own code are swallowed silently (thread is skipped past
// the faulting instruction instead of crashing the app).
//
// Kemhour-style: lets anogs/game continue running when our hooks misbehave.
// Call once at __attribute__((constructor)) time, before anything else.
void KovaMach_Install(void);

// Learn our own dylib's address range (so the handler only swallows faults
// inside our code, never in codm/anogs/Unity). Called by Bypass setup.
void KovaMach_SetSelfRange(const void* base, unsigned long size);

#ifdef __cplusplus
}
#endif
