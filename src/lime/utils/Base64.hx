package lime.utils;

import haxe.crypto.Base64 as HaxeBase64;
import haxe.io.Bytes;
#if (lime_cffi && cpp && !macro)
import lime._internal.backend.native.NativeRust;
#end

class Base64
{
	public static function encode(bytes:Bytes, padding:Bool = true):String
	{
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.encodeBase64(bytes, false, padding);
		#end
		return HaxeBase64.encode(bytes, padding);
	}

	public static function encodeUrl(bytes:Bytes, padding:Bool = false):String
	{
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available) return NativeRust.encodeBase64(bytes, true, padding);
		#end
		return HaxeBase64.urlEncode(bytes, padding);
	}

	public static function decode(text:String):Bytes
	{
		#if (lime_cffi && cpp && !macro)
		if (NativeRust.available)
		{
			final result:Null<Bytes> = NativeRust.decodeBase64(text);
			if (result == null) throw "Invalid Base64 text";
			return result;
		}
		#end
		var clean:String = ~/[\s=]/g.replace(text, "");
		clean = StringTools.replace(StringTools.replace(clean, "-", "+"), "_", "/");
		return HaxeBase64.decode(clean, false);
	}
}
