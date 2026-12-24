#include <graphics/utils/ImageDataUtil.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

static uint32_t alpha16[256];
static uint8_t unmultiplyTable[256][256];
static int tablesReady = 0;

static void prepareTables (void) {

	int a;
	int c;

	if (tablesReady) return;

	for (a = 0; a < 256; a++) {

		alpha16[a] = (uint32_t)ceil (a * (65536.0 / 255.0));

	}

	for (a = 0; a < 256; a++) {

		for (c = 0; c < 256; c++) {

			if (a == 0) {

				unmultiplyTable[a][c] = (uint8_t)c;

			} else {

				double value = floor (c * (255.0 / a) + 0.5);
				unmultiplyTable[a][c] = (uint8_t)(value > 255.0 ? 255 : value);

			}

		}

	}

	tablesReady = 1;

}

static void channels (int format, int* r, int* g, int* b, int* a) {

	switch (format) {

		case 1: *r = 1; *g = 2; *b = 3; *a = 0; break;
		case 2: *r = 2; *g = 1; *b = 0; *a = 3; break;
		default: *r = 0; *g = 1; *b = 2; *a = 3; break;

	}

}

static uint8_t clampByte (double value) {

	double rounded = floor (value + 0.5);
	if (rounded < 0.0) return 0;
	if (rounded > 255.0) return 255;
	return (uint8_t)rounded;

}

typedef struct {

	int r;
	int g;
	int b;
	int a;

} Pixel;

static void readPixel (const uint8_t* p, int ri, int gi, int bi, int ai, int premultiplied, Pixel* out) {

	out->r = p[ri];
	out->g = p[gi];
	out->b = p[bi];
	out->a = p[ai];

	if (premultiplied && out->a != 0 && out->a != 0xFF) {

		const uint8_t* table = unmultiplyTable[out->a];
		out->r = table[out->r];
		out->g = table[out->g];
		out->b = table[out->b];

	}

}

static void writePixel (uint8_t* p, int ri, int gi, int bi, int ai, int premultiplied, const Pixel* in) {

	int r = in->r;
	int g = in->g;
	int b = in->b;
	int a = in->a;

	if (premultiplied) {

		if (a == 0) {

			r = 0; g = 0; b = 0;

		} else if (a != 0xFF) {

			uint32_t a16 = alpha16[a];
			r = (int)((r * a16) >> 16);
			g = (int)((g * a16) >> 16);
			b = (int)((b * a16) >> 16);

		}

	}

	p[ri] = (uint8_t)r;
	p[gi] = (uint8_t)g;
	p[bi] = (uint8_t)b;
	p[ai] = (uint8_t)a;

}

void lime_image_util_multiply_alpha (uint8_t* data, int pixels, int format) {

	int ri, gi, bi, ai;
	int i;
	uint8_t* p = data;

	prepareTables ();
	channels (format, &ri, &gi, &bi, &ai);

	for (i = 0; i < pixels; i++, p += 4) {

		int a = p[ai];

		if (a == 0xFF) continue;

		if (a == 0) {

			p[ri] = 0; p[gi] = 0; p[bi] = 0;

		} else {

			uint32_t a16 = alpha16[a];
			p[ri] = (uint8_t)((p[ri] * a16) >> 16);
			p[gi] = (uint8_t)((p[gi] * a16) >> 16);
			p[bi] = (uint8_t)((p[bi] * a16) >> 16);

		}

	}

}

void lime_image_util_unmultiply_alpha (uint8_t* data, int pixels, int format) {

	int ri, gi, bi, ai;
	int i;
	uint8_t* p = data;

	prepareTables ();
	channels (format, &ri, &gi, &bi, &ai);

	for (i = 0; i < pixels; i++, p += 4) {

		int a = p[ai];

		if (a != 0 && a != 0xFF) {

			const uint8_t* table = unmultiplyTable[a];
			p[ri] = table[p[ri]];
			p[gi] = table[p[gi]];
			p[bi] = table[p[bi]];

		}

	}

}

