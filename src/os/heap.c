/*
 * The system's allocator keeps what was freed, ready for the next one who asks. After a load that is more
 * than a game asks for again.
 */

#include <stdint.h>

#if defined(__APPLE__)

#include <mach/vm_statistics.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>

#define TRIM_BLOCKS 256
#define TRIM_LARGEST ((size_t)512 << 20)
#define TRIM_SMALLEST ((size_t)1 << 20)

/*
 * macOS keeps every large block that was freed, pages and all, and malloc_zone_pressure_relief leaves
 * them (seen on macOS 27; MallocLargeCache=0 would have to be set before the program starts). So the kept
 * blocks are asked for, largest first, get fresh pages that take no memory until they are written, and
 * go back. A block whose pages are not there was not a kept one: that size is through.
 */
uint64_t visu_heap_trim(void)
{
    void *held[TRIM_BLOCKS];
    int count = 0;
    uint64_t given = 0;
    size_t page = (size_t)getpagesize();
    for (size_t size = TRIM_LARGEST; size >= TRIM_SMALLEST; size /= 2) {
        while (count < TRIM_BLOCKS) {
            char *block = (char *)malloc(size);
            if (block == NULL) {
                break;
            }
            held[count] = block;
            count++;
            char *from = (char *)(((uintptr_t)block + page - 1) & ~(uintptr_t)(page - 1));
            size_t bytes = (size_t)(block + size - from) & ~(page - 1);
            char core = 0;
            if (mincore(from, 1, &core) != 0 || (core & MINCORE_INCORE) == 0) {
                break;
            }
            void *fresh = mmap(from, bytes, PROT_READ | PROT_WRITE, MAP_FIXED | MAP_ANON | MAP_PRIVATE, VM_MAKE_TAG(VM_MEMORY_MALLOC_LARGE), 0);
            if (fresh == MAP_FAILED) {
                break;
            }
            given += bytes;
        }
    }
    for (int i = 0; i < count; i++) {
        free(held[i]);
    }
    return given;
}

#elif defined(_WIN32)

#include <malloc.h>

uint64_t visu_heap_trim(void)
{
    _heapmin();
    return 0;
}

#elif defined(__GLIBC__)

#include <malloc.h>

uint64_t visu_heap_trim(void)
{
    malloc_trim(0);
    return 0;
}

#else

uint64_t visu_heap_trim(void)
{
    return 0;
}

#endif
