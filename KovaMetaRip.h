#pragma once
#ifdef __cplusplus
extern "C" {
#endif

// Scans codm's memory for the decrypted IL2CPP global-metadata header
// (magic AF 1B B1 FA), locates its full extent, and saves a copy to
// Documents/decrypted_metadata.dat. Then auto-pops a Save to Files
// share sheet so the user can route the file to the system Downloads
// folder with a single tap.
//
// Call once CODM has booted far enough for il2cpp_init to have run
// (safe bet: 15-20 seconds after process start).
void KovaMetaRip_Scan(void);

#ifdef __cplusplus
}
#endif