void lime_image_util_fill_rect (uint8_t* data, int stride, int offset, int width, int height, uint32_t rgba, int format, int premultiplied) {

	int ri, gi, bi, ai;
	int x;
	int y;
	uint8_t pattern[4];
	Pixel color;

	if (width <= 0 || height <= 0) return;

	prepareTables ();
	channels (format, &ri, &gi, &bi, &ai);

	color.r = (int)((rgba >> 24) & 0xFF);
	color.g = (int)((rgba >> 16) & 0xFF);
	color.b = (int)((rgba >> 8) & 0xFF);
	color.a = (int)(rgba & 0xFF);
	writePixel (pattern, ri, gi, bi, ai, premultiplied, &color);

	{
		uint8_t* first = data + offset;

		for (x = 0; x < width; x++) {

			memcpy (first + x * 4, pattern, 4);

		}

		for (y = 1; y < height; y++) {

			memcpy (first + y * stride, first, (size_t)width * 4);

		}
	}

}

void lime_image_util_set_format (uint8_t* data, int pixels, int fromFormat, int toFormat) {

	int r1, g1, b1, a1;
	int r2, g2, b2, a2;
	int i;
	uint8_t* p = data;

	if (fromFormat == toFormat) return;

	channels (fromFormat, &r1, &g1, &b1, &a1);
	channels (toFormat, &r2, &g2, &b2, &a2);

	for (i = 0; i < pixels; i++, p += 4) {

		uint8_t r = p[r1];
		uint8_t g = p[g1];
		uint8_t b = p[b1];
		uint8_t a = p[a1];

		p[r2] = r;
		p[g2] = g;
		p[b2] = b;
		p[a2] = a;

	}

}

void lime_image_util_color_transform (uint8_t* data, int stride, int offset, int width, int height, int format, int premultiplied, const uint8_t* tables) {

	int ri, gi, bi, ai;
	int x;
	int y;
	Pixel pixel;
	const uint8_t* redTable = tables;
	const uint8_t* greenTable = tables + 256;
	const uint8_t* blueTable = tables + 512;
	const uint8_t* alphaTable = tables + 768;

	prepareTables ();
	channels (format, &ri, &gi, &bi, &ai);

	for (y = 0; y < height; y++) {

		uint8_t* p = data + offset + y * stride;

		for (x = 0; x < width; x++, p += 4) {

			readPixel (p, ri, gi, bi, ai, premultiplied, &pixel);
			pixel.r = redTable[pixel.r];
			pixel.g = greenTable[pixel.g];
			pixel.b = blueTable[pixel.b];
			pixel.a = alphaTable[pixel.a];
			writePixel (p, ri, gi, bi, ai, premultiplied, &pixel);

		}

	}

}

void lime_image_util_convert (uint8_t* dest, int destStride, int destOffset, int destFormat, int destPremultiplied, const uint8_t* source, int sourceStride, int sourceOffset, int sourceFormat, int sourcePremultiplied, int width, int height) {

	int sr, sg, sb, sa;
	int dr, dg, db, da;
	int x;
	int y;
	Pixel pixel;

	prepareTables ();
	channels (sourceFormat, &sr, &sg, &sb, &sa);
	channels (destFormat, &dr, &dg, &db, &da);

	for (y = 0; y < height; y++) {

		const uint8_t* s = source + sourceOffset + y * sourceStride;
		uint8_t* d = dest + destOffset + y * destStride;

		if (sourceFormat == destFormat && sourcePremultiplied == destPremultiplied) {

			memmove (d, s, (size_t)width * 4);
			continue;

		}

		for (x = 0; x < width; x++, s += 4, d += 4) {

			readPixel (s, sr, sg, sb, sa, sourcePremultiplied, &pixel);
			writePixel (d, dr, dg, db, da, destPremultiplied, &pixel);

		}

	}

}

