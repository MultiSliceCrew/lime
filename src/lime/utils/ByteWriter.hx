package lime.utils;

import haxe.io.Bytes;

class ByteWriter
{
	public var length(default, null):Int = 0;
	public var bigEndian:Bool = false;

	var buffer:Bytes;

	public function new(initialCapacity:Int = 64)
	{
		buffer = Bytes.alloc(initialCapacity < 8 ? 8 : initialCapacity);
	}

	function ensure(extra:Int):Void
	{
		var needed = length + extra;
		if (needed <= buffer.length) return;
		var capacity = buffer.length;
		while (capacity < needed)
			capacity *= 2;
		var grown = Bytes.alloc(capacity);
		grown.blit(0, buffer, 0, length);
		buffer = grown;
	}

	public function writeByte(value:Int):ByteWriter
	{
		ensure(1);
		buffer.set(length++, value & 0xFF);
		return this;
	}

	public function writeBool(value:Bool):ByteWriter
	{
		return writeByte(value ? 1 : 0);
	}

	public function writeInt16(value:Int):ByteWriter
	{
		ensure(2);
		if (bigEndian)
		{
			buffer.set(length, (value >> 8) & 0xFF);
			buffer.set(length + 1, value & 0xFF);
		}
		else
		{
			buffer.set(length, value & 0xFF);
			buffer.set(length + 1, (value >> 8) & 0xFF);
		}
		length += 2;
		return this;
	}

	public function writeInt32(value:Int):ByteWriter
	{
		ensure(4);
		for (i in 0...4)
		{
			var shift = bigEndian ? (3 - i) * 8 : i * 8;
			buffer.set(length + i, (value >> shift) & 0xFF);
		}
		length += 4;
		return this;
	}

	public function writeFloat(value:Float):ByteWriter
	{
		return writeInt32(haxe.io.FPHelper.floatToI32(value));
	}

	public function writeDouble(value:Float):ByteWriter
	{
		var parts = haxe.io.FPHelper.doubleToI64(value);
		if (bigEndian)
		{
			writeInt32(parts.high);
			writeInt32(parts.low);
		}
		else
		{
			writeInt32(parts.low);
			writeInt32(parts.high);
		}
		return this;
	}

	public function writeVarUInt(value:Int):ByteWriter
	{
		var v = value;
		while (true)
		{
			var part = v & 0x7F;
			v = v >>> 7;
			if (v == 0)
			{
				writeByte(part);
				return this;
			}
			writeByte(part | 0x80);
		}
	}

	public function writeVarInt(value:Int):ByteWriter
	{
		return writeVarUInt((value << 1) ^ (value >> 31));
	}

	public function writeString(value:String):ByteWriter
	{
		var bytes = Bytes.ofString(value == null ? "" : value);
		writeVarUInt(bytes.length);
		return writeBytes(bytes);
	}

	public function writeBytes(bytes:Bytes, position:Int = 0, ?count:Int):ByteWriter
	{
		var size = count == null ? bytes.length - position : count;
		if (size <= 0) return this;
		ensure(size);
		buffer.blit(length, bytes, position, size);
		length += size;
		return this;
	}

	public function writeFloatArray(values:Array<Float>):ByteWriter
	{
		writeVarUInt(values.length);
		for (value in values)
			writeFloat(value);
		return this;
	}

	public function writeIntArray(values:Array<Int>):ByteWriter
	{
		writeVarUInt(values.length);
		for (value in values)
			writeVarInt(value);
		return this;
	}

	public function writeStringArray(values:Array<String>):ByteWriter
	{
		writeVarUInt(values.length);
		for (value in values)
			writeString(value);
		return this;
	}

	public function clear():Void
	{
		length = 0;
	}

	public function getBytes():Bytes
	{
		return buffer.sub(0, length);
	}
}
