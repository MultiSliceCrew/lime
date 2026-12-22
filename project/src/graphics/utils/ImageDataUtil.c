#include <graphics/utils/ImageDataUtil.h>
#include <math.h>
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

int lime_image_util_stack_blur (uint8_t* px, int w, int h, int radiusX, int radiusY, int iterations) {

	int stackR[1024], stackG[1024], stackB[1024], stackA[1024];
	int tableSize = (int)(sizeof (stackBlurMul) / sizeof (stackBlurMul[0]));
	int divx, divy, w1, h1, rxp1, ryp1;
	unsigned int mtx, stx, mty, sty;
	int x, y, i, p, yp, yi, yw, sx, si;
	int r, g, b, a, pr, pg, pb, pa;

	if (radiusX >= tableSize) radiusX = tableSize - 1;
	if (radiusY >= tableSize) radiusY = tableSize - 1;
	if (radiusX < 0 || radiusY < 0 || w <= 0 || h <= 0) return 0;
	if (iterations < 1) iterations = 1;
	if (iterations > 3) iterations = 3;

	divx = radiusX + radiusX + 1;
	divy = radiusY + radiusY + 1;
	w1 = w - 1;
	h1 = h - 1;
	rxp1 = radiusX + 1;
	ryp1 = radiusY + 1;
	mtx = (unsigned int)stackBlurMul[radiusX];
	stx = (unsigned int)stackBlurShg[radiusX];
	mty = (unsigned int)stackBlurMul[radiusY];
	sty = (unsigned int)stackBlurShg[radiusY];

	while (iterations > 0) {

		iterations--;
		yw = yi = 0;
		p = 0;

		for (y = h; y > 0; y--) {

			r = rxp1 * (pr = px[yi]);
			g = rxp1 * (pg = px[yi + 1]);
			b = rxp1 * (pb = px[yi + 2]);
			a = rxp1 * (pa = px[yi + 3]);
			sx = 0;

			for (i = rxp1; i > -1; i--) {

				stackR[sx] = pr; stackG[sx] = pg; stackB[sx] = pb; stackA[sx] = pa;
				sx = (sx + 1) % divx;

			}

			for (i = 1; i < rxp1; i++) {

				p = yi + ((w1 < i ? w1 : i) << 2);
				r += (stackR[sx] = px[p]);
				g += (stackG[sx] = px[p + 1]);
				b += (stackB[sx] = px[p + 2]);
				a += (stackA[sx] = px[p + 3]);
				sx = (sx + 1) % divx;

			}

			si = 0;

			for (x = 0; x < w; x++) {

				px[yi++] = (uint8_t)(((unsigned int)r * mtx) >> stx);
				px[yi++] = (uint8_t)(((unsigned int)g * mtx) >> stx);
				px[yi++] = (uint8_t)(((unsigned int)b * mtx) >> stx);
				px[yi++] = (uint8_t)(((unsigned int)a * mtx) >> stx);
				p = x + radiusX + 1;
				p = (yw + (p < w1 ? p : w1)) << 2;
				{ int v = px[p]; r -= stackR[si] - v; stackR[si] = v; }
				{ int v = px[p + 1]; g -= stackG[si] - v; stackG[si] = v; }
				{ int v = px[p + 2]; b -= stackB[si] - v; stackB[si] = v; }
				{ int v = px[p + 3]; a -= stackA[si] - v; stackA[si] = v; }
				si = (si + 1) % divx;

			}

			yw += w;

		}

		for (x = 0; x < w; x++) {

			int sy = 0;
			yi = x << 2;
			r = ryp1 * (pr = px[yi]);
			g = ryp1 * (pg = px[yi + 1]);
			b = ryp1 * (pb = px[yi + 2]);
			a = ryp1 * (pa = px[yi + 3]);

			for (i = 0; i < ryp1; i++) {

				stackR[sy] = pr; stackG[sy] = pg; stackB[sy] = pb; stackA[sy] = pa;
				sy = (sy + 1) % divy;

			}

			yp = h1 > 0 ? w : 0;

			for (i = 1; i < radiusY + 1; i++) {

				yi = (yp + x) << 2;
				r += (stackR[sy] = px[yi]);
				g += (stackG[sy] = px[yi + 1]);
				b += (stackB[sy] = px[yi + 2]);
				a += (stackA[sy] = px[yi + 3]);
				sy = (sy + 1) % divy;
				if (i < h1) yp += w;

			}

			yi = x;
			si = 0;

			for (y = 0; y < h; y++) {

				p = yi << 2;
				pa = (int)(((unsigned int)a * mty) >> sty);
				px[p + 3] = (uint8_t)pa;

				if (pa > 0) {

					if (iterations > 0) {

						px[p] = (uint8_t)(((unsigned int)r * mty) >> sty);
						px[p + 1] = (uint8_t)(((unsigned int)g * mty) >> sty);
						px[p + 2] = (uint8_t)(((unsigned int)b * mty) >> sty);

					} else {

						double f = 255.0 / pa;
						pr = (int)((((unsigned int)r * mty) >> sty) * f);
						pg = (int)((((unsigned int)g * mty) >> sty) * f);
						pb = (int)((((unsigned int)b * mty) >> sty) * f);
						px[p] = (uint8_t)(pr > 255 ? 255 : pr);
						px[p + 1] = (uint8_t)(pg > 255 ? 255 : pg);
						px[p + 2] = (uint8_t)(pb > 255 ? 255 : pb);

					}

				} else {

					px[p] = px[p + 1] = px[p + 2] = 0;

				}

				p = y + ryp1;
				p = (x + ((p < h1 ? p : h1) * w)) << 2;
				{ int v = px[p]; r -= stackR[si] - v; stackR[si] = v; }
				{ int v = px[p + 1]; g -= stackG[si] - v; stackG[si] = v; }
				{ int v = px[p + 2]; b -= stackB[si] - v; stackB[si] = v; }
				{ int v = px[p + 3]; a -= stackA[si] - v; stackA[si] = v; }
				si = (si + 1) % divy;
				yi += w;

			}

		}

	}

	return 1;

}
