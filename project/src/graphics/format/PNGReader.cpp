#include <graphics/format/PNGReader.h>
#include <graphics/utils/ImageDataUtil.h>
#include <hx/CFFI.h>
#include <libdeflate.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <algorithm>
#include <utility>
#include <vector>

#if defined(__SSE2__) || defined(_M_X64) || (defined(_M_IX86_FP) && _M_IX86_FP >= 2)
#define LIME_PNG_SSE2
#include <emmintrin.h>
#elif defined(__ARM_NEON) || defined(__ARM_NEON__) || defined(_M_ARM64)
#define LIME_PNG_NEON
#include <arm_neon.h>
#endif

namespace lime
{

	namespace
	{

		const int BLOCKING_PIXELS = 256 * 256;
		const size_t BLOCKING_LENGTH = 8192;

		inline uint32_t readU32(const unsigned char *p)
		{
			return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
		}

		inline void writeU32(unsigned char *p, uint32_t v)
		{
			p[0] = (unsigned char)(v >> 24);
			p[1] = (unsigned char)(v >> 16);
			p[2] = (unsigned char)(v >> 8);
			p[3] = (unsigned char)v;
		}

		inline uint32_t chunkName(const char *name)
		{
			return readU32((const unsigned char *)name);
		}

		inline unsigned char paeth(int a, int b, int c)
		{
			int pa = abs(b - c);
			int pb = abs(a - c);
			int pc = abs(a + b - c - c);

			if (pa <= pb && pa <= pc)
			{
				return (unsigned char)a;
			}

			return (unsigned char)(pb <= pc ? b : c);
		}

		template <int SIZE>
		inline uint32_t loadPixel(const unsigned char *p)
		{
			uint32_t v = 0;
			memcpy(&v, p, SIZE);
			return v;
		}

		inline void storePixel(unsigned char *p, uint32_t v)
		{
			memcpy(p, &v, 4);
		}

		inline uint32_t opaqueMask()
		{
			const unsigned char bytes[4] = {0, 0, 0, 255};
			uint32_t v;
			memcpy(&v, bytes, 4);
			return v;
		}

		void rowUp(const unsigned char *src, const unsigned char *prev, unsigned char *dst, size_t bytes)
		{
			size_t i = 0;

#if defined(LIME_PNG_SSE2)
			for (; i + 16 <= bytes; i += 16)
			{
				__m128i sum = _mm_add_epi8(_mm_loadu_si128((const __m128i *)(src + i)), _mm_loadu_si128((const __m128i *)(prev + i)));
				_mm_storeu_si128((__m128i *)(dst + i), sum);
			}
#elif defined(LIME_PNG_NEON)
			for (; i + 16 <= bytes; i += 16)
			{
				vst1q_u8(dst + i, vaddq_u8(vld1q_u8(src + i), vld1q_u8(prev + i)));
			}
#endif

			for (; i < bytes; i++)
			{
				dst[i] = (unsigned char)(src[i] + prev[i]);
			}
		}

