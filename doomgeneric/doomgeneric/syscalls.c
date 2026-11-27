/* Bare-metal services. Picolibc supplies formatting, parsing and allocation. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <strings.h>
#include <errno.h>
#include <sys/types.h>

#define WAD_BASE ((const unsigned char *)0x13000000)
#define WAD_SIZE (*(volatile uint32_t *)0x30000010)

static int uart_put(char c, FILE *stream)
{
    (void)stream;
    *(volatile uint8_t *)0x3000000c = (uint8_t)c;
    return (unsigned char)c;
}
static FILE console = FDEV_SETUP_STREAM(uart_put, NULL, NULL, _FDEV_SETUP_WRITE);
FILE *const stdout = &console;
FILE *const stderr = &console;
FILE *const stdin = NULL;

void _exit(int status)
{
    *(volatile uint32_t *)0x30000014 = (uint32_t)status;
    for (;;) {}
}

typedef struct { size_t position; } wad_stream;
static ssize_t wad_read(void *cookie, void *buffer, size_t count)
{
    wad_stream *file = cookie;
    size_t available = file->position < WAD_SIZE ? WAD_SIZE - file->position : 0;
    if (count > available) count = available;
    memcpy(buffer, WAD_BASE + file->position, count);
    file->position += count;
    return count;
}
static off_t wad_seek(void *cookie, off_t offset, int whence)
{
    wad_stream *file = cookie;
    int64_t base;
    if (whence == SEEK_SET) base = 0;
    else if (whence == SEEK_CUR) base = file->position;
    else if (whence == SEEK_END) base = WAD_SIZE;
    else { errno = EINVAL; return -1; }
    int64_t position = base + offset;
    if (position < 0 || position > INT32_MAX) { errno = EINVAL; return -1; }
    file->position = (size_t)position;
    return (off_t)position;
}
static int wad_close(void *cookie) { free(cookie); return 0; }

FILE *fopen(const char *path, const char *mode)
{
    const char *name = strrchr(path, '/');
    name = name ? name + 1 : path;
    if (strcasecmp(name, "DOOM1.WAD") != 0) { errno = ENOENT; return NULL; }
    if (strcmp(mode, "r") && strcmp(mode, "rb")) { errno = EROFS; return NULL; }
    wad_stream *file = calloc(1, sizeof(*file));
    if (!file) return NULL;
    FILE *stream = funopen(file, wad_read, NULL, wad_seek, wad_close);
    if (!stream) free(file);
    return stream;
}
int mkdir(const char *path, mode_t mode) { (void)path; (void)mode; errno = EROFS; return -1; }
int remove(const char *path) { (void)path; errno = EROFS; return -1; }
int rename(const char *from, const char *to) { (void)from; (void)to; errno = EROFS; return -1; }
int system(const char *command) { (void)command; return -1; }

/* This CPU has no misaligned word loads. The packaged libc memcpy aligns
 * only the destination, so provide a version safe for packed WAD records. */
void *memcpy(void *destination, const void *source, size_t count)
{
    unsigned char *d = destination;
    const unsigned char *s = source;
    if ((((uintptr_t)d | (uintptr_t)s) & 3) == 0) {
        while (count >= 4) {
            *(uint32_t *)d = *(const uint32_t *)s;
            d += 4; s += 4; count -= 4;
        }
    }
    while (count--) *d++ = *s++;
    return destination;
}
void *memmove(void *destination, const void *source, size_t count)
{
    unsigned char *d = destination;
    const unsigned char *s = source;
    if ((uintptr_t)d <= (uintptr_t)s) return memcpy(destination, source, count);
    while (count) { --count; d[count] = s[count]; }
    return destination;
}
