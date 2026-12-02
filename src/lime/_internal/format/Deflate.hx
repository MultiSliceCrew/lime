package lime._internal.format;

import haxe.io.Bytes;

import lime._internal.backend.native.NativeCFFI;

@:access(lime._internal.backend.native.NativeCFFI)
class Deflate
{
	/**
		Compresses `bytes`. `level` is 0 to 9, from storing the data to the best compression,
		or -1 for this target's default. Flash ignores it.
	**/
	public static function compress(bytes:Bytes, level:Int = -1):Bytes
	{
		if (level < -1) level = 0;
		if (level > 9) level = 9;

		#if (lime_cffi && !macro)
		var result:Bytes = Bytes.alloc(0);

		if (NativeCFFI.lime_deflate_compress(bytes, result))
		{
			return result;
		}

		return null;
		#elseif js
		return Bytes.ofData(untyped js.Syntax.code("pako.deflateRaw")(bytes.getData()));
		#else
		return null;
		#end
	}

	public static function decompress(bytes:Bytes):Bytes
	{
		#if (lime_cffi && !macro)
		var result:Bytes = Bytes.alloc(0);

		if (NativeCFFI.lime_deflate_decompress(bytes, result))
		{
			return result;
		}

		return null;
		#elseif js
		return Bytes.ofData(untyped js.Syntax.code("pako.inflateRaw")(bytes.getData()));
		#else
		return null;
		#end
	}

	#if flash
	private static function __bytes(values:Array<Int>):Bytes
	{
		var bytes = Bytes.alloc(values.length);
		for (i in 0...values.length) bytes.set(i, values[i]);
		return bytes;
	}
	#end
}
