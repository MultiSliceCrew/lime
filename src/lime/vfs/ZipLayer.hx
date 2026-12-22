package lime.vfs;

import haxe.io.Bytes;
import haxe.io.BytesInput;
import lime._internal.format.Deflate;
import lime.utils.Hash;
import lime.utils.Log;
#if sys
import sys.io.File;
import sys.io.FileInput;
import sys.io.FileSeek;
#end

/**
	The files of a `.zip`, read one at a time when they are needed. Nothing is written to the disk, and only the list
	of files stays in memory.
**/
class ZipLayer extends FileLayer
{
	/**
		The folder inside of the zip that everything is in, which is left out of the paths. Zips of mods often have one.
	**/
	public var root(default, null):String = "";

	/**
		Whether the checksum of every file is checked when it is read. A damaged file then counts as missing.
	**/
	public var verify:Bool = true;

	@:noCompletion private var __entries:Map<String, ZipFile> = new Map();
	@:noCompletion private var __index:PathIndex = new PathIndex();
	@:noCompletion private var __bytes:Bytes;
	#if sys
	@:noCompletion private var __path:String;
	@:noCompletion private var __input:FileInput;
	@:noCompletion private var __mutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end

	private function new(name:String)
	{
		super(name);
	}

	/**
		Opens a zip that is in memory. Throws a message when it can not be read.
		@param skipRoot When every file is in the same folder, leave that folder out of the paths.
	**/
	public static function fromBytes(bytes:Bytes, name:String = "zip", skipRoot:Bool = true):ZipLayer
	{
		var layer = new ZipLayer(name);
		layer.__bytes = bytes;
		layer.open(bytes.length, skipRoot);
		return layer;
	}

	#if sys
	/**
		Opens a zip on the disk, which stays open until the layer is closed. Throws a message when it can not be read.
	**/
	public static function fromFile(path:String, ?name:String, skipRoot:Bool = true):ZipLayer
	{
		var layer = new ZipLayer(name != null ? name : haxe.io.Path.withoutDirectory(path));
		layer.__path = path;
		layer.__input = File.read(path, true);
		try
		{
			layer.__input.seek(0, FileSeek.SeekEnd);
			layer.open(layer.__input.tell(), skipRoot);
		}
		catch (e:Dynamic)
		{
			layer.close();
			throw e;
		}
		return layer;
	}
	#end

	public override function find(path:String, ignoreCase:Bool):Null<String>
	{
		return __index.find(path, ignoreCase);
	}