void lime_image_util_blend (uint8_t* dest, int destStride, int destOffset, int destFormat, int destPremultiplied, const uint8_t* source, int sourceStride, int sourceOffset, int sourceFormat, int sourcePremultiplied, int width, int height) {

	int sr, sg, sb, sa;
	int dr, dg, db, da;
	int x;
	int y;
	Pixel s;
	Pixel d;

	prepareTables ();
	channels (sourceFormat, &sr, &sg, &sb, &sa);
	channels (destFormat, &dr, &dg, &db, &da);

	for (y = 0; y < height; y++) {

		const uint8_t* sp = source + sourceOffset + y * sourceStride;
		uint8_t* dp = dest + destOffset + y * destStride;

		for (x = 0; x < width; x++, sp += 4, dp += 4) {

			double sourceAlpha;
			double destAlpha;
			double oneMinusSourceAlpha;
			double blendAlpha;

			readPixel (sp, sr, sg, sb, sa, sourcePremultiplied, &s);

			if (s.a == 0xFF) {

				writePixel (dp, dr, dg, db, da, destPremultiplied, &s);
				continue;

			}

			readPixel (dp, dr, dg, db, da, destPremultiplied, &d);

			sourceAlpha = s.a / 255.0;
			destAlpha = d.a / 255.0;
			oneMinusSourceAlpha = 1.0 - sourceAlpha;
			blendAlpha = sourceAlpha + destAlpha * oneMinusSourceAlpha;

			if (blendAlpha == 0.0) {

				d.r = 0; d.g = 0; d.b = 0; d.a = 0;

			} else {

				d.r = clampByte ((s.r * sourceAlpha + d.r * destAlpha * oneMinusSourceAlpha) / blendAlpha);
				d.g = clampByte ((s.g * sourceAlpha + d.g * destAlpha * oneMinusSourceAlpha) / blendAlpha);
				d.b = clampByte ((s.b * sourceAlpha + d.b * destAlpha * oneMinusSourceAlpha) / blendAlpha);
				d.a = clampByte (blendAlpha * 255.0);

			}

			writePixel (dp, dr, dg, db, da, destPremultiplied, &d);

		}

	}

}

static const int stackBlurMul[] = {1,171,205,293,57,373,79,137,241,27,391,357,41,19,283,265,497,469,443,421,25,191,365,349,335,161,155,149,9,278,269,261,505,245,475,231,449,437,213,415,405,395,193,377,369,361,353,345,169,331,325,319,313,307,301,37,145,285,281,69,271,267,263,259,509,501,493,243,479,118,465,459,113,446,55,435,429,423,209,413,51,403,199,393,97,3,379,375,371,367,363,359,355,351,347,43,85,337,333,165,327,323,5,317,157,311,77,305,303,75,297,294,73,289,287,71,141,279,277,275,68,135,67,133,33,262,260,129,511,507,503,499,495,491,61,121,481,477,237,235,467,232,115,457,227,451,7,445,221,439,218,433,215,427,425,211,419,417,207,411,409,203,202,401,399,396,197,49,389,387,385,383,95,189,47,187,93,185,23,183,91,181,45,179,89,177,11,175,87,173,345,343,341,339,337,21,167,83,331,329,327,163,81,323,321,319,159,79,315,313,39,155,309,307,153,305,303,151,75,299,149,37,295,147,73,291,145,289,287,143,285,71,141,281,35,279,139,69,275,137,273,17,271,135,269,267,133,265,33,263,131,261,130,259,129,257,1};
static const int stackBlurShg[] = {0,9,10,11,9,12,10,11,12,9,13,13,10,9,13,13,14,14,14,14,10,13,14,14,14,13,13,13,9,14,14,14,15,14,15,14,15,15,14,15,15,15,14,15,15,15,15,15,14,15,15,15,15,15,15,12,14,15,15,13,15,15,15,15,16,16,16,15,16,14,16,16,14,16,13,16,16,16,15,16,13,16,15,16,14,9,16,16,16,16,16,16,16,16,16,13,14,16,16,15,16,16,10,16,15,16,14,16,16,14,16,16,14,16,16,14,15,16,16,16,14,15,14,15,13,16,16,15,17,17,17,17,17,17,14,15,17,17,16,16,17,16,15,17,16,17,11,17,16,17,16,17,16,17,17,16,17,17,16,17,17,16,16,17,17,17,16,14,17,17,17,17,15,16,14,16,15,16,13,16,15,16,14,16,15,16,12,16,15,16,17,17,17,17,17,13,16,15,17,17,17,16,15,17,17,17,16,15,17,17,14,16,17,17,16,17,17,16,15,17,16,14,17,16,15,17,16,17,17,16,17,15,16,17,14,17,16,15,17,16,17,13,17,16,17,17,16,17,14,17,16,17,16,17,16,17,9};

