// AssetZip: one file out of a zip held in memory. Plain C, so it can be tested on a PC (tests/test_zip.c).
#ifndef ASSETZIP_H
#define ASSETZIP_H
#include <stddef.h>
#include <stdint.h>

// The entry whose name (folders ignored) is `name`, unpacked into a malloc'ed buffer. 0 when it was found and is whole
// (size and CRC match); -1 when it is missing, encrypted, damaged or larger than max.
int AssetZipRead(const uint8_t *zip, size_t length, const char *name, size_t max, uint8_t **out, size_t *outLength);

// Width and height from a PNG's header; 0 when it is a PNG.
int AssetPNGSize(const uint8_t *png, size_t length, uint32_t *width, uint32_t *height);
#endif
