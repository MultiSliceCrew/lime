package lime._internal.format;

import haxe.io.Bytes;

import lime._internal.backend.native.NativeCFFI;

@:access(lime._internal.backend.native.NativeCFFI)
class LZMA
{
	#if js
	// LZMA-JS gives bytes as an array of signed values
	private static function __jsBytes(data:Dynamic):Bytes
	{
		var bytes:Dynamic = untyped #if haxe4 js.Syntax.code #else __js__ #end ("new Uint8Array({0})", data);
		return Bytes.ofData(bytes.buffer);
	}
	#end

	/**
		Compresses `bytes`. `level` is 0 to 9, LZMA's presets from fastest to smallest,
		or -1 for this target's default. Flash ignores it.
	**/
	public static function compress(bytes:Bytes, level:Int = -1):Bytes
	{
		if (level < -1) level = 0;
		if (level > 9) level = 9;

		#if (lime_cffi && !macro)
		var result:Bytes = Bytes.alloc(0);

		if (NativeCFFI.lime_lzma_compress(bytes, result))
		{
			return result;
		}

		return null;
		#elseif js
		var data = untyped js.Syntax.code("LZMA.compress")(new lime.utils.UInt8Array(bytes.getData()), 5);
		return (data is String) ? Bytes.ofString(data) : Bytes.ofData(cast data);
		#else
		return null;
		#end
	}

	public static function decompress(bytes:Bytes):Bytes
	{
		#if (lime_cffi && !macro)
		var result:Bytes = Bytes.alloc(0);

		if (NativeCFFI.lime_lzma_decompress(bytes, result))
		{
			return result;
		}

		return null;
		#elseif js
		var data = untyped js.Syntax.code("LZMA.decompress")(new lime.utils.UInt8Array(bytes.getData()));
		return (data is String) ? Bytes.ofString(data) : Bytes.ofData(cast data);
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
