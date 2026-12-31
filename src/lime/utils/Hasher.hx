package lime.utils;

import haxe.Int64;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
#if (lime_cffi && cpp && !macro)
import lime._internal.backend.native.NativeRust;
#end

enum abstract HashAlgorithm(Int)
{
	var MD5 = 0;
	var SHA1 = 1;
	var SHA256 = 2;
	var XXH64 = 3;
}

class Hasher
{
	public final algorithm:HashAlgorithm;
	public var length(default, null):Float = 0;

	private var state:Null<Bytes> = null;
	private var parts:Null<BytesBuffer> = null;
	private var result:Null<Bytes> = null;

	public function new(algorithm:HashAlgorithm = XXH64)
	{
		this.algorithm = algorithm;
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available)
		{
			state = NativeRust.digestStart(cast algorithm);
			return;
		}
		#end
		parts = new BytesBuffer();
	}

	public function update(bytes:Bytes, offset:Int = 0, length:Int = -1):Hasher
	{
		if (result != null) throw "The hash is already finished";
		if (length < 0) length = bytes.length - offset;
		if (offset < 0 || length < 0 || offset + length > bytes.length) throw haxe.io.Error.OutsideBounds;
		this.length += length;
		#if (lime_cffi && cpp && !macro)
		if (state != null)
		{
			NativeRust.digestUpdate(state, bytes, offset, length);
			return this;
		}
		#end
		parts.addBytes(bytes, offset, length);
		return this;
	}

	public function updateString(text:String):Hasher
	{
		return update(Bytes.ofString(text));
	}

	public function finish():Bytes
	{
		if (result != null) return result;
		#if (lime_cffi && cpp && !macro)
		if (state != null)
		{
			result = NativeRust.digestFinish(state);
			state = null;
			return result;
		}
		#end
		final bytes:Bytes = parts.getBytes();
		parts = null;
		result = switch (algorithm)
		{
			case MD5: haxe.crypto.Md5.make(bytes);
			case SHA1: haxe.crypto.Sha1.make(bytes);
			case SHA256: haxe.crypto.Sha256.make(bytes);
			case XXH64: xxh64(bytes);
		}
		return result;
	}

	public inline function finishHex():String
	{
		return finish().toHex();
	}

	#if sys
	public static function ofFile(path:String, algorithm:HashAlgorithm = XXH64, chunk:Int = 1 << 20):Bytes
	{
		final hasher:Hasher = new Hasher(algorithm);
		final input:sys.io.FileInput = sys.io.File.read(path, true);
		try
		{
			final buffer:Bytes = Bytes.alloc(chunk);
			try
			{
				while (true)
				{
					final count:Int = input.readBytes(buffer, 0, chunk);
					if (count <= 0) break;
					hasher.update(buffer, 0, count);
				}
			}
			catch (e:haxe.io.Eof) {}
		}
		catch (e:Dynamic)
		{
			input.close();
			throw e;
		}
		input.close();
		return hasher.finish();
	}
	#end

	private static function xxh64(bytes:Bytes):Bytes
	{
		final prime1:Int64 = Int64.make(0x9E3779B1, 0x85EBCA87);
		final prime2:Int64 = Int64.make(0xC2B2AE3D, 0x27D4EB4F);
		final prime3:Int64 = Int64.make(0x165667B1, 0x9E3779F9);
		final prime4:Int64 = Int64.make(0x85EBCA77, 0xC2B2AE63);
		final prime5:Int64 = Int64.make(0x27D4EB2F, 0x165667C5);

		function turn(value:Int64, bits:Int):Int64
			return (value << bits) | (value >>> (64 - bits));

		function round(sum:Int64, value:Int64):Int64
			return turn(sum + value * prime2, 31) * prime1;

		final size:Int = bytes.length;
		var position:Int = 0;
		var hash:Int64;

		if (size >= 32)
		{
			final sums:Array<Int64> = [prime1 + prime2, prime2, Int64.ofInt(0), Int64.ofInt(0) - prime1];
			while (position + 32 <= size)
			{
				for (i in 0...4)
					sums[i] = round(sums[i], bytes.getInt64(position + i * 8));
				position += 32;
			}
			hash = turn(sums[0], 1) + turn(sums[1], 7) + turn(sums[2], 12) + turn(sums[3], 18);
			for (sum in sums)
				hash = (hash ^ round(Int64.ofInt(0), sum)) * prime1 + prime4;
		}
		else
			hash = prime5;

		hash += Int64.ofInt(size);

		while (position + 8 <= size)
		{
			hash = turn(hash ^ round(Int64.ofInt(0), bytes.getInt64(position)), 27) * prime1 + prime4;
			position += 8;
		}
		if (position + 4 <= size)
		{
			hash = turn(hash ^ (Int64.make(0, bytes.getInt32(position)) * prime1), 23) * prime2 + prime3;
			position += 4;
		}
		while (position < size)
		{
			hash = turn(hash ^ (Int64.ofInt(bytes.get(position)) * prime5), 11) * prime1;
			position++;
		}

		hash = (hash ^ (hash >>> 33)) * prime2;
		hash = (hash ^ (hash >>> 29)) * prime3;
		hash = hash ^ (hash >>> 32);

		final result:Bytes = Bytes.alloc(8);
		for (i in 0...4)
		{
			result.set(i, (hash.high >>> (24 - i * 8)) & 0xFF);
			result.set(4 + i, (hash.low >>> (24 - i * 8)) & 0xFF);
		}
		return result;
	}
}