#if defined(__GNUC__) && !defined(__clang__)
#define LIME_VECTORIZE __attribute__((optimize("O3")))
#else
#define LIME_VECTORIZE
#endif

static void blurRow (const uint8_t* src, uint8_t* dest, int width, int radius, unsigned int mul, unsigned int shift) {

	const int last = width - 1;
	const int startEnd = radius * 2 < last ? radius * 2 : last;
	unsigned int sum = (unsigned int)(radius + 1) * src[0];
	int x;

	for (x = 1; x <= radius; x++) sum += src[x < last ? x : last];

	dest[0] = (uint8_t)((sum * mul) >> shift);
	sum += src[radius + 1 < last ? radius + 1 : last];
	sum -= src[radius < last ? radius : last];

	for (x = 1; x <= startEnd; x++) {

		const int in = x + radius + 1;
		const int out = x - 1 - radius;
		dest[x] = (uint8_t)((sum * mul) >> shift);
		sum += src[in < last ? in : last];
		sum -= src[out > 0 ? out : 0];

	}

	for (; x + radius + 1 < width; x++) {

		dest[x] = (uint8_t)((sum * mul) >> shift);
		sum += src[x + radius + 1];
		sum -= src[x - radius];

	}

	for (; x < width; x++) {

		dest[x] = (uint8_t)((sum * mul) >> shift);
		sum += src[last];
		sum -= src[x - radius];

	}

}

LIME_VECTORIZE static void blurColumns (const uint8_t* src, uint8_t* dest, int width, int height, int radius, unsigned int mul, unsigned int shift, unsigned int* sums) {

	const int last = height - 1;
	int x, y;

	for (x = 0; x < width; x++) sums[x] = (unsigned int)(radius + 1) * src[x];

	for (y = 1; y <= radius; y++) {

		const uint8_t* row = src + (size_t)(y < last ? y : last) * width;
		for (x = 0; x < width; x++) sums[x] += row[x];

	}

	for (y = 0; y < height; y++) {

		const uint8_t* in = src + (size_t)(y + radius + 1 < last ? y + radius + 1 : last) * width;
		const uint8_t* out = src + (size_t)(y - radius > 0 ? y - radius : 0) * width;
		uint8_t* line = dest + (size_t)y * width;

		for (x = 0; x < width; x++) line[x] = (uint8_t)((sums[x] * mul) >> shift);
		for (x = 0; x < width; x++) sums[x] += (unsigned int)in[x] - (unsigned int)out[x];

	}

}

static void blurRowRGBA (const uint8_t* src, uint8_t* dest, int width, int radius, unsigned int mul, unsigned int shift) {

	const int last = width - 1;
	unsigned int r = 0, g = 0, b = 0, a = 0;
	int x;

	for (x = -radius; x <= radius; x++) {

		const uint8_t* p = src + (x < 0 ? 0 : (x < last ? x : last)) * 4;
		r += p[0];
		g += p[1];
		b += p[2];
		a += p[3];

	}

	for (x = 0; x < width; x++) {

		const int in = x + radius + 1;
		int out = x > radius * 2 ? x - radius : (x == 0 ? radius : x - 1 - radius);
		const uint8_t *next, *old;

		if (out < 0) out = 0;
		next = src + (in < last ? in : last) * 4;
		old = src + (out < last ? out : last) * 4;

		dest[0] = (uint8_t)((r * mul) >> shift);
		dest[1] = (uint8_t)((g * mul) >> shift);
		dest[2] = (uint8_t)((b * mul) >> shift);
		dest[3] = (uint8_t)((a * mul) >> shift);
		dest += 4;

		r += (unsigned int)next[0] - (unsigned int)old[0];
		g += (unsigned int)next[1] - (unsigned int)old[1];
		b += (unsigned int)next[2] - (unsigned int)old[2];
		a += (unsigned int)next[3] - (unsigned int)old[3];

	}

}