		template <int SIZE>
		void rowPixels(int filter, const unsigned char *src, const unsigned char *prev, unsigned char *dst, int width)
		{
			const uint32_t opaque = SIZE == 3 ? opaqueMask() : 0;

			if (SIZE == 4 && filter == 0)
			{
				memcpy(dst, src, (size_t)width * 4);
				return;
			}

			if (SIZE == 4 && filter == 2)
			{
				rowUp(src, prev, dst, (size_t)width * 4);
				return;
			}

#if defined(LIME_PNG_SSE2)

			const __m128i zero = _mm_setzero_si128();
			const __m128i solid = _mm_cvtsi32_si128((int)opaque);
			__m128i a = zero;

			switch (filter)
			{
				case 0:

					for (int x = 0; x < width; x++, src += SIZE, dst += 4)
					{
						storePixel(dst, loadPixel<SIZE>(src) | opaque);
					}

					break;

				case 1:

					for (int x = 0; x < width; x++, src += SIZE, dst += 4)
					{
						a = _mm_add_epi8(a, _mm_cvtsi32_si128((int)loadPixel<SIZE>(src)));
						storePixel(dst, (uint32_t)_mm_cvtsi128_si32(_mm_or_si128(a, solid)));
					}

					break;

				case 2:

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						__m128i sum = _mm_add_epi8(_mm_cvtsi32_si128((int)loadPixel<4>(prev)), _mm_cvtsi32_si128((int)loadPixel<SIZE>(src)));
						storePixel(dst, (uint32_t)_mm_cvtsi128_si32(_mm_or_si128(sum, solid)));
					}

					break;

				case 3:

				{
					const __m128i one = _mm_set1_epi8(1);

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						__m128i b = _mm_cvtsi32_si128((int)loadPixel<4>(prev));
						__m128i average = _mm_sub_epi8(_mm_avg_epu8(a, b), _mm_and_si128(_mm_xor_si128(a, b), one));
						a = _mm_add_epi8(average, _mm_cvtsi32_si128((int)loadPixel<SIZE>(src)));
						storePixel(dst, (uint32_t)_mm_cvtsi128_si32(_mm_or_si128(a, solid)));
					}

					break;
				}

				default:

				{
					__m128i c = zero;

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						__m128i b = _mm_unpacklo_epi8(_mm_cvtsi32_si128((int)loadPixel<4>(prev)), zero);
						__m128i pa = _mm_sub_epi16(b, c);
						__m128i pb = _mm_sub_epi16(a, c);
						__m128i pc = _mm_add_epi16(pa, pb);
						pa = _mm_max_epi16(pa, _mm_sub_epi16(zero, pa));
						pb = _mm_max_epi16(pb, _mm_sub_epi16(zero, pb));
						pc = _mm_max_epi16(pc, _mm_sub_epi16(zero, pc));

						__m128i least = _mm_min_epi16(pc, _mm_min_epi16(pa, pb));
						__m128i useA = _mm_cmpeq_epi16(least, pa);
						__m128i useB = _mm_cmpeq_epi16(least, pb);
						__m128i nearest = _mm_or_si128(_mm_and_si128(useB, b), _mm_andnot_si128(useB, c));
						nearest = _mm_or_si128(_mm_and_si128(useA, a), _mm_andnot_si128(useA, nearest));

						__m128i pixel = _mm_unpacklo_epi8(_mm_cvtsi32_si128((int)loadPixel<SIZE>(src)), zero);
						a = _mm_add_epi8(pixel, nearest);
						storePixel(dst, (uint32_t)_mm_cvtsi128_si32(_mm_or_si128(_mm_packus_epi16(a, a), solid)));
						c = b;
					}

					break;
				}
			}

