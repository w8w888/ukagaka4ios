// Plugins (SAORI) built into the app: iOS can't load a ghost's plugin DLLs, so before an engine tries to, it asks here
// whether the app has its own version of that plugin (by file name, e.g. "saori_cpuid.dll"), and sends that
// plugin's requests here instead. The Swift host (SaoriBuiltins) sets the one function that answers.
#ifndef UKAGAKA_SAORI_BUILTIN_H
#define UKAGAKA_SAORI_BUILTIN_H

#ifdef __cplusplus
extern "C" {
#endif

/// Answers a request (UTF-8 SAORI/1.0 text) for the plugin `name` (the file's name, lowercased, no folder), as a
/// malloc'd UTF-8 response the caller frees. With `request` NULL, a non-NULL answer means the plugin is built in.
typedef char *(*ukagaka_saori_function)(const char *name, const char *request);

void ukagaka_saori_set(ukagaka_saori_function function);
/// Whether a plugin file (any path, either slash) is built in
int ukagaka_saori_supports(const char *path);
/// A built-in plugin's response (malloc'd, for the caller to free), or NULL
char *ukagaka_saori_request(const char *path, const char *request);

#ifdef __cplusplus
}
#endif
#endif
