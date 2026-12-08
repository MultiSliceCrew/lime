package lime.system;

#if sys
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import sys.FileSystem;
import sys.io.File;

class AtomicFile
{
	public static var keepBackup:Bool = true;

	static inline var MAGIC:Int = 0x3146414C;
	static inline var HEADER_SIZE:Int = 12;

	public static function saveBytes(path:String, bytes:Bytes, ?backup:Bool):Bool
	{
		final temp:String = path + ".tmp";
		try
		{
			ensureDirectory(path);
			final output = File.write(temp, true);
			output.writeBytes(bytes, 0, bytes.length);
			output.flush();
			output.close();
			if (!FileSystem.exists(temp) || FileSystem.stat(temp).size != bytes.length) throw "Short write";
			replace(temp, path, backup ?? keepBackup);
			return true;
		}
		catch (e:Dynamic)
		{
			try
			{
				if (FileSystem.exists(temp)) FileSystem.deleteFile(temp);
			}
			catch (_:Dynamic) {}
			return false;
		}
	}

	public static function saveContent(path:String, content:String, ?backup:Bool):Bool
	{
		return saveBytes(path, Bytes.ofString(content), backup);
	}

	public static function getBytes(path:String):Null<Bytes>
	{
		for (candidate in candidates(path))
		{
			try
			{
				if (FileSystem.exists(candidate)) return File.getBytes(candidate);
			}
			catch (_:Dynamic) {}
		}
		return null;
	}

	public static function getContent(path:String):Null<String>
	{
		final bytes:Null<Bytes> = getBytes(path);
		return bytes == null ? null : bytes.toString();
	}

	public static function saveChecked(path:String, bytes:Bytes, ?backup:Bool):Bool
	{
		final output = new BytesOutput();
		output.writeInt32(MAGIC);
		output.writeInt32(bytes.length);
		output.writeInt32(Crc32.make(bytes));
		output.writeBytes(bytes, 0, bytes.length);
		return saveBytes(path, output.getBytes(), backup);
	}

	public static function loadChecked(path:String):Null<Bytes>
	{
		for (candidate in candidates(path))
		{
			try
			{
				if (!FileSystem.exists(candidate)) continue;
				final data:Bytes = File.getBytes(candidate);
				final payload:Null<Bytes> = unwrap(data);
				if (payload != null) return payload;
			}
			catch (_:Dynamic) {}
		}
		return null;
	}

	public static function isValid(path:String):Bool
	{
		try
		{
			return FileSystem.exists(path) && unwrap(File.getBytes(path)) != null;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public static function restoreBackup(path:String):Bool
	{
		final backupPath:String = path + ".bak";
		if (!FileSystem.exists(backupPath)) return false;
		try
		{
			if (FileSystem.exists(path)) FileSystem.deleteFile(path);
			File.copy(backupPath, path);
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public static function delete(path:String):Void
	{
		for (candidate in [path, path + ".bak", path + ".tmp"])
		{
			try
			{
				if (FileSystem.exists(candidate)) FileSystem.deleteFile(candidate);
			}
			catch (_:Dynamic) {}
		}
	}

	static function unwrap(data:Bytes):Null<Bytes>
	{
		if (data.length < HEADER_SIZE || data.getInt32(0) != MAGIC) return null;
		final length:Int = data.getInt32(4);
		if (length < 0 || length != data.length - HEADER_SIZE) return null;
		final payload:Bytes = data.sub(HEADER_SIZE, length);
		return Crc32.make(payload) == data.getInt32(8) ? payload : null;
	}

	static function candidates(path:String):Array<String>
	{
		return [path, path + ".tmp", path + ".bak"];
	}

	static function replace(temp:String, path:String, backup:Bool):Void
	{
		if (FileSystem.exists(path))
		{
			if (backup)
			{
				final backupPath:String = path + ".bak";
				if (FileSystem.exists(backupPath)) FileSystem.deleteFile(backupPath);
				FileSystem.rename(path, backupPath);
			}
			else
			{
				FileSystem.deleteFile(path);
			}
		}
		FileSystem.rename(temp, path);
	}

	static function ensureDirectory(path:String):Void
	{
		final directory:String = haxe.io.Path.directory(path);
		if (directory.length > 0 && !FileSystem.exists(directory)) FileSystem.createDirectory(directory);
	}
}
#end
