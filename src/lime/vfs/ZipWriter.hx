package lime.vfs;

import haxe.io.Bytes;
import haxe.io.BytesOutput;
import lime._internal.format.Deflate;
import lime.utils.Hash;

/**
	Makes a `.zip` in memory.

	```haxe
	var zip = new ZipWriter();
	zip.add("data/song.json", Bytes.ofString(json));
	File.saveBytes("song.zip", zip.finish());
	```
**/
class ZipWriter
{
	/**
		How many files were added.
	**/
	public var count(default, null):Int = 0;

	@:noCompletion private var __output:BytesOutput = new BytesOutput();
	@:noCompletion private var __directory:BytesOutput = new BytesOutput();

	public function new() {}

	/**
		Adds a file. Files that do not get smaller, like images and sounds, are stored as they are.
		@param level How hard to compress, from `0` (not at all) to `9`, or `-1` for the usual.
	**/
	public function add(path:String, bytes:Bytes, level:Int = -1, ?modified:Date):Void
	{
		var name = Bytes.ofString(path);
		var packed = level == 0 || bytes.length == 0 ? null : Deflate.compress(bytes, level);
		var method = packed != null && packed.length < bytes.length ? 8 : 0;
		var data = method == 8 ? packed : bytes;
		var crc = Hash.crc32(bytes);
		var date = modified != null ? modified : Date.now();
		var time = (date.getHours() << 11) | (date.getMinutes() << 5) | (date.getSeconds() >> 1);
		var day = ((date.getFullYear() - 1980) << 9) | ((date.getMonth() + 1) << 5) | date.getDate();
		var offset = __output.length;

		__output.writeInt32(0x04034B50);
		header(__output, method, time, day, crc, data.length, bytes.length, name.length);
		__output.write(name);
		__output.write(data);

		__directory.writeInt32(0x02014B50);
		__directory.writeUInt16(20);
		header(__directory, method, time, day, crc, data.length, bytes.length, name.length);
		__directory.writeUInt16(0);
		__directory.writeUInt16(0);
		__directory.writeUInt16(0);
		__directory.writeInt32(0);
		__directory.writeInt32(offset);
		__directory.write(name);
		count++;
	}

	/**
		Ends the zip and returns it.
	**/
	public function finish():Bytes
	{
		var offset = __output.length;
		var directory = __directory.getBytes();
		__output.write(directory);
		__output.writeInt32(0x06054B50);
		__output.writeUInt16(0);
		__output.writeUInt16(0);
		__output.writeUInt16(count);
		__output.writeUInt16(count);
		__output.writeInt32(directory.length);
		__output.writeInt32(offset);
		__output.writeUInt16(0);
		return __output.getBytes();
	}

	private static function header(output:BytesOutput, method:Int, time:Int, day:Int, crc:Int, compressed:Int, size:Int, nameLength:Int):Void
	{
		output.writeUInt16(20);
		output.writeUInt16(0x0800); // the name is UTF-8
		output.writeUInt16(method);
		output.writeUInt16(time);
		output.writeUInt16(day);
		output.writeInt32(crc);
		output.writeInt32(compressed);
		output.writeInt32(size);
		output.writeUInt16(nameLength);
		output.writeUInt16(0);
	}
}
