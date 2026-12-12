// The LZMA decoder of the LZMA SDK (vendor/, public domain), for zip entries stored with method 14 (LZMA), which
// some ghosts' .nar files use (Taromati2's). ZIPFoundation reads only stored and deflated entries.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Decodes one zip LZMA entry's data (`src`: the 4-byte LZMA header of the zip format, the 5 property bytes, then the
/// stream) into `dst`, which holds exactly the entry's uncompressed size. Returns 0 when all of `dst` was filled.
int clzma_decode_zip_entry(const uint8_t *src, size_t srcLen, uint8_t *dst, size_t dstLen);

#ifdef __cplusplus
}
#endif
