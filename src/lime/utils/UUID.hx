package lime.utils;

import haxe.io.Bytes;

class UUID
{
	public static final NIL:String = "00000000-0000-0000-0000-000000000000";

	static var lastMillis:Float = -1;
	static var sequence:Int = 0;

	public static function v4():String
	{
		var bytes = randomBytes(16);
		bytes.set(6, (bytes.get(6) & 0x0F) | 0x40);
		bytes.set(8, (bytes.get(8) & 0x3F) | 0x80);
		return format(bytes);
	}

	public static function v7():String
	{
		var millis = Math.ffloor(Date.now().getTime());
		if (millis <= lastMillis)
		{
			sequence = (sequence + 1) & 0xFFF;
			if (sequence == 0) millis = lastMillis + 1;
			else millis = lastMillis;
		}
		else
		{
			sequence = Std.random(0x800);
		}
		lastMillis = millis;
		var bytes = randomBytes(16);
		var value = millis;
		var i = 5;
		while (i >= 0)
		{
			var b = value % 256;
			bytes.set(i, Std.int(b));
			value = (value - b) / 256;
			i--;
		}
		bytes.set(6, 0x70 | ((sequence >> 8) & 0x0F));
		bytes.set(7, sequence & 0xFF);
		bytes.set(8, (bytes.get(8) & 0x3F) | 0x80);
		return format(bytes);
	}

	public static function timestampOf(uuid:String):Null<Float>
	{
		if (!isValid(uuid) || version(uuid) != 7) return null;
		var hex = StringTools.replace(uuid, "-", "").substr(0, 12);
		var value:Float = 0.0;
		for (i in 0...12)
			value = value * 16.0 + "0123456789abcdef".indexOf(hex.charAt(i).toLowerCase());
		return value;
	}

	public static function isValid(uuid:String):Bool
	{
		return uuid != null && ~/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.match(uuid);
	}

	public static function version(uuid:String):Int
	{
		if (!isValid(uuid)) return -1;
		return Std.parseInt("0x" + uuid.charAt(14));
	}

	public static function short(length:Int = 12):String
	{
		var alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
		var bytes = randomBytes(length);
		var buffer = new StringBuf();
		for (i in 0...length)
			buffer.add(alphabet.charAt(bytes.get(i) % alphabet.length));
		return buffer.toString();
	}

	static function randomBytes(count:Int):Bytes
	{
		var bytes = Bytes.alloc(count);
		#if sys
		try
		{
			if (sys.FileSystem.exists("/dev/urandom"))
			{
				var input = sys.io.File.read("/dev/urandom", true);
				var read = input.read(count);
				input.close();
				if (read.length == count) return read;
			}
		}
		catch (_:Dynamic) {}
		#elseif js
		try
		{
			var crypto:Dynamic = js.Syntax.code("(typeof globalThis !== 'undefined' && globalThis.crypto) ? globalThis.crypto : null");
			if (crypto != null)
			{
				var array = new js.lib.Uint8Array(count);
				crypto.getRandomValues(array);
				for (i in 0...count)
					bytes.set(i, array[i]);
				return bytes;
			}
		}
		catch (_:Dynamic) {}
		#end
		var seed = Std.int(haxe.Timer.stamp() * 1000000) ^ Std.random(0x7FFFFFFF);
		for (i in 0...count)
		{
			seed ^= seed << 13;
			seed ^= seed >>> 17;
			seed ^= seed << 5;
			bytes.set(i, (seed ^ Std.random(256)) & 0xFF);
		}
		return bytes;
	}

	static function format(bytes:Bytes):String
	{
		var hex = bytes.toHex();
		return hex.substr(0, 8) + "-" + hex.substr(8, 4) + "-" + hex.substr(12, 4) + "-" + hex.substr(16, 4) + "-" + hex.substr(20, 12);
	}
}
