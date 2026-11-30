/* Verify the host-visible assembly internet checksum against a byte-wise reference. */
#include "asm.h"
#include <stdint.h>

extern unsigned char csum(void);

static uint16_t reference(const unsigned char *p, unsigned n)
{
    uint32_t sum = 0;
    for (unsigned i = 0; i < n; i += 2) {
        uint16_t word = p[i];
        if (i + 1 < n) word |= (uint16_t)p[i + 1] << 8;
        sum += word;
        sum = (sum & 0xffff) + (sum >> 16);
    }
    while (sum >> 16) sum = (sum & 0xffff) + (sum >> 16);
    return (uint16_t)~sum;
}

static uint16_t checksum(unsigned char *p, unsigned n)
{
    unsigned result = 0, discard = 0;
    ASMCALL(csum, "+a"(result), "+S"(p), "+c"(n), "+d"(discard));
    return (uint16_t)result;
}

int main(void)
{
    unsigned char *p = mmap((void *)0x200000, 4096, PROT_READ | PROT_WRITE,
                            MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (p != (void *)0x200000) {
        perror("mmap");
        return 1;
    }

    for (unsigned i = 0; i < 4096; i++) p[i] = (unsigned char)(i * 73 + (i >> 3) + 19);
    for (unsigned n = 1; n <= 2048; n++) {
        unsigned char pad = p[n];
        if (n & 1) p[n] = 0;
        uint16_t got = checksum(p, n), want = reference(p, n);
        p[n] = pad;
        if (got != want) {
            fprintf(stderr, "csum length %u: got %04x, want %04x\n", n, got, want);
            return 1;
        }
    }

    if (checksum(p, 0) != 0xffff) {
        fputs("csum zero-length case failed\n", stderr);
        return 1;
    }

    p[0] = 0xff; p[1] = 0xff; p[2] = 0x01; p[3] = 0x00; p[4] = 0;
    if (checksum(p, 4) != 0xfffe || checksum(p, 3) != reference(p, 3)) {
        fputs("csum carry or padded odd-byte case failed\n", stderr);
        return 1;
    }

    puts("ok   csum empty, odd/even lengths, carry wraparound, and padded tail");
    return 0;
}
