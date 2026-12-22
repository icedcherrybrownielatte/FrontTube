#include "AssetZip.h"
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

static uint32_t u16(const uint8_t *p) { return p[0] | (uint32_t)p[1] << 8; }
static uint32_t u32(const uint8_t *p) { return u16(p) | u16(p + 2) << 16; }

// Offsets in the file are 32 bit and so is size_t on the TV: sums are made in 64 bit.
int AssetZipRead(const uint8_t *zip, size_t length, const char *name, size_t max, uint8_t **out, size_t *outLength)
{
	*out = NULL;
	*outLength = 0;
	if(!zip || length < 22) return -1;
	// The end record: at the end, before a comment of up to 65535 bytes.
	size_t lowest = length > 22 + 65535 ? length - 22 - 65535 : 0, end = length - 22;
	while(u32(zip + end) != 0x06054b50) { if(end == lowest) return -1; end--; }
	uint32_t count = u16(zip + end + 10);
	uint64_t at = u32(zip + end + 16);
	size_t want = strlen(name);
	for(uint32_t i = 0; i < count; i++)
	{
		if(at + 46 > length || u32(zip + at) != 0x02014b50) return -1;
		const uint8_t *e = zip + at;
		uint32_t flags = u16(e + 8), method = u16(e + 10), crc = u32(e + 16), packed = u32(e + 20), size = u32(e + 24);
		uint32_t nameLength = u16(e + 28);
		uint64_t local = u32(e + 42), next = at + 46 + nameLength + u16(e + 30) + u16(e + 32);
		if(next > length) return -1;
		const char *n = (const char *)e + 46;
		at = next;
		if(nameLength >= 9 && !memcmp(n, "__MACOSX/", 9)) continue;   // the Mac's extra files carry the same names
		if(nameLength < want || memcmp(n + nameLength - want, name, want)) continue;
		if(nameLength > want && n[nameLength - want - 1] != '/' && n[nameLength - want - 1] != '\\') continue;
		if((flags & 1) || size == 0 || size > max || (method != 0 && method != 8)) return -1;
		if(local + 30 > length || u32(zip + local) != 0x04034b50) return -1;
		uint64_t data = local + 30 + u16(zip + local + 26) + u16(zip + local + 28);
		if(data + packed > length) return -1;
		uint8_t *b = malloc(size);
		if(!b) return -1;
		int ok = 0;
		if(method == 0) { ok = packed == size; if(ok) memcpy(b, zip + data, size); }
		else
		{
			z_stream z;
			memset(&z, 0, sizeof(z));
			z.next_in = (Bytef *)(zip + data);
			z.avail_in = packed;
			z.next_out = b;
			z.avail_out = size;
			if(inflateInit2(&z, -15) == Z_OK)
			{
				ok = inflate(&z, Z_FINISH) == Z_STREAM_END && z.total_out == size;
				inflateEnd(&z);
			}
		}
		if(!ok || crc32(0, b, size) != crc) { free(b); return -1; }
		*out = b;
		*outLength = size;
		return 0;
	}
	return -1;
}

int AssetPNGSize(const uint8_t *png, size_t length, uint32_t *width, uint32_t *height)
{
	static const uint8_t head[16] = {0x89, 'P', 'N', 'G', 13, 10, 26, 10, 0, 0, 0, 13, 'I', 'H', 'D', 'R'};
	if(!png || length < 33 || memcmp(png, head, 16)) return -1;
	const uint8_t *p = png + 16;
	*width = (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
	*height = (uint32_t)p[4] << 24 | p[5] << 16 | p[6] << 8 | p[7];
	return *width && *height ? 0 : -1;
}
