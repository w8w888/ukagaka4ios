// Our bridge to Kawari (not upstream). Replaces upstream shiori/shiori.cpp, whose load/request/unload keep one
// global instance and clash with the other engines' names; this calls Kawari's instance factory directly.
#include "config.h"
#include "shiori/kawari_shiori.h"
#include <cstdlib>
#include <cstring>
#include <string>
#include "CKawari.h"

static char *copy_out(const std::string &s, long *len) {
	*len = (long)s.size();
	char *out = (char *)malloc(s.size() + 1);
	if (!out) { *len = 0; return NULL; }
	memcpy(out, s.data(), s.size());
	out[s.size()] = '\0';
	return out;
}

extern "C" long kawari_shiori_load(const char *dir, long len) {
	return (long)TKawariShioriFactory::GetFactory().CreateInstance(std::string(dir, (size_t)len));
}

extern "C" char *kawari_shiori_request(long id, const char *req, long *len) {
	if (id <= 0) { *len = 0; return NULL; }
	std::string res = TKawariShioriFactory::GetFactory().RequestInstance((unsigned int)id, std::string(req, (size_t)*len));
	return copy_out(res, len);
}

extern "C" int kawari_shiori_unload(long id) {
	return TKawariShioriFactory::GetFactory().DisposeInstance((unsigned int)id) ? 1 : 0;
}
