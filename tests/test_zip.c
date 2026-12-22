// Tests AssetZip on a PC: test_zip <zip> <name>  prints the unpacked bytes, exit 1 when refused; test_zip --fuzz <zip>
// damages the zip in many ways and must neither crash nor read outside it (build with -fsanitize=address,undefined).
#include "../app/AssetZip.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
	if(argc != 3) return 2;
	int fuzz = !strcmp(argv[1], "--fuzz");
	FILE *f = fopen(fuzz ? argv[2] : argv[1], "rb");
	if(!f) return 2;
	uint8_t *d = malloc(32 << 20), *out;
	size_t n = fread(d, 1, 32 << 20, f), m;
	uint32_t w, h;
	if(!fuzz)
	{
		int refused = AssetZipRead(d, n, argv[2], 4 << 20, &out, &m);
		if(!refused) fwrite(out, 1, m, stdout);
		free(out);
		free(d);
		fclose(f);
		return refused ? 1 : 0;
	}
	srand(1);
	for(int i = 0; i < 100000; i++)
	{
		size_t len = i % 3 ? n : (size_t)rand() % (n + 1);
		uint8_t *c = malloc(len ? len : 1);   // its own block, so that reading past it is caught
		memcpy(c, d, len);
		for(int k = rand() % 8; k >= 0 && len; k--) c[(rand() % 2 || len < 200) ? rand() % len : len - 1 - rand() % 200] = rand();
		if(!AssetZipRead(c, len, "logo.png", 4 << 20, &out, &m)) { AssetPNGSize(out, m, &w, &h); free(out); }
		AssetPNGSize(c, len, &w, &h);
		free(c);
	}
	free(d);
	fclose(f);
	puts("fuzz ok");
	return 0;
}
