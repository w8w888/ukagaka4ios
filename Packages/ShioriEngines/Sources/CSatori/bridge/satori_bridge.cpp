// Our bridge to Satori (not upstream): its multi-instance entry points (SakuraDLLHost.cpp), which free the request
// themselves as SHIORI requires, so the caller's buffer is copied first.
#include <cstdlib>
#include <cstring>
#include "CSatori.h"

extern "C" int satori_load(char *i_data, long i_data_len);
extern "C" char *satori_request(int id, char *i_data, long *io_data_len);
extern "C" int satori_unload(int id);

static char *copy_in(const char *data, long len) {
	char *h = (char *)malloc((size_t)len + 1);
	if (!h) return NULL;
	memcpy(h, data, (size_t)len);
	h[len] = '\0';
	return h;
}

extern "C" long satori_shiori_load(const char *dir, long len) {
	char *h = copy_in(dir, len);
	return h ? satori_load(h, len) : 0;
}

extern "C" char *satori_shiori_request(long id, const char *req, long *len) {
	char *h = copy_in(req, *len);
	if (!h) { *len = 0; return NULL; }
	return satori_request((int)id, h, len);
}

extern "C" int satori_shiori_unload(long id) {
	return satori_unload((int)id);
}