#elif defined(LIME_PNG_NEON)

			const uint8x8_t solid = vreinterpret_u8_u32(vdup_n_u32(opaque));
			uint8x8_t a = vdup_n_u8(0);

			switch (filter)
			{
				case 0:

					for (int x = 0; x < width; x++, src += SIZE, dst += 4)
					{
						storePixel(dst, loadPixel<SIZE>(src) | opaque);
					}

					break;

				case 1:

					for (int x = 0; x < width; x++, src += SIZE, dst += 4)
					{
						a = vadd_u8(a, vreinterpret_u8_u32(vdup_n_u32(loadPixel<SIZE>(src))));
						storePixel(dst, vget_lane_u32(vreinterpret_u32_u8(vorr_u8(a, solid)), 0));
					}

					break;

				case 2:

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						uint8x8_t sum = vadd_u8(vreinterpret_u8_u32(vdup_n_u32(loadPixel<4>(prev))), vreinterpret_u8_u32(vdup_n_u32(loadPixel<SIZE>(src))));
						storePixel(dst, vget_lane_u32(vreinterpret_u32_u8(vorr_u8(sum, solid)), 0));
					}

					break;

				case 3:

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						uint8x8_t b = vreinterpret_u8_u32(vdup_n_u32(loadPixel<4>(prev)));
						a = vadd_u8(vhadd_u8(a, b), vreinterpret_u8_u32(vdup_n_u32(loadPixel<SIZE>(src))));
						storePixel(dst, vget_lane_u32(vreinterpret_u32_u8(vorr_u8(a, solid)), 0));
					}

					break;

				default:

				{
					uint8x8_t c = vdup_n_u8(0);

					for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
					{
						uint8x8_t b = vreinterpret_u8_u32(vdup_n_u32(loadPixel<4>(prev)));
						int16x8_t da = vreinterpretq_s16_u16(vsubl_u8(b, c));
						int16x8_t db = vreinterpretq_s16_u16(vsubl_u8(a, c));
						uint16x8_t pa = vreinterpretq_u16_s16(vabsq_s16(da));
						uint16x8_t pb = vreinterpretq_u16_s16(vabsq_s16(db));
						uint16x8_t pc = vreinterpretq_u16_s16(vabsq_s16(vaddq_s16(da, db)));

						uint8x8_t useA = vmovn_u16(vandq_u16(vcleq_u16(pa, pb), vcleq_u16(pa, pc)));
						uint8x8_t useB = vmovn_u16(vcleq_u16(pb, pc));
						uint8x8_t nearest = vbsl_u8(useA, a, vbsl_u8(useB, b, c));

						a = vadd_u8(nearest, vreinterpret_u8_u32(vdup_n_u32(loadPixel<SIZE>(src))));
						storePixel(dst, vget_lane_u32(vreinterpret_u32_u8(vorr_u8(a, solid)), 0));
						c = b;
					}

					break;
				}
			}

#else

			unsigned char left[4] = {0, 0, 0, 0};
			unsigned char corner[4] = {0, 0, 0, 0};

			for (int x = 0; x < width; x++, src += SIZE, prev += 4, dst += 4)
			{
				for (int i = 0; i < SIZE; i++)
				{
					int guess = 0;

					switch (filter)
					{
						case 1:
							guess = left[i];
							break;
						case 2:
							guess = prev[i];
							break;
						case 3:
							guess = (left[i] + prev[i]) >> 1;
							break;
						case 4:
							guess = paeth(left[i], prev[i], corner[i]);
							break;
					}

					corner[i] = prev[i];
					left[i] = (unsigned char)(src[i] + guess);
					dst[i] = left[i];
				}

				if (SIZE == 3)
				{
					dst[3] = 255;
				}
			}

