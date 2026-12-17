// The SDK passes only the first slice of each H.265 picture to VideoToolbox. Recent NVIDIA GPUs split a 4K picture
// into two slices, so the hardware decoder gets half a picture and fails, which the SDK reports as -14
// (DECODE_ERR_DECODE). This wraps two function pointers inside the SDK: its decode function, to learn where the whole
// packet is, and its call to VTDecompressionSessionDecodeFrame, to add the slices that were left out.

#include "ParsecHEVCPatch.h"

#include <os/log.h>

#if defined(__arm64__) && !defined(__arm64e__)

#include "HEVCSlices.h"

#include <CoreMedia/CoreMedia.h>
#include <VideoToolbox/VideoToolbox.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>

// The offsets are those of the arm64 slice of the SDK binary with this LC_UUID, the one in Frameworks/.
static const uint8_t sdk_uuid[16] = { 0xe0, 0xb7, 0xc0, 0xa4, 0x7c, 0x65, 0x3c, 0x9a, 0xbf, 0x38, 0x84, 0x04, 0x66, 0xc0, 0xd5, 0xbd };
#define DECODE_FUNCTION_OFFSET 0x82b7c
#define DECODE_POINTER_OFFSET 0xacf08

typedef int (*decode_frame_fn)(void *ctx, uint8_t *packet, int size, void *a, void *b, void *nal_config);

static decode_frame_fn sdk_decode_frame;
static _Thread_local const uint8_t *current_packet;
static _Thread_local size_t current_size;
static _Thread_local CMFormatDescriptionRef logged_format;

static int decode_frame(void *ctx, uint8_t *packet, int size, void *a, void *b, void *nal_config) {
	current_packet = packet;
	current_size = size > 0 ? (size_t)size : 0;
	int status = sdk_decode_frame(ctx, packet, size, a, b, nal_config);
	current_packet = NULL;
	current_size = 0;
	return status;
}

// A sample with every slice of the picture, or NULL if `sample` already has them all.
static CMSampleBufferRef copy_complete_sample(CMSampleBufferRef sample) {
	CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(sample);
	CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
	if (!current_packet || !format || !block || CMFormatDescriptionGetMediaSubType(format) != kCMVideoCodecType_HEVC) return NULL;

	// the SDK's block points into the packet, so whatever follows it there was left out
	size_t contiguous = 0, length = 0;
	char *pointer = NULL;
	if (CMBlockBufferGetDataPointer(block, 0, &contiguous, &length, &pointer) != noErr || contiguous != length) return NULL;
	const uint8_t *first = (const uint8_t *)pointer;
	const uint8_t *packet_end = current_packet + current_size;
	if (first < current_packet || first > packet_end || length > (size_t)(packet_end - first)) return NULL;
	const uint8_t *rest = first + length;
	size_t rest_size = (size_t)(packet_end - rest);

	int count = 0;
	size_t extra = hevc_collect_slices(rest, rest_size, NULL, &count);
	if (logged_format != format) {
		logged_format = format;
		os_log(OS_LOG_DEFAULT, "[hevc] packet %zu bytes, first slice %zu, %d more slices", current_size, length, count);
	}
	if (count == 0) return NULL;

	size_t total = length + extra;
	CMBlockBufferRef joined = NULL;
	CMSampleBufferRef result = NULL;
	char *out = NULL;
	if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, total, kCFAllocatorDefault, NULL, 0, total,
	                                       kCMBlockBufferAssureMemoryNowFlag, &joined) == noErr
		&& CMBlockBufferGetDataPointer(joined, 0, NULL, NULL, &out) == noErr) {
		memcpy(out, first, length);
		hevc_collect_slices(rest, rest_size, (uint8_t *)out + length, &count);
		if (CMSampleBufferCreate(kCFAllocatorDefault, joined, true, NULL, NULL, format, 1, 0, NULL, 1, &total, &result) != noErr) result = NULL;
	}
	if (joined) CFRelease(joined);
	return result;
}

static OSStatus decode_sample(VTDecompressionSessionRef session, CMSampleBufferRef sample, VTDecodeFrameFlags flags,
                              void *source, VTDecodeInfoFlags *info) {
	CMSampleBufferRef complete = copy_complete_sample(sample);
	OSStatus status = VTDecompressionSessionDecodeFrame(session, complete ? complete : sample, flags, source, info);
	if (complete) CFRelease(complete);
	return status;
}

