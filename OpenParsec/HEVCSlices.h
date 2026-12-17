#pragma once

#include <stddef.h>
#include <stdint.h>
#include <string.h>

// Index of the next 00 00 01 at or after `from`, or `size` if there is none.
static inline size_t hevc_next_start_code(const uint8_t *data, size_t size, size_t from) {
	for (size_t i = from; i + 3 <= size; i++) {
		if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) return i;
	}
	return size;
}

// Collects the slices in `data`, an Annex B byte stream, as NAL units with a 4-byte big-endian length in front.
// Anything that is not a slice is left out, and a slice that starts another picture ends the search. Returns the bytes needed; writes them only when `out` is not NULL.
static inline size_t hevc_collect_slices(const uint8_t *data, size_t size, uint8_t *out, int *count) {
	size_t total = 0;
	*count = 0;
	size_t start = hevc_next_start_code(data, size, 0);
	while (start < size) {
		size_t nal = start + 3;
		size_t next = hevc_next_start_code(data, size, nal);
		size_t end = next;
		// a NAL unit never ends in 00, so these belong to the next start code or are padding
		while (end > nal && data[end - 1] == 0) end--;
		size_t length = end - nal;
		if (length > 2 && ((data[nal] >> 1) & 0x3f) < 32) {
			if (data[nal + 2] & 0x80) break; // first_slice_segment_in_pic_flag
			if (out) {
				out[total] = (uint8_t)(length >> 24);
				out[total + 1] = (uint8_t)(length >> 16);
				out[total + 2] = (uint8_t)(length >> 8);
				out[total + 3] = (uint8_t)length;
				memcpy(out + total + 4, data + nal, length);
			}
			total += 4 + length;
			(*count)++;
		}
		start = next;
	}
	return total;
}
