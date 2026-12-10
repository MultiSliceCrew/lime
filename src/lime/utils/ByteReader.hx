package lime.utils;

import haxe.io.Bytes;

class ByteReader
{
	public var position:Int;
	public var bigEndian:Bool = false;
	public var length(get, never):Int;
	public var remaining(get, never):Int;

	var bytes:Bytes;
	var end:Int;

	public function new(bytes:Bytes, position:Int = 0, ?length:Int)
	{
		this.bytes = bytes;
		this.position = position;
		end = length == null ? bytes.length : position + length;
		if (end > bytes.length) end = bytes.length;
	}

	inline function get_length():Int
	{
		return end;
	}

	inline function get_remaining():Int
	{
		return end - position;
	}

	function need(count:Int):Void
	{
		if (position + count > end) throw 'ByteReader: tried to read $count bytes with only ${end - position} left';
	}

	public function readByte():Int
	{
		need(1);
		return bytes.get(position++);
	}

	public function readBool():Bool
	{
		return readByte() != 0;
	}

	public function readInt16():Int
	{
		need(2);
		var a = bytes.get(position);
		var b = bytes.get(position + 1);
		position += 2;
		var value = bigEndian ? (a << 8) | b : a | (b << 8);
		return value >= 0x8000 ? value - 0x10000 : value;
	}

	public function readUInt16():Int
	{
		return readInt16() & 0xFFFF;
	}

	public function readInt32():Int
	{
		need(4);
		var value = 0;
		for (i in 0...4)
		{
			var shift = bigEndian ? (3 - i) * 8 : i * 8;
			value |= bytes.get(position + i) << shift;
		}
		position += 4;
		return value;
	}

	public function readFloat():Float
	{
		return haxe.io.FPHelper.i32ToFloat(readInt32());
	}

	public function readDouble():Float
	{
		var first = readInt32();
		var second = readInt32();
		return bigEndian ? haxe.io.FPHelper.i64ToDouble(second, first) : haxe.io.FPHelper.i64ToDouble(first, second);
	}

	public function readVarUInt():Int
	{
		var result = 0;
		var shift = 0;
		while (true)
		{
			if (shift > 28) throw 'ByteReader: varint is too long';
			var part = readByte();
			result |= (part & 0x7F) << shift;
			if (part & 0x80 == 0) return result;
			shift += 7;
		}
	}

	public function readVarInt():Int
	{
		var raw = readVarUInt();
		return (raw >>> 1) ^ -(raw & 1);
	}

	public function readString():String
	{
		var size = readVarUInt();
		need(size);
		var value = bytes.getString(position, size);
		position += size;
		return value;
	}

	public function readBytes(count:Int):Bytes
	{
		need(count);
		var result = bytes.sub(position, count);
		position += count;
		return result;
	}

	public function readFloatArray():Array<Float>
	{
		return [for (_ in 0...readVarUInt()) readFloat()];
	}

	public function readIntArray():Array<Int>
	{
		return [for (_ in 0...readVarUInt()) readVarInt()];
	}

	public function readStringArray():Array<String>
	{
		return [for (_ in 0...readVarUInt()) readString()];
	}

	public function skip(count:Int):Void
	{
		need(count);
		position += count;
	}
}