// The SDK's own pointer to an imported function.
static void **find_import(const struct mach_header_64 *header, intptr_t slide, const char *name) {
	const struct segment_command_64 *linkedit = NULL;
	const struct symtab_command *symtab = NULL;
	const struct dysymtab_command *dysymtab = NULL;
	const uint8_t *command = (const uint8_t *)(header + 1);
	for (uint32_t i = 0; i < header->ncmds; i++, command += ((const struct load_command *)command)->cmdsize) {
		uint32_t cmd = ((const struct load_command *)command)->cmd;
		if (cmd == LC_SEGMENT_64 && strcmp(((const struct segment_command_64 *)command)->segname, SEG_LINKEDIT) == 0) linkedit = (const void *)command;
		if (cmd == LC_SYMTAB) symtab = (const void *)command;
		if (cmd == LC_DYSYMTAB) dysymtab = (const void *)command;
	}
	if (!linkedit || !symtab || !dysymtab) return NULL;
	const uint8_t *file = (const uint8_t *)(slide + (intptr_t)(linkedit->vmaddr - linkedit->fileoff));
	const struct nlist_64 *symbols = (const void *)(file + symtab->symoff);
	const char *strings = (const char *)(file + symtab->stroff);
	const uint32_t *indirect = (const void *)(file + dysymtab->indirectsymoff);

	command = (const uint8_t *)(header + 1);
	for (uint32_t i = 0; i < header->ncmds; i++, command += ((const struct load_command *)command)->cmdsize) {
		const struct segment_command_64 *segment = (const void *)command;
		if (segment->cmd != LC_SEGMENT_64 || strcmp(segment->segname, SEG_DATA) != 0) continue;
		const struct section_64 *section = (const void *)(segment + 1);
		for (uint32_t j = 0; j < segment->nsects; j++, section++) {
			if ((section->flags & SECTION_TYPE) != S_LAZY_SYMBOL_POINTERS) continue;
			void **pointers = (void **)(slide + (intptr_t)section->addr);
			for (size_t k = 0; k < section->size / sizeof(void *); k++) {
				uint32_t symbol = indirect[section->reserved1 + k];
				if (symbol & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) continue;
				if (strcmp(strings + symbols[symbol].n_un.n_strx, name) == 0) return &pointers[k];
			}
		}
	}
	return NULL;
}

static int is_known_sdk(const struct mach_header_64 *header) {
	const uint8_t *command = (const uint8_t *)(header + 1);
	for (uint32_t i = 0; i < header->ncmds; i++, command += ((const struct load_command *)command)->cmdsize) {
		const struct uuid_command *uuid = (const void *)command;
		if (uuid->cmd == LC_UUID) return memcmp(uuid->uuid, sdk_uuid, sizeof sdk_uuid) == 0;
	}
	return 0;
}

static const char *install(void) {
	for (uint32_t i = 0; i < _dyld_image_count(); i++) {
		const char *path = _dyld_get_image_name(i);
		if (!path || !strstr(path, "/ParsecSDK.framework/ParsecSDK")) continue;
		const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
		intptr_t slide = _dyld_get_image_vmaddr_slide(i);
		if (!is_known_sdk(header)) return "off, different SDK build";
		void **decode_pointer = (void **)(slide + DECODE_POINTER_OFFSET);
		void *expected = (void *)(slide + DECODE_FUNCTION_OFFSET);
		void **import = find_import(header, slide, "_VTDecompressionSessionDecodeFrame");
		if (*decode_pointer != expected || !import) return "off, SDK layout not as expected";
		sdk_decode_frame = (decode_frame_fn)expected;
		*decode_pointer = (void *)decode_frame;
		*import = (void *)decode_sample;
		return "on";
	}
	return "off, SDK not loaded";
}

void parsec_hevc_patch_install(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		// os_log skips evaluating its arguments when logging is off
		const char *state = install();
		os_log(OS_LOG_DEFAULT, "[hevc] multi-slice patch %{public}s", state);
	});
}

#else

void parsec_hevc_patch_install(void) {}

#endif
