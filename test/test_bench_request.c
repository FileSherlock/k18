#include "../tools/bench_request.h"
#include <stdio.h>
#include <string.h>

static int check(int ok, const char *name)
{
    if (!ok) fprintf(stderr, "FAIL %s\n", name);
    return !ok;
}

int main(void)
{
    char out[512];
    size_t n;
    int head, failed = 0;

    failed |= check(bench_request_build(out, sizeof out, NULL, NULL, NULL, &n, &head) &&
                    !head && n == strlen("GET / HTTP/1.1\r\nHost: x\r\n\r\n") &&
                    !memcmp(out, "GET / HTTP/1.1\r\nHost: x\r\n\r\n", n), "default GET");
    failed |= check(bench_request_build(out, sizeof out, "GET", "/docs/a",
                    "Accept-Encoding: br\\nIf-None-Match: \"tag\"", &n, &head) && !head &&
                    !memcmp(out, "GET /docs/a HTTP/1.1\r\nHost: x\r\nAccept-Encoding: br\r\nIf-None-Match: \"tag\"\r\n\r\n", n),
                    "multiple benchmark headers");
    failed |= check(bench_request_build(out, sizeof out, "HEAD", "/", NULL, &n, &head) && head,
                    "HEAD marker");
    failed |= check(!bench_request_build(out, sizeof out, "POST", "/", NULL, &n, &head),
                    "unsupported method rejected");
    failed |= check(!bench_request_build(out, sizeof out, "GET", "/x\r\nHost: evil", NULL, &n, &head),
                    "request-line injection rejected");
    failed |= check(!bench_request_build(out, sizeof out, "GET", "/", "X: ok\\n", &n, &head),
                    "empty header rejected");
    failed |= check(!bench_request_build(out, 8, NULL, NULL, NULL, &n, &head), "short buffer rejected");
    if (failed) return 1;
    puts("ok   benchmark request formatting and input bounds");
    return 0;
}
