#pragma once
// Crash + exception logger for KovaHax iOS.
// Writes to <bundle>/Documents/ so ESign / iMazing / Files app can retrieve.
#ifdef __cplusplus
extern "C" {
#endif
void KovaCrashLog_Install(void);
const char* KovaCrashLog_DocsPath(void);  // NSHomeDirectory()/Documents
#ifdef __cplusplus
}
#endif