#endif
		}

		void rowBytes(int filter, unsigned char *row, const unsigned char *prev, size_t bytes, int step)
		{
			size_t start = (size_t)step < bytes ? (size_t)step : bytes;

			switch (filter)
			{
				case 1:

					for (size_t i = start; i < bytes; i++)
					{
						row[i] = (unsigned char)(row[i] + row[i - step]);
					}

					break;

				case 2:

					rowUp(row, prev, row, bytes);
					break;

				case 3:

					for (size_t i = 0; i < start; i++)
					{
						row[i] = (unsigned char)(row[i] + (prev[i] >> 1));
					}

					for (size_t i = start; i < bytes; i++)
					{
						row[i] = (unsigned char)(row[i] + ((row[i - step] + prev[i]) >> 1));
					}

					break;

				case 4:

					for (size_t i = 0; i < start; i++)
					{
						row[i] = (unsigned char)(row[i] + prev[i]);
					}

					for (size_t i = start; i < bytes; i++)
					{
						row[i] = (unsigned char)(row[i] + paeth(row[i - step], prev[i], prev[i - step]));
					}

					break;
			}
		}

		struct Chunks
		{
			std::vector<unsigned char> joined;
			const unsigned char *idat;
			size_t idatLength;
			uint32_t colors[256];
			int colorCount;
			bool hasKey;
			unsigned char key[3];
		};

		bool readChunks(const unsigned char *data, size_t length, const PNGHeader &header, Chunks &chunks)
		{
			chunks.idat = NULL;
			chunks.idatLength = 0;
			chunks.colorCount = 0;
			chunks.hasKey = false;

			std::vector<std::pair<const unsigned char *, size_t> > parts;
			size_t position = 33;

			while (true)
			{
				if (position + 12 > length)
				{
					return false;
				}

				size_t size = readU32(data + position);
				uint32_t type = readU32(data + position + 4);
				const unsigned char *body = data + position + 8;

				if (size > length - position - 12)
				{
					return false;
				}

				position += size + 12;

				if (type == chunkName("IDAT"))
				{
					if (header.colorType == 3 && chunks.colorCount == 0)
					{
						return false;
					}

					if (size > 0)
					{
						parts.push_back(std::make_pair(body, size));
						chunks.idatLength += size;
					}
				}
				else if (type == chunkName("PLTE"))
				{
					if (size == 0 || size > 768 || size % 3 != 0 || chunks.colorCount > 0)
					{
						return false;
					}

					chunks.colorCount = (int)(size / 3);

					for (int i = 0; i < chunks.colorCount; i++)
					{
						const unsigned char color[4] = {body[i * 3], body[i * 3 + 1], body[i * 3 + 2], 255};
						memcpy(&chunks.colors[i], color, 4);
					}
				}
				else if (type == chunkName("tRNS"))
				{
					if (!parts.empty() || chunks.hasKey)
					{
						return false;
					}

					if (header.colorType == 3)
					{
						if (chunks.colorCount == 0 || size > (size_t)chunks.colorCount)
						{
							return false;
						}

						for (size_t i = 0; i < size; i++)
						{
							((unsigned char *)&chunks.colors[i])[3] = body[i];
						}
					}
					else
					{
						size_t channels = header.colorType == 0 ? 1 : 3;

						if ((header.colorType & 4) != 0 || size != channels * 2)
						{
							return false;
						}

						for (size_t i = 0; i < channels; i++)
						{
							chunks.key[i] = body[i * 2 + 1];
						}

						chunks.hasKey = true;
					}
				}
				else if (type == chunkName("IEND"))
				{
					break;
				}
				else if ((type & 0x20000000) == 0 || type == chunkName("CgBI"))
				{
					return false;
				}
			}

			if (parts.empty())
			{
				return false;
			}

			if (parts.size() == 1)
			{
				chunks.idat = parts[0].first;
			}
			else
			{
				chunks.joined.reserve(chunks.idatLength);

				for (size_t i = 0; i < parts.size(); i++)
				{
					chunks.joined.insert(chunks.joined.end(), parts[i].first, parts[i].first + parts[i].second);
				}

				chunks.idat = &chunks.joined[0];
			}

			return true;
		}

		bool inflatePixels(const unsigned char *data, size_t length, unsigned char *out, size_t outLength)
		{
			if (length < 6 || (data[0] & 15) != 8 || ((data[0] << 8) | data[1]) % 31 != 0 || (data[1] & 32) != 0)
			{
				return false;
			}

			struct libdeflate_decompressor *decompressor = libdeflate_alloc_decompressor();

			if (!decompressor)
			{
				return false;
			}

			enum libdeflate_result result = libdeflate_deflate_decompress(decompressor, data + 2, length - 2, out, outLength, NULL);
			libdeflate_free_decompressor(decompressor);

			return result == LIBDEFLATE_SUCCESS;
		}

		struct Output
		{
			PixelFormat format;
			bool multiplied;

			bool plain() const
			{
				return format == RGBA32 && !multiplied;
			}

			void write(unsigned char *dst, const unsigned char *src, int width, bool transparent) const
			{
				lime_image_util_convert(dst, width * 4, 0, format, multiplied && transparent ? 1 : 0, src, width * 4, 0, RGBA32, 0, width, 1);
			}
		};

		bool unfilterInto(const PNGHeader &header, const Chunks &chunks, const unsigned char *raw, size_t rawStride, unsigned char *target, const Output &output)
		{
			const int width = header.width;
			const size_t stride = (size_t)width * 4;
			std::vector<unsigned char> rows(stride * 2, 0);
			unsigned char *current = &rows[stride];
			unsigned char *other = &rows[0];
			const unsigned char *prev = other;
			uint32_t key = 0;

			if (chunks.hasKey)
			{
				const unsigned char bytes[4] = {chunks.key[0], chunks.key[1], chunks.key[2], 255};
				memcpy(&key, bytes, 4);
			}

			for (int y = 0; y < header.height; y++)
			{
				const unsigned char *src = raw + (size_t)y * (rawStride + 1);
				unsigned char *dst = target + (size_t)y * stride;

				if (src[0] > 4)
				{
					return false;
				}

				if (header.colorType == 6 && src[0] == 0)
				{
					prev = src + 1;
					output.write(dst, prev, width, true);
					continue;
				}

				if (header.colorType == 6)
				{
					rowPixels<4>(src[0], src + 1, prev, current, width);
				}
				else
				{
					rowPixels<3>(src[0], src + 1, prev, current, width);
				}

				output.write(dst, current, width, header.colorType == 6);

				if (chunks.hasKey)
				{
					for (int x = 0; x < width; x++)
					{
						if (loadPixel<4>(current + x * 4) == key)
						{
							if (output.multiplied)
							{
								storePixel(dst + x * 4, 0);
							}
							else
							{
								dst[x * 4 + (output.format == ARGB32 ? 0 : 3)] = 0;
							}
						}
					}
				}

				prev = current;
				std::swap(current, other);
			}

			return true;
		}

		bool unfilter(const PNGHeader &header, const Chunks &chunks, unsigned char *raw, size_t rawStride, unsigned char *target, const Output &output)
		{
			if (!output.plain() && (header.colorType == 2 || header.colorType == 6))
			{
				return unfilterInto(header, chunks, raw, rawStride, target, output);
			}

			const int width = header.width;
			const int height = header.height;
			const size_t stride = (size_t)width * 4;
			std::vector<unsigned char> zeros(rawStride > stride ? rawStride : stride, 0);
			const unsigned char *prev = &zeros[0];

			if (header.colorType == 2 || header.colorType == 6)
			{
				uint32_t key = 0;

				if (chunks.hasKey)
				{
					const unsigned char bytes[4] = {chunks.key[0], chunks.key[1], chunks.key[2], 255};
					memcpy(&key, bytes, 4);
				}

				for (int y = 0; y < height; y++)
				{
					const unsigned char *src = raw + (size_t)y * (rawStride + 1);
					unsigned char *dst = target + (size_t)y * stride;

					if (src[0] > 4)
					{
						return false;
					}

					if (header.colorType == 6)
					{
						rowPixels<4>(src[0], src + 1, prev, dst, width);
					}
					else
					{
						rowPixels<3>(src[0], src + 1, prev, dst, width);
					}

					prev = dst;
				}

				if (chunks.hasKey)
				{
					const size_t pixels = (size_t)width * height;

					for (size_t i = 0; i < pixels; i++)
					{
						if (loadPixel<4>(target + i * 4) == key)
						{
							target[i * 4 + 3] = 0;
						}
					}
				}

				return true;
			}

			const int step = header.colorType == 4 ? 2 : 1;
			const int depth = header.bitDepth;
			uint32_t colors[256];
			int colorCount = 256;

			if (header.colorType == 3)
			{
				memcpy(colors, chunks.colors, sizeof(uint32_t) * chunks.colorCount);
				colorCount = chunks.colorCount;
			}
			else if (header.colorType == 0)
			{
				colorCount = 1 << depth;
				const int scale = 255 / (colorCount - 1);

				for (int i = 0; i < colorCount; i++)
				{
					const unsigned char level = (unsigned char)(i * scale);
					const bool clear = chunks.hasKey && level == (unsigned char)(chunks.key[0] * scale);
					const unsigned char color[4] = {level, level, level, (unsigned char)(clear ? 0 : 255)};
					memcpy(&colors[i], color, 4);
				}
			}

			if (!output.plain() && step == 1)
			{
				output.write((unsigned char *)colors, (const unsigned char *)colors, colorCount, true);
			}

			for (int y = 0; y < height; y++)
			{
				unsigned char *row = raw + (size_t)y * (rawStride + 1);
				unsigned char *dst = target + (size_t)y * stride;

				if (row[0] > 4)
				{
					return false;
				}

				rowBytes(row[0], row + 1, prev, rawStride, step);
				row++;
				prev = row;

				if (step == 2)
				{
					for (int x = 0; x < width; x++, row += 2, dst += 4)
					{
						dst[0] = row[0];
						dst[1] = row[0];
						dst[2] = row[0];
						dst[3] = row[1];
					}

					if (!output.plain())
					{
						output.write(dst - stride, dst - stride, width, true);
					}
				}
				else if (depth == 8)
				{
					unsigned int highest = 0;

					for (int x = 0; x < width; x++, dst += 4)
					{
						const unsigned int index = row[x];
						highest = index > highest ? index : highest;
						storePixel(dst, index < (unsigned int)colorCount ? colors[index] : 0);
					}

					if (highest >= (unsigned int)colorCount)
					{
						return false;
					}
				}
				else
				{
					const int mask = (1 << depth) - 1;
					int shift = 8 - depth;

					for (int x = 0; x < width; x++, dst += 4)
					{
						const int index = (*row >> shift) & mask;

						if (index >= colorCount)
						{
							return false;
						}

						storePixel(dst, colors[index]);
						shift -= depth;

						if (shift < 0)
						{
							shift = 8 - depth;
							row++;
						}
					}
				}
			}

			return true;
		}

		void packRow(const unsigned char *row, unsigned char *line, int width, int channels)
		{
			if (channels == 4)
			{
				memcpy(line, row, (size_t)width * 4);
				return;
			}

			for (int x = 0; x < width; x++)
			{
				line[x * 3] = row[x * 4];
				line[x * 3 + 1] = row[x * 4 + 1];
				line[x * 3 + 2] = row[x * 4 + 2];
			}
		}

		uint32_t filterRow(int filter, const unsigned char *line, const unsigned char *prev, unsigned char *out, size_t bytes, int step)
		{
			uint32_t cost = 0;

			for (int i = 0; i < step; i++)
			{
				const int guess = filter == 1 ? 0 : (filter == 3 ? prev[i] >> 1 : prev[i]);
				out[i] = (unsigned char)(line[i] - guess);
			}

			switch (filter)
			{
				case 1:

					for (size_t i = step; i < bytes; i++)
					{
						out[i] = (unsigned char)(line[i] - line[i - step]);
					}

					break;

				case 2:

					for (size_t i = step; i < bytes; i++)
					{
						out[i] = (unsigned char)(line[i] - prev[i]);
					}

					break;

				case 3:

					for (size_t i = step; i < bytes; i++)
					{
						out[i] = (unsigned char)(line[i] - ((line[i - step] + prev[i]) >> 1));
					}

					break;

				default:

					for (size_t i = step; i < bytes; i++)
					{
						out[i] = (unsigned char)(line[i] - paeth(line[i - step], prev[i], prev[i - step]));
					}

					break;
			}

			for (size_t i = 0; i < bytes; i++)
			{
				cost += out[i] < 128 ? out[i] : 256 - out[i];
			}

			return cost;
		}

		void filterRows(const unsigned char *pixels, int width, int stride, int channels, int first, int last, bool filtered, unsigned char *raw)
		{
			const size_t bytes = (size_t)width * channels;
			std::vector<unsigned char> lines(bytes * 4, 0);
			unsigned char *prev = &lines[0];
			unsigned char *line = &lines[bytes];
			unsigned char *attempt = &lines[bytes * 2];
			unsigned char *chosen = &lines[bytes * 3];

			if (filtered && first > 0)
			{
				packRow(pixels + (size_t)(first - 1) * stride, prev, width, channels);
			}

			for (int y = first; y < last; y++)
			{
				const unsigned char *row = pixels + (size_t)y * stride;

				if (!filtered)
				{
					*raw++ = 0;
					packRow(row, raw, width, channels);
					raw += bytes;
					continue;
				}

				packRow(row, line, width, channels);

				int filter = 0;
				uint32_t best = 0xFFFFFFFF;

				for (int i = 1; i < 5; i++)
				{
					const uint32_t cost = filterRow(i, line, prev, attempt, bytes, channels);

					if (cost < best)
					{
						best = cost;
						filter = i;
						std::swap(attempt, chosen);
					}

					if (cost == 0)
					{
						break;
					}
				}

				*raw++ = (unsigned char)filter;
				memcpy(raw, chosen, bytes);
				raw += bytes;
				std::swap(prev, line);
			}
		}

		bool shouldFilter(const unsigned char *pixels, int width, int height, int stride, int channels)
		{
			const int bands = height < 64 ? 1 : 8;
			const int rows = height < 64 ? height : 8;
			const size_t length = ((size_t)width * channels + 1) * rows * bands;
			struct libdeflate_compressor *compressor = libdeflate_alloc_compressor(3);

			if (!compressor)
			{
				return false;
			}

			const size_t bound = libdeflate_deflate_compress_bound(compressor, length);
			std::vector<unsigned char> raw(length);
			std::vector<unsigned char> packed(bound);
			size_t sizes[2];

			for (int i = 0; i < 2; i++)
			{
				for (int band = 0; band < bands; band++)
				{
					const int first = bands == 1 ? 0 : (int)((int64_t)(height - rows) * band / (bands - 1));
					filterRows(pixels, width, stride, channels, first, first + rows, i == 1, &raw[length / bands * band]);
				}

				sizes[i] = libdeflate_deflate_compress(compressor, &raw[0], length, &packed[0], bound);
			}

			libdeflate_free_compressor(compressor);
			return sizes[1] < sizes[0];
		}

		unsigned char *writeChunk(unsigned char *out, const char *type, size_t size)
		{
			writeU32(out, (uint32_t)size);
			memcpy(out + 4, type, 4);
			writeU32(out + 8 + size, libdeflate_crc32(0, out + 4, size + 4));
			return out + size + 12;
		}

	} // namespace

	bool PNGReader::ReadHeader(const unsigned char *data, size_t length, PNGHeader *header)
	{
		static const unsigned char signature[8] = {137, 80, 78, 71, 13, 10, 26, 10};

		if (!data || length < 33 || memcmp(data, signature, 8) != 0 || readU32(data + 8) != 13 || readU32(data + 12) != chunkName("IHDR"))
		{
			return false;
		}

		const uint32_t width = readU32(data + 16);
		const uint32_t height = readU32(data + 20);

		if (width == 0 || height == 0 || width > 0x7FFFFFFF || height > 0x7FFFFFFF)
		{
			return false;
		}

		header->width = (int)width;
		header->height = (int)height;
		header->bitDepth = data[24];
		header->colorType = data[25];
		header->interlaced = data[28] != 0;
		return true;
	}

	bool PNGReader::Decode(const unsigned char *data, size_t length, ImageBuffer *imageBuffer, PixelFormat format, bool premultiplied)
	{
		PNGHeader header;

		if (!ReadHeader(data, length, &header) || header.interlaced || data[26] != 0 || data[27] != 0)
		{
			return false;
		}

		int channels = 0;

		switch (header.colorType)
		{
			case 0:
			case 3:
				channels = 1;
				break;
			case 2:
				channels = 3;
				break;
			case 4:
				channels = 2;
				break;
			case 6:
				channels = 4;
				break;
			default:
				return false;
		}

		if (header.bitDepth != 8 && (channels != 1 || (header.bitDepth != 1 && header.bitDepth != 2 && header.bitDepth != 4)))
		{
			return false;
		}

		const int64_t pixels = (int64_t)header.width * header.height;
		const int64_t rawStride = ((int64_t)header.width * channels * header.bitDepth + 7) / 8;
		const int64_t rawLength = (rawStride + 1) * header.height;

		if (header.width > (1 << 24) || header.height > (1 << 24) || pixels > INT_MAX / 4 || rawLength > INT_MAX)
		{
			return false;
		}

		Chunks chunks;

		if (!readChunks(data, length, header, chunks) || (rawLength > 65536 && (size_t)rawLength / 1100 > chunks.idatLength))
		{
			return false;
		}

		imageBuffer->Resize(header.width, header.height, 32);
		unsigned char *target = imageBuffer->data->buffer->b;

		if (!target)
		{
			return false;
		}

		const bool blocking = pixels >= BLOCKING_PIXELS && length >= BLOCKING_LENGTH && gc_try_blocking();
		unsigned char *raw = (unsigned char *)malloc((size_t)rawLength);
		bool success = raw != NULL && inflatePixels(chunks.idat, chunks.idatLength, raw, (size_t)rawLength);

		if (success)
		{
			const Output output = {format, premultiplied};
			success = unfilter(header, chunks, raw, (size_t)rawStride, target, output);
		}

		free(raw);

		if (blocking)
		{
			gc_exit_blocking();
		}

		if (success)
		{
			imageBuffer->format = format;
			imageBuffer->premultiplied = premultiplied;
		}

		return success;
	}

	unsigned char *PNGReader::Encode(const unsigned char *pixels, int width, int height, int stride, int level, size_t *length)
	{
		if (!pixels || width < 1 || height < 1)
		{
			return NULL;
		}

		bool opaque = true;

		for (int y = 0; y < height && opaque; y++)
		{
			const unsigned char *row = pixels + (size_t)y * stride;
			unsigned char alpha = 255;

			for (int x = 0; x < width; x++)
			{
				alpha &= row[x * 4 + 3];
			}

			opaque = alpha == 255;
		}

		const int channels = opaque ? 3 : 4;
		const size_t rawLength = ((size_t)width * channels + 1) * height;
		unsigned char *raw = (unsigned char *)malloc(rawLength);

		if (!raw)
		{
			return NULL;
		}

		filterRows(pixels, width, stride, channels, 0, height, shouldFilter(pixels, width, height, stride, channels), raw);

		struct libdeflate_compressor *compressor = libdeflate_alloc_compressor(level);

		if (!compressor)
		{
			free(raw);
			return NULL;
		}

		const size_t bound = libdeflate_zlib_compress_bound(compressor, rawLength);
		unsigned char *file = (unsigned char *)malloc(bound + 57);
		size_t packed = 0;

		if (file)
		{
			packed = libdeflate_zlib_compress(compressor, raw, rawLength, file + 41, bound);
		}

		libdeflate_free_compressor(compressor);
		free(raw);

		if (packed == 0 || packed > INT_MAX - 64)
		{
			free(file);
			return NULL;
		}

		static const unsigned char signature[8] = {137, 80, 78, 71, 13, 10, 26, 10};
		memcpy(file, signature, 8);

		unsigned char *out = file + 8;
		writeU32(out + 8, (uint32_t)width);
		writeU32(out + 12, (uint32_t)height);
		out[16] = 8;
		out[17] = opaque ? 2 : 6;
		out[18] = 0;
		out[19] = 0;
		out[20] = 0;
		out = writeChunk(out, "IHDR", 13);
		out = writeChunk(out, "IDAT", packed);
		out = writeChunk(out, "IEND", 0);

		*length = (size_t)(out - file);
		return file;
	}

} // namespace lime
