package lime.math;

class Noise
{
	static final GRAD3:Array<Float> = [
		1, 1, 0, -1, 1, 0, 1, -1, 0, -1, -1, 0,
		1, 0, 1, -1, 0, 1, 1, 0, -1, -1, 0, -1,
		0, 1, 1, 0, -1, 1, 0, 1, -1, 0, -1, -1
	];
	static final F2:Float = 0.5 * (Math.sqrt(3) - 1);
	static final G2:Float = (3 - Math.sqrt(3)) / 6;
	static final F3:Float = 1 / 3;
	static final G3:Float = 1 / 6;

	var perm:Array<Int>;

	public function new(seed:Int = 0)
	{
		final random = new SeededRandom(seed);
		final p = random.shuffle([for (i in 0...256) i]);
		perm = [for (i in 0...512) p[i & 255]];
	}

	public function noise2(x:Float, y:Float):Float
	{
		final s = (x + y) * F2;
		final i = Math.floor(x + s);
		final j = Math.floor(y + s);
		final t = (i + j) * G2;
		final x0 = x - (i - t);
		final y0 = y - (j - t);
		final i1 = x0 > y0 ? 1 : 0;
		final j1 = x0 > y0 ? 0 : 1;
		final x1 = x0 - i1 + G2;
		final y1 = y0 - j1 + G2;
		final x2 = x0 - 1 + 2 * G2;
		final y2 = y0 - 1 + 2 * G2;
		final ii = i & 255;
		final jj = j & 255;
		final n0 = corner2(perm[ii + perm[jj]] % 12, x0, y0);
		final n1 = corner2(perm[ii + i1 + perm[jj + j1]] % 12, x1, y1);
		final n2 = corner2(perm[ii + 1 + perm[jj + 1]] % 12, x2, y2);
		return 70 * (n0 + n1 + n2);
	}

	public function noise3(x:Float, y:Float, z:Float):Float
	{
		final s = (x + y + z) * F3;
		final i = Math.floor(x + s);
		final j = Math.floor(y + s);
		final k = Math.floor(z + s);
		final t = (i + j + k) * G3;
		final x0 = x - (i - t);
		final y0 = y - (j - t);
		final z0 = z - (k - t);
		var i1 = 0, j1 = 0, k1 = 0, i2 = 0, j2 = 0, k2 = 0;
		if (x0 >= y0)
		{
			if (y0 >= z0)
			{
				i1 = 1; i2 = 1; j2 = 1;
			}
			else if (x0 >= z0)
			{
				i1 = 1; i2 = 1; k2 = 1;
			}
			else
			{
				k1 = 1; i2 = 1; k2 = 1;
			}
		}
		else
		{
			if (y0 < z0)
			{
				k1 = 1; j2 = 1; k2 = 1;
			}
			else if (x0 < z0)
			{
				j1 = 1; j2 = 1; k2 = 1;
			}
			else
			{
				j1 = 1; i2 = 1; j2 = 1;
			}
		}
		final x1 = x0 - i1 + G3, y1 = y0 - j1 + G3, z1 = z0 - k1 + G3;
		final x2 = x0 - i2 + 2 * G3, y2 = y0 - j2 + 2 * G3, z2 = z0 - k2 + 2 * G3;
		final x3 = x0 - 1 + 3 * G3, y3 = y0 - 1 + 3 * G3, z3 = z0 - 1 + 3 * G3;
		final ii = i & 255, jj = j & 255, kk = k & 255;
		final n0 = corner3(perm[ii + perm[jj + perm[kk]]] % 12, x0, y0, z0);
		final n1 = corner3(perm[ii + i1 + perm[jj + j1 + perm[kk + k1]]] % 12, x1, y1, z1);
		final n2 = corner3(perm[ii + i2 + perm[jj + j2 + perm[kk + k2]]] % 12, x2, y2, z2);
		final n3 = corner3(perm[ii + 1 + perm[jj + 1 + perm[kk + 1]]] % 12, x3, y3, z3);
		return 32 * (n0 + n1 + n2 + n3);
	}

	public function fbm2(x:Float, y:Float, octaves:Int = 4, lacunarity:Float = 2, gain:Float = 0.5):Float
	{
		var sum = 0.0, amp = 1.0, freq = 1.0, norm = 0.0;
		for (_ in 0...octaves)
		{
			sum += noise2(x * freq, y * freq) * amp;
			norm += amp;
			amp *= gain;
			freq *= lacunarity;
		}
		return norm > 0 ? sum / norm : 0;
	}

	public function fbm3(x:Float, y:Float, z:Float, octaves:Int = 4, lacunarity:Float = 2, gain:Float = 0.5):Float
	{
		var sum = 0.0, amp = 1.0, freq = 1.0, norm = 0.0;
		for (_ in 0...octaves)
		{
			sum += noise3(x * freq, y * freq, z * freq) * amp;
			norm += amp;
			amp *= gain;
			freq *= lacunarity;
		}
		return norm > 0 ? sum / norm : 0;
	}

	public function ridged2(x:Float, y:Float, octaves:Int = 4, lacunarity:Float = 2, gain:Float = 0.5):Float
	{
		var sum = 0.0, amp = 1.0, freq = 1.0, norm = 0.0;
		for (_ in 0...octaves)
		{
			final n = 1 - Math.abs(noise2(x * freq, y * freq));
			sum += n * n * amp;
			norm += amp;
			amp *= gain;
			freq *= lacunarity;
		}
		return norm > 0 ? sum / norm : 0;
	}

	public function shake(time:Float, speed:Float = 10, channel:Int = 0):Float
	{
		return noise2(time * speed, channel * 31.7);
	}

	static inline function corner2(g:Int, x:Float, y:Float):Float
	{
		var t = 0.5 - x * x - y * y;
		if (t < 0) return 0;
		t *= t;
		return t * t * (GRAD3[g * 3] * x + GRAD3[g * 3 + 1] * y);
	}

	static inline function corner3(g:Int, x:Float, y:Float, z:Float):Float
	{
		var t = 0.6 - x * x - y * y - z * z;
		if (t < 0) return 0;
		t *= t;
		return t * t * (GRAD3[g * 3] * x + GRAD3[g * 3 + 1] * y + GRAD3[g * 3 + 2] * z);
	}
}