int lime_image_util_stack_blur (uint8_t* px, int width, int height, int radiusX, int radiusY, int iterations) {

	const int tableSize = (int)(sizeof (stackBlurMul) / sizeof (stackBlurMul[0]));
	const size_t stride = (size_t)width * 4;
	uint8_t *memory, *back;
	size_t pixels, i;
	int x, y;

	if (radiusX >= tableSize) radiusX = tableSize - 1;
	if (radiusY >= tableSize) radiusY = tableSize - 1;
	if (radiusX < 0 || radiusY < 0 || width <= 0 || height <= 0) return 0;
	if (iterations < 1) iterations = 1;
	if (iterations > 3) iterations = 3;

	pixels = (size_t)width * height;
	memory = (uint8_t*)malloc (sizeof (unsigned int) * stride + pixels * 4);
	if (!memory) return 0;
	back = memory + sizeof (unsigned int) * stride;

	while (iterations-- > 0) {

		for (y = 0; y < height; y++) {

			blurRowRGBA (px + (size_t)y * stride, back + (size_t)y * stride, width, radiusX, (unsigned int)stackBlurMul[radiusX], (unsigned int)stackBlurShg[radiusX]);

		}

		blurColumns (back, px, width * 4, height, radiusY, (unsigned int)stackBlurMul[radiusY], (unsigned int)stackBlurShg[radiusY], (unsigned int*)memory);

		for (i = 0; i < pixels; i++) {

			uint8_t* p = px + i * 4;
			const int alpha = p[3];

			if (alpha == 0) {

				p[0] = p[1] = p[2] = 0;

			} else if (iterations == 0 && alpha < 255) {

				const double f = 255.0 / alpha;

				for (x = 0; x < 3; x++) {

					const int value = (int)(p[x] * f);
					p[x] = (uint8_t)(value > 255 ? 255 : value);

				}

			}

		}

	}

	free (memory);
	return 1;

}

int lime_image_util_blur_alpha (uint8_t* px, int width, int height, int alphaOffset, int radiusX, int radiusY, int iterations, const uint8_t* palette) {

	const int tableSize = (int)(sizeof (stackBlurMul) / sizeof (stackBlurMul[0]));
	uint8_t *memory, *front, *back;
	uint32_t colors[256];
	size_t pixels, i;
	int y;

	if (!px || !palette || radiusX < 0 || radiusY < 0 || width <= 0 || height <= 0) return 0;
	if (radiusX >= tableSize) radiusX = tableSize - 1;
	if (radiusY >= tableSize) radiusY = tableSize - 1;
	if (iterations < 1) iterations = 1;
	if (iterations > 3) iterations = 3;

	pixels = (size_t)width * height;
	memory = (uint8_t*)malloc (sizeof (unsigned int) * width + pixels * 2);
	if (!memory) return 0;

	front = memory + sizeof (unsigned int) * width;
	back = front + pixels;
	memcpy (colors, palette, sizeof (colors));

	for (i = 0; i < pixels; i++) front[i] = px[i * 4 + alphaOffset];

	while (iterations-- > 0) {

		for (y = 0; y < height; y++) {

			blurRow (front + (size_t)y * width, back + (size_t)y * width, width, radiusX, (unsigned int)stackBlurMul[radiusX], (unsigned int)stackBlurShg[radiusX]);

		}

		blurColumns (back, front, width, height, radiusY, (unsigned int)stackBlurMul[radiusY], (unsigned int)stackBlurShg[radiusY], (unsigned int*)memory);

	}

	for (i = 0; i < pixels; i++) memcpy (px + i * 4, &colors[front[i]], 4);

	free (memory);
	return 1;

}

typedef struct {

	int first;
	int count;
	float* weights;

} ResizeWeights;

static ResizeWeights* createResizeWeights (int from, int to) {

	const double scale = (double)from / to;
	const double support = scale > 1.0 ? scale : 1.0;
	const int stride = (int)ceil (support) * 2 + 2;
	ResizeWeights* list = (ResizeWeights*)malloc ((sizeof (ResizeWeights) + sizeof (float) * stride) * (size_t)to);
	float* weights;
	int i, j;

	if (!list) return NULL;
	weights = (float*)(list + to);

	for (i = 0; i < to; i++, weights += stride) {

		const double center = (i + 0.5) * scale;
		int first = (int)floor (center - support);
		int last = (int)ceil (center + support);
		double total = 0;

		if (first < 0) first = 0;
		if (last > from) last = from;
		list[i].first = first;
		list[i].count = last - first;
		list[i].weights = weights;

		for (j = first; j < last; j++) {

			double weight = 1.0 - fabs (j + 0.5 - center) / support;
			if (weight < 0) weight = 0;
			weights[j - first] = (float)weight;
			total += weight;

		}

		for (j = 0; j < last - first; j++) weights[j] = (float)(weights[j] / total);

	}

	return list;

}

