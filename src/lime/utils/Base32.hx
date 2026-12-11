package lime.utils;

import haxe.io.Bytes;

class Base32
{
	public static inline final CROCKFORD:String = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
	public static inline final RFC4648:String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

	public static function encode(bytes:Bytes, ?alphabet:String, padding:Bool = false):String
	{
		var chars:String = alphabet != null ? alphabet : CROCKFORD;
		var result:StringBuf = new StringBuf();
		var buffer:Int = 0;
		var bits:Int = 0;
		for (i in 0...bytes.length)
		{
			buffer = ((buffer << 8) | bytes.get(i)) & 0xFFFF;
			bits += 8;
			while (bits >= 5)
			{
				result.add(chars.charAt((buffer >> (bits - 5)) & 31));
				bits -= 5;
			}
		}
		if (bits > 0) result.add(chars.charAt((buffer << (5 - bits)) & 31));
		var text:String = result.toString();
		if (padding)
			while (text.length % 8 != 0)
				text += "=";
		return text;
	}

	public static function decode(text:String, ?alphabet:String):Null<Bytes>
	{
		var chars:String = alphabet != null ? alphabet : CROCKFORD;
		var crockford:Bool = chars == CROCKFORD;
		var output:haxe.io.BytesBuffer = new haxe.io.BytesBuffer();
		var buffer:Int = 0;
		var bits:Int = 0;
		for (i in 0...text.length)
		{
			var c:String = text.charAt(i).toUpperCase();
			if (c == "=" || c == "-" || c == " ") continue;
			if (crockford)
			{
				if (c == "O") c = "0";
				else if (c == "I" || c == "L") c = "1";
			}
			var value:Int = chars.indexOf(c);
			if (value < 0) return null;
			buffer = ((buffer << 5) | value) & 0xFFFF;
			bits += 5;
			if (bits >= 8)
			{
				output.addByte((buffer >> (bits - 8)) & 0xFF);
				bits -= 8;
			}
		}
		return output.getBytes();
	}

	public static function random(length:Int, ?alphabet:String):String
	{
		var chars:String = alphabet != null ? alphabet : CROCKFORD;
		var result:StringBuf = new StringBuf();
		for (_ in 0...length)
			result.add(chars.charAt(Std.random(chars.length)));
		return result.toString();
	}

	public static function group(code:String, size:Int = 4, separator:String = "-"):String
	{
		if (size <= 0) return code;
		var parts:Array<String> = [];
		var i:Int = 0;
		while (i < code.length)
		{
			parts.push(code.substr(i, size));
			i += size;
		}
		return parts.join(separator);
	}
}
