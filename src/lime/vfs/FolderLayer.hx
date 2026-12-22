package lime.vfs;

#if sys
import haxe.io.Bytes;
import sys.FileSystem;
import sys.io.File;

/**
	A folder on the disk. Only the folders that are looked at are read, so a big one costs nothing to mount.

	Windows and macOS do not care about upper and lower case in file names, Linux and Android do. With
	`VirtualFileSystem.ignoreCase`, files that a mod names with the wrong case are found on all of them.
**/
class FolderLayer extends FileLayer
{
	/**
		The folder on the disk.
	**/
	public var folder(default, null):String;

	@:noCompletion private var __listings:Map<String, FolderListing> = new Map();
	@:noCompletion private var __mutex:sys.thread.Mutex = new sys.thread.Mutex();

	/**
		@param writable Whether files may be saved to the folder. It is created when the first one is.
	**/
	public function new(folder:String, writable:Bool = false, ?name:String)
	{
		folder = StringTools.replace(folder, "\\", "/");
		while (folder.length > 1 && StringTools.endsWith(folder, "/"))
			folder = folder.substr(0, folder.length - 1);

		super(name != null ? name : folder.split("/").pop());
		this.folder = folder;
		this.writable = writable;
	}

	public override function find(path:String, ignoreCase:Bool):Null<String>
	{
		return resolve(path, ignoreCase, false);
	}

	public override function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		if (path == "") return FileSystem.exists(folder) ? "" : null;
		return resolve(path, ignoreCase, true);
	}

	public override function getBytes(path:String):Null<Bytes>
	{
		try
		{
			return File.getBytes(real(path));
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	public override function getSize(path:String):Int
	{
		try
		{
			return FileSystem.stat(real(path)).size;
		}
		catch (e:Dynamic)
		{
			return -1;
		}
	}

	public override function getTime(path:String):Float
	{
		try
		{
			return FileSystem.stat(real(path)).mtime.getTime();
		}
		catch (e:Dynamic)
		{
			return 0;
		}
	}

	public override function getRealPath(path:String):Null<String>
	{
		return real(path);
	}

	public override function files():Array<String>
	{
		var result:Array<String> = [];
		collect("", result);
		return result;
	}

	public override function save(path:String, bytes:Bytes):Bool
	{
		if (!writable) return false;
		var target = real(path);
		try
		{
			var parent = haxe.io.Path.directory(target);
			if (parent != "" && !FileSystem.exists(parent)) FileSystem.createDirectory(parent);
			File.saveBytes(target, bytes);
		}
		catch (e:Dynamic)
		{
			return false;
		}
		forget();
		return true;
	}

	public override function delete(path:String):Bool
	{
		if (!writable) return false;
		try
		{
			FileSystem.deleteFile(real(path));
		}
		catch (e:Dynamic)
		{
			return false;
		}
		forget();
		return true;
	}

	public override function refresh():Bool
	{
		__mutex.acquire();
		var changed = false;
		for (path in __listings.keys())
		{
			var listing = __listings.get(path);
			var now = read(path, true);
			if (now == null || now.stamp != listing.stamp)
			{
				changed = true;
				break;
			}
		}
		if (changed) __listings = new Map();
		__mutex.release();
		return changed;
	}

	private inline function real(path:String):String
	{
		return path == "" ? folder : folder + "/" + path;
	}

	private function forget():Void
	{
		__mutex.acquire();
		__listings = new Map();
		__mutex.release();
	}

	private function collect(path:String, result:Array<String>):Void
	{
		var listing = list(path);
		if (listing == null) return;
		var prefix = path == "" ? "" : path + "/";
		for (name in listing.names)
		{
			if (listing.entries.get(name)) collect(prefix + name, result);
			else result.push(prefix + name);
		}
	}

	private function list(path:String):Null<FolderListing>
	{
		__mutex.acquire();
		var listing = __listings.get(path);
		if (listing == null)
		{
			listing = read(path, false);
			if (listing != null) __listings.set(path, listing);
		}
		__mutex.release();
		return listing;
	}

	private function read(path:String, times:Bool):Null<FolderListing>
	{
		var place = real(path);
		var names:Array<String>;
		try
		{
			if (!FileSystem.exists(place) || !FileSystem.isDirectory(place)) return null;
			names = FileSystem.readDirectory(place);
		}
		catch (e:Dynamic)
		{
			return null;
		}

		names.sort(function(a, b) return a < b ? -1 : (a > b ? 1 : 0));
		var entries:Map<String, Bool> = new Map();
		var lower:Map<String, String> = new Map();
		var stamp = new StringBuf();
		for (name in names)
		{
			var directory = false;
			try
			{
				directory = FileSystem.isDirectory(place + "/" + name);
				if (!directory)
				{
					var stat = FileSystem.stat(place + "/" + name);
					stamp.add(name + ":" + stat.size + ":" + stat.mtime.getTime() + "\n");
				}
				else stamp.add(name + "/\n");
			}
			catch (e:Dynamic) {}
			entries.set(name, directory);
			var key = name.toLowerCase();
			if (!lower.exists(key)) lower.set(key, name);
		}
		return {names: names, entries: entries, lower: lower, stamp: stamp.toString()};
	}

	private function resolve(path:String, ignoreCase:Bool, wantsFolder:Bool):Null<String>
	{
		var parts = path.split("/");
		var found = "";
		for (i in 0...parts.length)
		{
			var listing = list(found);
			if (listing == null) return null;
			var name = parts[i];
			if (!listing.entries.exists(name))
			{
				name = ignoreCase ? listing.lower.get(name.toLowerCase()) : null;
				if (name == null) return null;
			}
			if (listing.entries.get(name) != (i < parts.length - 1 || wantsFolder)) return null;
			found = found == "" ? name : found + "/" + name;
		}
		return found;
	}
}

private typedef FolderListing =
{
	var names:Array<String>;
	var entries:Map<String, Bool>;
	var lower:Map<String, String>;
	var stamp:String;
}
#end
