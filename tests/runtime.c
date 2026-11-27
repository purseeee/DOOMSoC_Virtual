#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>

#include "build/div_vectors.h"
extern void div_results(unsigned, unsigned, unsigned *);
extern void load_div_results(const unsigned *, unsigned *);
extern unsigned dependent_div(unsigned, unsigned, unsigned);

static volatile unsigned initialized = 0x12345678;
static volatile unsigned zeroed;
#define CHECK(x) do { if (!(x)) { printf("FAIL line %d: %s\n", __LINE__, #x); exit(1); } } while (0)

/* Regression for the load/rem ordering observed in W_CheckNumForName. */
__asm__(".text\n.global probe_load_rem\nprobe_load_rem:\n"
        "lw a3,0(a0)\nlw a4,4(a0)\nremu a5,a1,a3\n"
        "addi a0,a4,0\nret\n");
extern unsigned probe_load_rem(const unsigned *, unsigned);

int main(void) {
    CHECK(initialized == 0x12345678 && zeroed == 0);
    initialized++;
    zeroed = 42;
    CHECK(initialized == 0x12345679 && zeroed == 42);
    errno = EINVAL;
    CHECK(errno == EINVAL);
    char text[40];
    CHECK(snprintf(text, sizeof(text), "%s%02d/%x", "WILV", 3, 42) == 9);
    CHECK(strcmp(text, "WILV03/2a") == 0);
    CHECK(snprintf(text, 4, "abcdef") == 6 && strcmp(text, "abc") == 0);
    unsigned char source[80], dest[80];
    for (int i=0; i<80; ++i) source[i] = i;
    for (int from=0; from<4; ++from)
        for (int to=0; to<4; ++to)
            for (int n=0; n<65; ++n) {
                memset(dest, 0xee, sizeof(dest));
                memcpy(dest+to, source+from, n);
                for (int i=0; i<n; ++i) CHECK(dest[to+i] == source[from+i]);
                CHECK(dest[to+n] == 0xee);
            }
    memcpy(dest, source, 80);
    memmove(dest+3, dest, 60);
    CHECK(memcmp(dest+3, source, 60) == 0);
    memmove(dest, dest+3, 60);
    CHECK(memcmp(dest, source, 60) == 0);
    int value;
    CHECK(sscanf("0x2a", "%i", &value) == 1 && value == 42);
    char *p = malloc(8);
    CHECK(p != NULL);
    strcpy(p, "retain");
    p = realloc(p, 128);
    CHECK(p && strcmp(p, "retain") == 0);
    free(p);
    p = calloc(16, 1);
    CHECK(p != NULL);
    for (int i=0; i<16; ++i) CHECK(p[i] == 0);
    free(p);
    CHECK(fopen("doom2.wad", "rb") == NULL);
    CHECK(fopen("default.cfg", "r") == NULL);
    CHECK(fopen("DOOM1.WAD", "wb") == NULL);
    FILE *a = fopen("DOOM1.WAD", "rb"), *b = fopen("doom1.wad", "rb");
    CHECK(a && b);
    CHECK(fread(text, 1, 4, a) == 4 && memcmp(text, "IWAD", 4) == 0);
    CHECK(ftell(a) == 4 && ftell(b) == 0);
    CHECK(fseek(a, -2, SEEK_END) == 0);
    CHECK(fread(text, 1, 4, a) == 2);
    CHECK(fread(text, 1, 4, a) == 0 && feof(a));
    CHECK(fseek(a, -1, SEEK_SET) != 0);
    CHECK(fclose(a) == 0 && fclose(b) == 0);
    unsigned inputs[] = {1264, 0x10088b80};
    unsigned observed = probe_load_rem(inputs, 0xacd13f00);
    printf("Hardware load/rem diagnostic: expected %x, observed %x\n", inputs[1], observed);
    CHECK(observed == inputs[1]);
    for (unsigned i = 0; i < sizeof(div_vectors)/sizeof(div_vectors[0]); ++i) {
        unsigned actual[4];
        div_results(div_vectors[i].a, div_vectors[i].b, actual);
        for (unsigned j=0; j<4; ++j) CHECK(actual[j] == div_vectors[i].result[j]);
        unsigned operands[] = {div_vectors[i].a, div_vectors[i].b};
        load_div_results(operands, actual);
        for (unsigned j=0; j<4; ++j) CHECK(actual[j] == div_vectors[i].result[j]);
    }
    CHECK(dependent_div(1000, 7, 3) == 47);
    puts("PASS: 2848 hardware DIV/DIVU/REM/REMU cases, load/store hazards and result forwarding");
    puts("PASS: startup, formatting, parsing, allocation and WAD I/O");
    return 0;
}
