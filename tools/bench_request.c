#include "bench_request.h"
#include <string.h>

static int append(char *out, size_t cap, size_t *used, const char *data, size_t len)
{
    if (*used >= cap || len > cap - *used - 1) return 0;
    memcpy(out + *used, data, len);
    *used += len;
    out[*used] = 0;
    return 1;
}

static int token(unsigned char c)
{
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           strchr("!#$%&'*+-.^_`|~", c) != NULL;
}

int bench_request_build(char *out, size_t cap, const char *method, const char *path,
                        const char *headers, size_t *length, int *is_head)
{
    size_t used = 0;
    const char *p;
    int colon = 0, line_start = 1;

    if (!out || cap == 0 || !length || !is_head) return 0;
    if (!method) method = "GET";
    if (!path) path = "/";
    if (strcmp(method, "GET") && strcmp(method, "HEAD")) return 0;
    if (path[0] != '/') return 0;
    for (p = path; *p; p++)
        if ((unsigned char)*p <= ' ' || (unsigned char)*p == 0x7f) return 0;

    static const char first_headers[] = " HTTP/1.1\r\nHost: x\r\n";
    if (!append(out, cap, &used, method, strlen(method)) ||
        !append(out, cap, &used, " ", 1) ||
        !append(out, cap, &used, path, strlen(path)) ||
        !append(out, cap, &used, first_headers, sizeof first_headers - 1)) return 0;

    for (p = headers ? headers : ""; *p; p++) {
        unsigned char c = (unsigned char)*p;
        if (c == '\\' && p[1] == 'n') {
            if (line_start || !colon || !append(out, cap, &used, "\r\n", 2)) return 0;
            p++;
            line_start = 1;
            colon = 0;
            continue;
        }
        if (c == '\r' || c == '\n' || c == 0x7f || (c < 0x20 && c != '\t')) return 0;
        if (line_start) {
            if (c == ':') return 0;
            if (c == ':') colon = 1;
            else if (!token(c)) return 0;
            line_start = 0;
        } else if (!colon && c == ':') {
            colon = 1;
        } else if (!colon && !token(c)) {
            return 0;
        }
        if (!append(out, cap, &used, (const char *)p, 1)) return 0;
    }
    if ((!line_start && !colon) || (headers && *headers && line_start)) return 0;
    if (!append(out, cap, &used, "\r\n", 2)) return 0;
    *length = used;
    *is_head = !strcmp(method, "HEAD");
    return 1;
}
