/*
 * A file as memory, read only: its pages come off the disk when they are touched, and the system takes
 * them back when it needs the room.
 */

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

void *visu_map_file(const char *path, uint64_t *bytes)
{
    void *at = NULL;
    HANDLE file = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return NULL;
    }
    LARGE_INTEGER size;
    if (GetFileSizeEx(file, &size) && size.QuadPart > 0) {
        HANDLE map = CreateFileMappingA(file, NULL, PAGE_READONLY, 0, 0, NULL);
        if (map != NULL) {
            at = MapViewOfFile(map, FILE_MAP_READ, 0, 0, 0);
            *bytes = (uint64_t)size.QuadPart;
            CloseHandle(map);
        }
    }
    CloseHandle(file);
    return at;
}

void visu_unmap_file(void *at, uint64_t bytes)
{
    (void)bytes;
    UnmapViewOfFile(at);
}

/* Windows reads ahead by itself when the pages are touched in order. */
void visu_want_file(void *at, uint64_t bytes)
{
    volatile const uint8_t *p = (volatile const uint8_t *)at;
    for (uint64_t i = 0; i < bytes; i += 4096) {
        (void)p[i];
    }
}

int32_t visu_read_at(const char *path, uint64_t from, void *into, uint64_t bytes)
{
    HANDLE file = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return 0;
    }
    uint8_t *at = (uint8_t *)into;
    while (bytes > 0) {
        OVERLAPPED place = {0};
        DWORD got = 0;
        DWORD want = bytes > 0x4000000u ? 0x4000000u : (DWORD)bytes;
        place.Offset = (DWORD)from;
        place.OffsetHigh = (DWORD)(from >> 32);
        if (!ReadFile(file, at, want, &got, &place) || got == 0) {
            break;
        }
        at += got;
        from += got;
        bytes -= got;
    }
    CloseHandle(file);
    return bytes == 0;
}

#else

#include <errno.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

void *visu_map_file(const char *path, uint64_t *bytes)
{
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0) {
        return NULL;
    }
    struct stat about;
    void *at = MAP_FAILED;
    if (fstat(file, &about) == 0 && S_ISREG(about.st_mode) && about.st_size > 0) {
        at = mmap(NULL, (size_t)about.st_size, PROT_READ, MAP_PRIVATE, file, 0);
        *bytes = (uint64_t)about.st_size;
    }
    close(file);
    return at == MAP_FAILED ? NULL : at;
}

void visu_unmap_file(void *at, uint64_t bytes)
{
    munmap(at, (size_t)bytes);
}

void visu_want_file(void *at, uint64_t bytes)
{
    madvise(at, (size_t)bytes, MADV_WILLNEED);
}

/* `bytes` of the file from `from` on straight into `into`: 1, or 0 when they are not there. */
int32_t visu_read_at(const char *path, uint64_t from, void *into, uint64_t bytes)
{
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0) {
        return 0;
    }
    uint8_t *at = (uint8_t *)into;
    while (bytes > 0) {
        ssize_t got = pread(file, at, (size_t)bytes, (off_t)from);
        if (got < 0 && errno == EINTR) {
            continue;
        }
        if (got <= 0) {
            break;
        }
        at += got;
        from += (uint64_t)got;
        bytes -= (uint64_t)got;
    }
    close(file);
    return bytes == 0;
}

#endif
