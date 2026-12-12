#include "CLzma.h"
#include <stdlib.h>
#include "../vendor/LzmaDec.h"

static void *alloc(ISzAllocPtr p, size_t size) { (void)p; return malloc(size); }
static void release(ISzAllocPtr p, void *address) { (void)p; free(address); }
static const ISzAlloc allocator = { alloc, release };

int clzma_decode_zip_entry(const uint8_t *src, size_t srcLen, uint8_t *dst, size_t dstLen) {
    // The zip format's LZMA header: version (2 bytes), then the size of the properties (2 bytes, little-endian, 5)
    if (srcLen < 4) return -1;
    size_t propsSize = (size_t)src[2] | ((size_t)src[3] << 8);
    if (propsSize != LZMA_PROPS_SIZE || srcLen < 4 + propsSize) return -1;
    const uint8_t *props = src + 4;
    const uint8_t *stream = props + propsSize;
    SizeT inLen = (SizeT)(srcLen - 4 - propsSize), outLen = (SizeT)dstLen;
    ELzmaStatus status;
    // The stream may or may not end with a marker (bit 1 of the entry's flags); the size is known either way
    SRes res = LzmaDecode(dst, &outLen, stream, &inLen, props, (unsigned)propsSize, LZMA_FINISH_ANY, &status, &allocator);
    if (res != SZ_OK || outLen != dstLen) return -1;
    return 0;
}
