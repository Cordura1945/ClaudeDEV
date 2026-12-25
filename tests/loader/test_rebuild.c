/* Set up like Foundry's tests/test_tl_throw.c. */
#include <CoreFoundation/CoreFoundation.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "henge-ios-jit.h"
#include "henge-tl.h"
#include "jit_region.h"

static HvJitRegion jit;
static HengeDualMapping mapping;
_Atomic int henge_tl_ran;
void henge_ios_release_high_room(void) {}
void henge_tool_print(void) {}
void henge_tool_debug_print(void) {}
void henge_tool_swift(void) {}
/* Swift parts of the app, not used here. */
void *henge_tool_read_line(void) { return NULL; }
void *henge_tool_swift_args(int argc, const char *const *argv) { (void)argc, (void)argv; return NULL; }
int henge_vm_state(void) { return 0; }
HengeDualMapping *henge_ios_jit_get_mapping(void) { return &mapping; }
static char said[4096];
static size_t nsaid;
static void output(void *c, const char *p, size_t n) {
    (void)c;
    if (nsaid + n < sizeof said) memcpy(said + nsaid, p, n), nsaid += n, said[nsaid] = 0;
}
static void drawn(const char *b, size_t n) { (void)b, (void)n; }
static void open_url(const char *u) { (void)u; }
static void ended(int code) { (void)code; }
static int failures;
static char **args;

/* Builds of one program, each put at the same path and run there, as a project's tests are: test_rebuild HELLO PATH BUILD... */
static int count;
static void *tests(void *x) {
    (void)x;
    for (int i = 3; i < count; i++) {
        unlink(args[2]);
        char cp[4096], want[64];
        snprintf(cp, sizeof cp, "/bin/cp '%s' '%s'", args[i], args[2]);
        if (system(cp)) exit(2);
        snprintf(want, sizeof want, "build %d ok", i - 2);
        for (int again = 0; again < 2; again++) {
            const char *argv[] = {args[2], NULL}, *env[] = {NULL};
            nsaid = 0, said[0] = 0;
            int rc = henge_tl_tool_run(args[2], 1, argv, env, "/private/tmp", output, NULL);
            int ok = rc == 0 && strstr(said, want);
            fprintf(stderr, "%s %s, run %d: %d %s\n", ok ? "ok  " : "FAIL", want, again + 1, rc, ok ? "" : said);
            failures += !ok;
        }
    }
    fprintf(stderr, "rebuild: %d failures\n", failures);
    fflush(stderr);
    _exit(failures != 0);
}
int main(int argc, char **argv) {
    if (argc < 3) return 2;
    args = argv, count = argc;
    setenv("HV_JIT_SPLIT", "1", 1); /* the iOS shape */
    if (hv_jit_region_open(&jit, (size_t)1200 << 20)) { fprintf(stderr, "no JIT region\n"); return 2; }
    mapping = (HengeDualMapping){.rx_addr = (uint8_t *)jit.base, .rw_addr = (uint8_t *)jit.base + jit.rw_diff, .size = jit.capacity * 4};
    char err[512] = "";
    const char *a[] = {NULL};
    if (henge_tl_term_start(argv[1], a, a, NULL, 80, 40, drawn, open_url, ended, err, sizeof err)) { fprintf(stderr, "%s\n", err); return 1; }
    sleep(1);
    pthread_t t;
    pthread_create(&t, NULL, tests, NULL);
    CFRunLoopRun();
}
