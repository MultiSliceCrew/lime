package lime.utils;

import haxe.io.Bytes;
#if (lime_cffi && cpp && !macro)
import lime._internal.backend.native.NativeRust;
#end

class Hash
{
	static var crcTable:Array<Int>;

	public static function crc32(bytes:Bytes, ?offset:Int = 0, ?length:Int = -1, seed:Int = 0):Int
	{
		if (length < 0) length = bytes.length - offset;
		check(bytes, offset, length);
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.hash(0, bytes, offset, length, seed);
		#end
		if (crcTable == null) buildCrcTable();
		var crc = ~seed;
		for (i in offset...offset + length)
		{
			crc = crcTable[(crc ^ bytes.get(i)) & 0xFF] ^ (crc >>> 8);
		}
		return ~crc;
	}

	public static inline function crc32String(text:String):Int
	{
		return crc32(Bytes.ofString(text));
	}

	public static function adler32(bytes:Bytes, ?offset:Int = 0, ?length:Int = -1):Int
	{
		if (length < 0) length = bytes.length - offset;
		check(bytes, offset, length);
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.hash(1, bytes, offset, length, 0);
		#end
		var a = 1;
		var b = 0;
		var i = offset;
		var end = offset + length;
		while (i < end)
		{
			var chunkEnd = i + 3800 < end ? i + 3800 : end;
			while (i < chunkEnd)
			{
				a += bytes.get(i);
				b += a;
				i++;
			}
			a %= 65521;
			b %= 65521;
		}
		return (b << 16) | a;
	}

	public static function fnv1a(bytes:Bytes, ?offset:Int = 0, ?length:Int = -1):Int
	{
		if (length < 0) length = bytes.length - offset;
		check(bytes, offset, length);
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.hash(2, bytes, offset, length, 0);
		#end
		var hash = 0x811C9DC5;
		for (i in offset...offset + length)
		{
			hash ^= bytes.get(i);
			hash = mul32(hash, 0x01000193);
		}
		return hash;
	}

	public static function fnv1aString(text:String):Int
	{
		var hash = 0x811C9DC5;
		for (i in 0...text.length)
		{
			var c:Null<Int> = StringTools.fastCodeAt(text, i);
			hash ^= c & 0xFF;
			hash = mul32(hash, 0x01000193);
			if (c > 0xFF)
			{
				hash ^= (c >>> 8) & 0xFF;
				hash = mul32(hash, 0x01000193);
			}
		}
		return hash;
	}

	public static function murmur3(bytes:Bytes, seed:Int = 0, ?offset:Int = 0, ?length:Int = -1):Int
	{
		if (length < 0) length = bytes.length - offset;
		check(bytes, offset, length);
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.hash(3, bytes, offset, length, seed);
		#end
		var h = seed;
		var blocks = length >> 2;
		for (block in 0...blocks)
		{
			var p = offset + (block << 2);
			var k = bytes.get(p) | (bytes.get(p + 1) << 8) | (bytes.get(p + 2) << 16) | (bytes.get(p + 3) << 24);
			k = mul32(k, 0xCC9E2D51);
			k = rotl(k, 15);
			k = mul32(k, 0x1B873593);
			h ^= k;
			h = rotl(h, 13);
			h = mul32(h, 5) + 0xE6546B64;
			h |= 0;
		}
		var tail = offset + (blocks << 2);
		var k1 = 0;
		var rest = length & 3;
		if (rest >= 3) k1 ^= bytes.get(tail + 2) << 16;
		if (rest >= 2) k1 ^= bytes.get(tail + 1) << 8;
		if (rest >= 1)
		{
			k1 ^= bytes.get(tail);
			k1 = mul32(k1, 0xCC9E2D51);
			k1 = rotl(k1, 15);
			k1 = mul32(k1, 0x1B873593);
			h ^= k1;
		}
		h ^= length;
		h ^= h >>> 16;
		h = mul32(h, 0x85EBCA6B);
		h ^= h >>> 13;
		h = mul32(h, 0xC2B2AE35);
		h ^= h >>> 16;
		return h;
	}

	public static function md5(bytes:Bytes):String
	{
		return new Hasher(MD5).update(bytes).finishHex();
	}

	public static function sha1(bytes:Bytes):String
	{
		return new Hasher(SHA1).update(bytes).finishHex();
	}

	public static function sha256(bytes:Bytes):String
	{
		return new Hasher(SHA256).update(bytes).finishHex();
	}

	public static function xxh64(bytes:Bytes):String
	{
		return new Hasher(XXH64).update(bytes).finishHex();
	}

	#if sys
	public static function file(path:String, algorithm:Hasher.HashAlgorithm = XXH64):String
	{
		return Hasher.ofFile(path, algorithm).toHex();
	}
	#end

	static inline function check(bytes:Bytes, offset:Int, length:Int):Void
	{
		if (offset < 0 || length < 0 || offset + length > bytes.length) throw haxe.io.Error.OutsideBounds;
	}

	public static function combine(a:Int, b:Int):Int
	{
		return a ^ (b + 0x9E3779B9 + (a << 6) + (a >>> 2));
	}

	public static function toHex(value:Int):String
	{
		return StringTools.hex(value, 8).substr(-8).toLowerCase();
	}

	static inline function rotl(x:Int, r:Int):Int
	{
		return (x << r) | (x >>> (32 - r));
	}

	static inline function mul32(a:Int, b:Int):Int
	{
		var lo = (a & 0xFFFF) * b;
		var hi = ((a >>> 16) * b) << 16;
		return (lo + hi) | 0;
	}

	static function buildCrcTable():Void
	{
		crcTable = [];
		for (n in 0...256)
		{
			var c = n;
			for (_ in 0...8)
			{
				c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
			}
			crcTable.push(c);
		}
	}
}
