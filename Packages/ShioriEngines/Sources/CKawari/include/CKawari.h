// Kawari, a ghost dictionary engine (SHIORI), callable from Swift. Our own code, not upstream: see bridge/.
//
// SHIORI as the desktop baseware uses it, with several ghosts at once:
//   kawari_shiori_load(dir, len)            loads the ghost whose dictionary is in dir (its ghost/master folder, UTF-8,
//                                         ending in "/"). Returns an instance id, 0 if it failed.
//   kawari_shiori_request(id, req, &len)    sends one SHIORI request (len bytes; len is set to the response's length).
//                                         Returns the response, which the caller frees with free(); NULL if the id
//                                         isn't loaded.
//   kawari_shiori_unload(id)                saves the ghost's data and unloads it. Returns 1 on success.
// The caller keeps ownership of dir and req. Calls aren't thread-safe: make one call at a time.
#ifndef UKAGAKA_Kawari_H
#define UKAGAKA_Kawari_H

#ifdef __cplusplus
extern "C" {
#endif

long kawari_shiori_load(const char *dir, long len);
char *kawari_shiori_request(long id, const char *req, long *len);
int kawari_shiori_unload(long id);

#ifdef __cplusplus
}
#endif

#endif