static void resizeRow (float* dest, int destWidth, const uint8_t* source, const ResizeWeights* columns, int alphaOffset, int premultiplied) {

	const int colorOffset = alphaOffset == 0 ? 1 : 0;
	int x, i;

	for (x = 0; x < destWidth; x++, dest += 4) {

		const float* weights = columns[x].weights;
		const uint8_t* p = source + (size_t)columns[x].first * 4;
		const int count = columns[x].count;
		float red = 0, green = 0, blue = 0, alpha = 0;

		for (i = 0; i < count; i++, p += 4) {

			const float a = p[alphaOffset] * weights[i];
			const float weight = premultiplied ? weights[i] : a * (1.0f / 255.0f);
			red += p[colorOffset] * weight;
			green += p[colorOffset + 1] * weight;
			blue += p[colorOffset + 2] * weight;
			alpha += a;

		}

		dest[0] = red;
		dest[1] = green;
		dest[2] = blue;
		dest[3] = alpha;

	}

}

int lime_image_util_resize (uint8_t* dest, const uint8_t* source, const int* params) {

	const int destWidth = params[0], destHeight = params[1];
	const size_t stride = (size_t)params[2] * 4;
	const int width = params[4], height = params[5];
	const int alphaOffset = params[6], premultiplied = params[7];
	const int colorOffset = alphaOffset == 0 ? 1 : 0;
	const size_t rowSize = (size_t)destWidth * 4;
	ResizeWeights *columns, *rows;
	float *memory, *sums;
	int *cached;
	int x, y, i, slots = 0;
	size_t k;

	if (!dest || !source || destWidth <= 0 || destHeight <= 0 || width <= 0 || height <= 0) return 0;

	source += (size_t)params[3] * 4;
	columns = createResizeWeights (width, destWidth);
	rows = createResizeWeights (height, destHeight);

	if (rows) for (y = 0; y < destHeight; y++) if (rows[y].count > slots) slots = rows[y].count;

	memory = columns && rows ? (float*)malloc (sizeof (float) * rowSize * ((size_t)slots + 1)) : NULL;
	cached = columns && rows ? (int*)malloc (sizeof (int) * (size_t)slots) : NULL;

	if (!memory || !cached) {

		free (columns);
		free (rows);
		free (memory);
		free (cached);
		return 0;

	}

	sums = memory + rowSize * slots;
	for (i = 0; i < slots; i++) cached[i] = -1;

	for (y = 0; y < destHeight; y++) {

		memset (sums, 0, sizeof (float) * rowSize);

		for (i = 0; i < rows[y].count; i++) {

			const int row = rows[y].first + i;
			const int slot = row % slots;
			const float weight = rows[y].weights[i];
			float* values = memory + rowSize * slot;

			if (cached[slot] != row) {

				resizeRow (values, destWidth, source + stride * row, columns, alphaOffset, premultiplied);
				cached[slot] = row;

			}

			for (k = 0; k < rowSize; k++) sums[k] += values[k] * weight;

		}

		for (x = 0; x < destWidth; x++, dest += 4) {

			const float* sum = sums + (size_t)x * 4;
			const int alpha = (int)(sum[3] + 0.5f);
			const float scale = premultiplied ? 1.0f : (alpha > 0 ? 255.0f / sum[3] : 0.0f);
			const int limit = premultiplied ? alpha : 255;

			for (i = 0; i < 3; i++) {

				const int value = (int)(sum[i] * scale + 0.5f);
				dest[colorOffset + i] = (uint8_t)(value > limit ? limit : value);

			}

			dest[alphaOffset] = (uint8_t)(alpha > 255 ? 255 : alpha);

		}

	}

	free (columns);
	free (rows);
	free (memory);
	free (cached);
	return 1;

}