	public override function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		return __index.findFolder(path, ignoreCase);
	}

	public override function getBytes(path:String):Null<Bytes>
	{
		var entry = __entries.get(path);
		if (entry == null) return null;
		if (entry.size == 0) return Bytes.alloc(0);

		try
		{
			// The name and extra fields here may have another length than in the list at the end.
			var header = read(entry.offset, 30);
			if (header.getInt32(0) != 0x04034B50) throw "the file header is damaged";
			var start = entry.offset + 30 + header.getUInt16(26) + header.getUInt16(28);
			var data = read(start, entry.compressed);

			if (entry.method == 8)
			{
				data = Deflate.decompress(data);
				if (data == null || data.length != entry.size) throw "the data is damaged";
			}
			if (verify && Hash.crc32(data) != entry.crc) throw "the checksum does not match";
			return data;
		}
		catch (e:Dynamic)
		{
			Log.warn('Could not read "$path" from the zip "$name": $e');
			return null;
		}
	}

	public override function getSize(path:String):Int
	{
		var entry = __entries.get(path);
		return entry == null ? -1 : entry.size;
	}

	public override function getTime(path:String):Float
	{
		var entry = __entries.get(path);
		return entry == null ? 0 : entry.time;
	}

	public override function files():Array<String>
	{
		return __index.files();
	}

	public override function close():Void
	{
		#if sys
		if (__input != null)
		{
			__input.close();
			__input = null;
		}
		#end
		__bytes = null;
	}

	private function read(position:Int, length:Int):Bytes
	{
		if (position < 0 || length < 0) throw "the zip is damaged";
		#if sys
		if (__path != null)
		{
			__mutex.acquire();
			try
			{
				if (__input == null) __input = File.read(__path, true);
				__input.seek(position, FileSeek.SeekBegin);
				var data = __input.read(length);
				__mutex.release();
				return data;
			}
			catch (e:Dynamic)
			{
				__mutex.release();
				throw "the zip ends too soon";
			}
		}
		#end
		if (__bytes == null || position + length > __bytes.length) throw "the zip ends too soon";
		return __bytes.sub(position, length);
	}

	private function open(total:Int, skipRoot:Bool):Void
	{
		// The end record is the last thing in the file, before a comment of up to 64 KB.
		var tailLength = total < 65557 ? total : 65557;
		if (tailLength < 22) throw 'The file "$name" is not a zip';
		var tail = read(total - tailLength, tailLength);
		var at = tailLength - 22;
		while (at >= 0 && tail.getInt32(at) != 0x06054B50) at--;
		if (at < 0) throw 'The file "$name" is not a zip';

		var count = tail.getUInt16(at + 10);
		var size = tail.getInt32(at + 12);
		var offset = tail.getInt32(at + 16);
		if (count == 0xFFFF || offset == -1) throw 'The zip "$name" is in the Zip64 format, which is not supported';

		var directory = read(offset, size);
		var found:Array<ZipFile> = [];
		var position = 0;
		for (_ in 0...count)
		{
			if (position + 46 > size || directory.getInt32(position) != 0x02014B50) throw 'The zip "$name" is damaged';
			var flags = directory.getUInt16(position + 8);
			var method = directory.getUInt16(position + 10);
			var nameLength = directory.getUInt16(position + 28);
			var path = directory.getString(position + 46, nameLength);
			var entry:ZipFile = {
				path: path,
				method: method,
				time: dosTime(directory.getUInt16(position + 12), directory.getUInt16(position + 14)),
				crc: directory.getInt32(position + 16),
				compressed: directory.getInt32(position + 20),
				size: directory.getInt32(position + 24),
				offset: directory.getInt32(position + 42)
			};
			position += 46 + nameLength + directory.getUInt16(position + 30) + directory.getUInt16(position + 32);

			if (StringTools.endsWith(path, "/")) continue;
			// A path that leaves the zip is an attack or a mistake.
			entry.path = VirtualFileSystem.normalize(path);
			if (entry.path == null || entry.path == "") continue;
			if (StringTools.startsWith(entry.path, "__MACOSX/") || StringTools.endsWith(entry.path, ".DS_Store")) continue;
			if ((flags & 1) != 0 || (method != 0 && method != 8))
			{
				Log.warn('"$path" in the zip "$name" is ${(flags & 1) != 0 ? "encrypted" : "compressed with an unknown method"}, it is left out');
				continue;
			}
			found.push(entry);
		}

		if (skipRoot) root = commonFolder(found);
		for (entry in found)
		{
			if (root != "") entry.path = entry.path.substr(root.length + 1);
			__entries.set(entry.path, entry);
			__index.add(entry.path);
		}
	}

	private static function commonFolder(entries:Array<ZipFile>):String
	{
		var folder:String = null;
		for (entry in entries)
		{
			var slash = entry.path.indexOf("/");
			if (slash == -1) return "";
			var first = entry.path.substr(0, slash);
			if (folder == null) folder = first;
			else if (folder != first) return "";
		}
		return folder == null ? "" : folder;
	}

	private static function dosTime(time:Int, date:Int):Float
	{
		var month = ((date >> 5) & 15) - 1;
		if (month < 0) return 0;
		return new Date(1980 + (date >> 9), month, date & 31, time >> 11, (time >> 5) & 63, (time & 31) * 2).getTime();
	}
}

private typedef ZipFile =
{
	var path:String;
	var method:Int;
	var time:Float;
	var crc:Int;
	var compressed:Int;
	var size:Int;
	var offset:Int;
}
