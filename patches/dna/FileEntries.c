#include <dirent.h>
#include <errno.h>
#include <stdio.h>
#include <sys/stat.h>

static int entryMatches(const char *pattern, const char *name) {
    const char *star = NULL, *retry = NULL;
    while (*name) {
        if (*pattern == '*') {
            star = ++pattern;
            retry = name;
        } else if (*pattern == '?' || *pattern == *name) {
            ++pattern;
            ++name;
        } else if (star) {
            pattern = star;
            name = ++retry;
        } else {
            return 0;
        }
    }
    while (*pattern == '*') ++pattern;
    return *pattern == 0;
}

static int entryPath(HEAP_PTR string, char *buffer, U32 capacity) {
    U32 length;
    STRING2 chars = SystemString_GetString(string, &length);
    if (length >= capacity) return ENAMETOOLONG;
    for (U32 i = 0; i < length; ++i) {
        if (chars[i] > 127 || chars[i] == 0) return EINVAL;
        buffer[i] = (char)chars[i];
    }
    buffer[length] = 0;
    return 0;
}

static tAsyncCall *Diagnostic_FileEntries(PTR self, PTR parameters, PTR result) {
    char path[1024], pattern[1024], full[2048];
    U32 attrs = ((U32*)parameters)[2], mask = ((U32*)parameters)[3];
    I32 *error = ((I32**)parameters)[4];
    HEAP_PTR *entries = NULL;
    U32 count = 0, capacity = 0;
    *error = entryPath(((HEAP_PTR*)parameters)[0], path, sizeof(path));
    if (!*error) *error = entryPath(((HEAP_PTR*)parameters)[1], pattern, sizeof(pattern));
    if (!*error) {
        const char *wildcard = strrchr(pattern, '/');
        wildcard = wildcard ? wildcard + 1 : pattern;
        DIR *dir = opendir(path);
        if (!dir) *error = errno;
        else {
            struct dirent *entry;
            while ((entry = readdir(dir)) != NULL) {
                const char *name = entry->d_name;
                if (!strcmp(name, ".") || !strcmp(name, "..") || !entryMatches(wildcard, name)) continue;
                int length = snprintf(full, sizeof(full), "%s/%s", path, name);
                if (length < 0 || length >= sizeof(full)) { *error = ENAMETOOLONG; break; }
                struct stat info;
                if (stat(full, &info) != 0) { *error = errno; break; }
                if (((((info.st_mode & S_IFMT) == S_IFDIR) ? 16u : 0u) & mask) != attrs) continue;
                if (count == capacity) {
                    U32 size = capacity ? capacity * 2 : 16;
                    HEAP_PTR *next = realloc(entries, size * sizeof(*entries));
                    if (!next) { *error = ENOMEM; break; }
                    entries = next;
                    capacity = size;
                }
                entries[count] = SystemString_FromCharPtrASCII((unsigned char*)full);
                Heap_MakeUndeletable(entries[count++]);
            }
            closedir(dir);
        }
    }
    HEAP_PTR array = SystemArray_NewVector(types[TYPE_SYSTEM_ARRAY_STRING], *error ? 0 : count);
    for (U32 i = 0; i < count; ++i) {
        if (!*error) SystemArray_StoreElement(array, i, (PTR)&entries[i]);
        Heap_MakeDeletable(entries[i]);
    }
    free(entries);
    *(HEAP_PTR*)result = array;
    return NULL;
}
