#ifndef LIME_UTILS_RUST_H
#define LIME_UTILS_RUST_H

#include <stddef.h>
#include <stdint.h>

#ifdef LIME_RUST

extern "C"
{

	int lime_rust_features();
	int lime_rust_image(int operation, uint8_t *dest, uint8_t *source, double *params);
	int lime_rust_histogram(const uint8_t *data, int stride, int width, int height, int format, int premultiplied, int *counts);
	int lime_rust_colors(const uint8_t *data, int stride, int width, int height, int format, int premultiplied, int ignoreDark, int *result);
	int lime_rust_hash(int kind, const uint8_t *data, int length, int seed);
	int lime_rust_digest_size();
	void lime_rust_digest_start(uint8_t *memory, int kind);
	void lime_rust_digest_update(uint8_t *memory, const uint8_t *data, int length);
	int lime_rust_digest_finish(uint8_t *memory, uint8_t *result);
	int lime_rust_base64_encode(uint8_t *dest, const uint8_t *source, int length, int links, int padding);
	int lime_rust_base64_decode(uint8_t *dest, const uint8_t *source, int length);
	void lime_rust_resampler_prepare();
	size_t lime_rust_resampler_size(uint32_t channels);
	void *lime_rust_resampler_init(void *memory, uint32_t channels, uint32_t rateIn, uint32_t rateOut);
	void lime_rust_resampler_process(void *memory, const float *input, uint64_t *countIn, float *output, uint64_t *countOut);
	int lime_rust_resampler_set_rate(void *memory, uint32_t rateIn, uint32_t rateOut);
	uint64_t lime_rust_resampler_latency(void *memory, int ofOutput);
	void lime_rust_resampler_reset(void *memory);
	uint32_t lime_rust_resampler_ahead(const void *memory);
	int lime_rust_limiter_size();
	int lime_rust_limiter_latency();
	void lime_rust_limiter_init(void *memory, uint32_t sampleRate, float release);
	void lime_rust_limiter_process(void *memory, float *frames, uint32_t count);
	void lime_rust_limiter_set(void *memory, int enabled, float ceiling);
	float lime_rust_limiter_gain(const void *memory);
	float lime_rust_limiter_peak(void *memory);
}

#else

inline int lime_rust_features() { return 0; }
inline int lime_rust_image(int, uint8_t *, uint8_t *, double *) { return -1; }
inline int lime_rust_histogram(const uint8_t *, int, int, int, int, int, int *) { return 0; }
inline int lime_rust_colors(const uint8_t *, int, int, int, int, int, int, int *) { return 0; }
inline int lime_rust_hash(int, const uint8_t *, int, int) { return 0; }
inline int lime_rust_digest_size() { return 0; }
inline void lime_rust_digest_start(uint8_t *, int) {}
inline void lime_rust_digest_update(uint8_t *, const uint8_t *, int) {}
inline int lime_rust_digest_finish(uint8_t *, uint8_t *) { return 0; }
inline int lime_rust_base64_encode(uint8_t *, const uint8_t *, int, int, int) { return -1; }
inline int lime_rust_base64_decode(uint8_t *, const uint8_t *, int) { return -1; }

#endif

#endif
