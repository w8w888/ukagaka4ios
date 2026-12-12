#include "saori_builtin.h"
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

static ukagaka_saori_function answer = NULL;

void ukagaka_saori_set(ukagaka_saori_function function) { answer = function; }

/// The file's name without its folder, lowercased (malloc'd)
static char *file_name(const char *path) {
    const char *name = path;
    for (const char *p = path; *p; p++) if (*p == '/' || *p == '\\') name = p + 1;
    char *out = strdup(name);
    for (char *p = out; p && *p; p++) *p = (char)tolower((unsigned char)*p);
    return out;
}

int ukagaka_saori_supports(const char *path) {
    if (!answer || !path) return 0;
    char *name = file_name(path);
    char *reply = answer(name, NULL);
    free(name);
    if (!reply) return 0;
    free(reply);
    return 1;
}

char *ukagaka_saori_request(const char *path, const char *request) {
    if (!answer || !path || !request) return NULL;
    char *name = file_name(path);
    char *reply = answer(name, request);
    free(name);
    return reply;
}
