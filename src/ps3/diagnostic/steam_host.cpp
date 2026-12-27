#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <sys/timer.h>

// Runtime-only offline facade. Content authorization is provisioned separately
// on the host; the PS3 process never contacts Steam or waits for host IPC.
extern "C" int steam_host_call(const char* operation, unsigned int app, char* reply, unsigned int capacity)
{
    if (!operation || !reply || capacity == 0) return 0;
    const char* value = 0;
    if (!strcmp(operation, "RestartAppIfNecessary"))
        value = app == 504230 ? "0" : "ERROR";
    else if (!strcmp(operation, "Init") || !strcmp(operation, "SteamClient_"))
        value = "1";
    else if (!strcmp(operation, "ISteamApps_GetCurrentGameLanguage"))
        value = "english";
    else if (!strcmp(operation, "RunCallbacks") ||
             !strcmp(operation, "ISteamUserStats_RequestCurrentStats") ||
             !strcmp(operation, "ISteamUserStats_RequestGlobalStats"))
        value = "0";
    else
        value = "ERROR";
    const size_t length = strlen(value);
    if (length + 1 > capacity) return 0;
    memcpy(reply, value, length + 1);
    return 1;
}
