package lime.math;

class SeededRandom
{
	public var seed(default, null):Int;

	var s0:Int;
	var s1:Int;
	var s2:Int;
	var s3:Int;
	var spareGaussian:Null<Float> = null;

	public function new(?seed:Int)
	{
		reset(seed != null ? seed : Std.int(Math.random() * 0x7FFFFFFF) ^ Std.int(haxe.Timer.stamp() * 1000));
	}

	public static function fromString(text:String):SeededRandom
	{
		var hash = 0x811C9DC5;
		for (i in 0...text.length)
		{
			hash ^= StringTools.fastCodeAt(text, i);
			hash = mul32(hash, 0x01000193);
		}
		return new SeededRandom(hash);
	}

	public function reset(seed:Int):Void
	{
		this.seed = seed;
		var x = seed;
		x = splitmix(x);
		s0 = state;
		x = splitmix(x);
		s1 = state;
		x = splitmix(x);
		s2 = state;
		splitmix(x);
		s3 = state;
		if (s0 == 0 && s1 == 0 && s2 == 0 && s3 == 0) s0 = 1;
		spareGaussian = null;
	}

	public function nextInt():Int
	{
		final result = mul32(rotl(mul32(s1, 5), 7), 9);
		final t = s1 << 9;
		s2 ^= s0;
		s3 ^= s1;
		s1 ^= s2;
		s0 ^= s3;
		s2 ^= t;
		s3 = rotl(s3, 11);
		return result;
	}

	public function float():Float
	{
		return (nextInt() >>> 8) / 16777216.0;
	}

	public function range(min:Float, max:Float):Float
	{
		return min + float() * (max - min);
	}

	public function int(min:Int, max:Int):Int
	{
		if (max < min)
		{
			final t = min;
			min = max;
			max = t;
		}
		return min + Std.int(float() * (max - min + 1));
	}

	public function bool(chance:Float = 0.5):Bool
	{
		return float() < chance;
	}

	public function sign():Int
	{
		return bool() ? 1 : -1;
	}

	public function gaussian(mean:Float = 0, deviation:Float = 1):Float
	{
		if (spareGaussian != null)
		{
			final value:Float = spareGaussian;
			spareGaussian = null;
			return mean + value * deviation;
		}
		var u = 0.0, v = 0.0, s = 0.0;
		do
		{
			u = float() * 2 - 1;
			v = float() * 2 - 1;
			s = u * u + v * v;
		}
		while (s >= 1 || s == 0);
		final factor = Math.sqrt(-2 * Math.log(s) / s);
		spareGaussian = v * factor;
		return mean + u * factor * deviation;
	}

	public function pick<T>(items:Array<T>):Null<T>
	{
		return items.length == 0 ? null : items[int(0, items.length - 1)];
	}

	public function weighted<T>(items:Array<T>, weights:Array<Float>):Null<T>
	{
		var total = 0.0;
		for (i in 0...items.length)
			total += i < weights.length && weights[i] > 0 ? weights[i] : 0;
		if (total <= 0) return pick(items);
		var roll = float() * total;
		for (i in 0...items.length)
		{
			final w = i < weights.length && weights[i] > 0 ? weights[i] : 0;
			if (roll < w) return items[i];
			roll -= w;
		}
		return items[items.length - 1];
	}

	public function shuffle<T>(items:Array<T>):Array<T>
	{
		var i = items.length;
		while (i > 1)
		{
			final j = int(0, i - 1);
			i--;
			final t = items[i];
			items[i] = items[j];
			items[j] = t;
		}
		return items;
	}

	public function getState():Array<Int>
	{
		return [s0, s1, s2, s3];
	}

	public function setState(value:Array<Int>):Void
	{
		if (value == null || value.length < 4) return;
		s0 = value[0];
		s1 = value[1];
		s2 = value[2];
		s3 = value[3];
		spareGaussian = null;
	}

	public function clone():SeededRandom
	{
		final copy = new SeededRandom(seed);
		copy.setState(getState());
		return copy;
	}

	static var state:Int = 0;

	static function splitmix(x:Int):Int
	{
		x = x + 0x9E3779B9;
		var z = x;
		z = mul32(z ^ (z >>> 16), 0x85EBCA6B);
		z = mul32(z ^ (z >>> 13), 0xC2B2AE35);
		state = z ^ (z >>> 16);
		return x;
	}

	static inline function rotl(x:Int, k:Int):Int
	{
		return (x << k) | (x >>> (32 - k));
	}

	public static inline function mul32(a:Int, b:Int):Int
	{
		final lo = ((a & 0xFFFF) * (b & 0xFFFF));
		final hi = (((a >>> 16) * (b & 0xFFFF) + (a & 0xFFFF) * (b >>> 16)) & 0xFFFF) << 16;
		return (lo + hi) | 0;
	}
}
