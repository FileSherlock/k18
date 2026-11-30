#ifndef K18_BENCH_REQUEST_H
#define K18_BENCH_REQUEST_H

#include <stddef.h>

int bench_request_build(char *out, size_t cap, const char *method, const char *path,
                        const char *headers, size_t *length, int *is_head);

#endif
