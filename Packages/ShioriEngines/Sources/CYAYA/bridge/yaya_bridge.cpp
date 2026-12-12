// Our bridge to YAYA (not upstream): its multi-instance entry points (aya5.cpp), which free the request themselves as
// SHIORI requires, so the caller's buffer is copied first.
#include <cstdlib>
#include <cstring>
#include "CYAYA.h"

extern "C" long multi_load(char *h, long len);
extern "C" char *multi_request(long id, char *h, long *len);
extern "C" int multi_unload(long id);

static char *copy_in(const char *data, long len) {
	char *h = (char *)malloc((size_t)len + 1);
	if (!h) return NULL;
	memcpy(h, data, (size_t)len);
	h[len] = '\0';
	return h;
}

extern "C" long yaya_shiori_load(const char *dir, long len) {
	char *h = copy_in(dir, len);
	return h ? multi_load(h, len) : 0;
}

extern "C" char *yaya_shiori_request(long id, const char *req, long *len) {
	char *h = copy_in(req, *len);
	if (!h) { *len = 0; return NULL; }
	return multi_request(id, h, len);
}

extern "C" int yaya_shiori_unload(long id) {
	return multi_unload(id);
}
