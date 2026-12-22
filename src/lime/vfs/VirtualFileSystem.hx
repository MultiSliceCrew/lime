package lime.vfs;

import haxe.io.Bytes;
import lime.app.Event;
import lime.utils.Assets;
import lime.utils.Glob;

/**
	Many places with files seen as one: the assets of the game, folders, zips and memory, each a layer that can cover
	the ones below. A mod is a layer over the assets, taking it off brings the originals back, and nothing on the disk
	is touched.

	```haxe
	var files = new VirtualFileSystem();
	files.mountLibrary("default");
	files.mountFolder("mods/my-mod", 10);
	files.mountZip("mods/other.zip", 20);

	files.getText("data/song.json"); // from other.zip, my-mod or the assets, in this order
	files.install();                 // from now on Lime, OpenFL and Flixel load assets through it too
	```
**/
class VirtualFileSystem
{
	/**
		Finds files named with the wrong upper or lower case. An exact match in the same layer always comes first.
	**/
	public var ignoreCase:Bool = true;

	/**
		The layers, from the one on top to the one at the bottom.
	**/
	public var layers(default, null):Array<FileLayer> = [];

	/**
		Called after a layer is mounted, unmounted, moved, turned on or off, and when files change.
	**/
	public var onChange = new Event<Void->Void>();

	/**
		The asset library made by `install`.
	**/
	public var library(default, null):VirtualAssetLibrary;

	@:noCompletion private var __mounted:Int = 0;

	public function new() {}

	/**
		Adds a layer.
		@param priority Higher ones cover lower ones. Among equals, the last one mounted covers the others.
		@param mountPoint The folder its files appear in, the root by default.
	**/
	public function mount<T:FileLayer>(layer:T, priority:Int = 0, mountPoint:String = ""):T
	{
		var target:FileLayer = layer;
		var place = normalize(mountPoint);
		if (place == null) throw 'Can not mount at "$mountPoint"';
		if (@:privateAccess target.__system != null) @:privateAccess target.__system.unmount(target, false);

		@:privateAccess
		{
			target.mountPoint = place;
			target.priority = priority;
			target.__order = ++__mounted;
			target.__system = this;
		}
		layers.push(target);
		__sort();
		return layer;
	}

	#if sys
	public function mountFolder(folder:String, priority:Int = 0, mountPoint:String = "", writable:Bool = false):FolderLayer
	{
		return mount(new FolderLayer(folder, writable), priority, mountPoint);
	}

	/**
		Mounts a zip on the disk without extracting it. Throws a message when it can not be read.
	**/
	public function mountZip(path:String, priority:Int = 0, mountPoint:String = ""):ZipLayer
	{
		return mount(ZipLayer.fromFile(path), priority, mountPoint);
	}
	#end

	public function mountZipBytes(bytes:Bytes, name:String, priority:Int = 0, mountPoint:String = ""):ZipLayer
	{
		return mount(ZipLayer.fromBytes(bytes, name), priority, mountPoint);
	}

	public function mountMemory(name:String = "memory", priority:Int = 0, mountPoint:String = ""):MemoryLayer
	{
		return mount(new MemoryLayer(name), priority, mountPoint);
	}

	/**
		Mounts an asset library of the game, usually at the bottom.
		@return The layer, or `null` when there is no library with that name.
	**/
	public function mountLibrary(name:String = "default", priority:Int = -1000, mountPoint:String = ""):Null<LibraryLayer>
	{
		var source = Assets.getLibrary(name);
		if (source == null || source == library) return null;
		return mount(new LibraryLayer(source, name), priority, mountPoint);
	}

	/**
		Removes a layer.
		@param close Whether to let go of its open files. Pass `false` to mount it again somewhere else.
	**/
	public function unmount(layer:FileLayer, close:Bool = true):Bool
	{
		if (!layers.remove(layer)) return false;
		@:privateAccess layer.__system = null;
		if (close) layer.close();
		__changed();
		return true;
	}

	public function unmountAll():Void
	{
		for (layer in layers.copy()) unmount(layer);
	}

	public function getLayer(name:String):Null<FileLayer>
	{
		for (layer in layers)
			if (layer.name == name) return layer;
		return null;
	}

	public function exists(path:String):Bool
	{
		return find(path) != null;
	}

	public function isFolder(path:String):Bool
	{
		var clean = normalize(path);
		if (clean == null) return false;
		if (clean == "") return true;
		for (layer in layers)
		{
			if (!layer.enabled) continue;
			var mountPoint = layer.mountPoint;
			if (mountPoint == clean || inside(mountPoint, clean) != null) return true;
			var local = inside(clean, mountPoint);
			if (local != null && layer.findFolder(local, ignoreCase) != null) return true;
		}
		return false;
	}

	/**
		Finds which layer a file comes from.
	**/
	public function find(path:String):Null<FoundFile>
	{
		var clean = normalize(path);
		if (clean == null || clean == "") return null;
		for (layer in layers)
		{
			var found = findIn(layer, clean);
			if (found != null) return found;
		}
		return null;
	}

	/**
		Every layer with a file, from the bottom to the top, for data that mods add to instead of replacing.
	**/
	public function findAll(path:String):Array<FoundFile>
	{
		var result:Array<FoundFile> = [];
		var clean = normalize(path);
		if (clean == null || clean == "") return result;
		for (layer in layers)
		{
			var found = findIn(layer, clean);
			if (found != null) result.unshift(found);
		}
		return result;
	}

	public function getBytes(path:String):Null<Bytes>
	{
		var found = find(path);
		return found == null ? null : found.layer.getBytes(found.path);
	}

	/**
		The contents of a text file, without the byte order mark some programs write at the start.
	**/
	public function getText(path:String):Null<String>
	{
		return textOf(getBytes(path));
	}

	/**
		The size of a file in bytes, or `-1` when it does not exist or its size is not known.
	**/
	public function getSize(path:String):Int
	{
		var found = find(path);
		return found == null ? -1 : found.layer.getSize(found.path);
	}

	/**
		When a file changed, in milliseconds since 1970, or `0` when it is not known.
	**/
	public function getTime(path:String):Float
	{
		var found = find(path);
		return found == null ? 0 : found.layer.getTime(found.path);
	}

	/**
		The path of a file on the disk, for code that needs one, or `null` when it is in a zip or in memory.
	**/
	public function getRealPath(path:String):Null<String>
	{
		var found = find(path);
		return found == null ? null : found.layer.getRealPath(found.path);
	}

	/**
		The names of the files and folders in a folder, from every layer. Folders end with `/`.
	**/
	public function list(folder:String = ""):Array<String>
	{
		var clean = normalize(folder);
		if (clean == null) return [];
		var names:Map<String, String> = new Map();
		var prefix = clean == "" ? 0 : clean.length + 1;
		for (path in files(clean))
		{
			var rest = path.substr(prefix);
			var slash = rest.indexOf("/");
			var name = slash == -1 ? rest : rest.substr(0, slash + 1);
			var key = ignoreCase ? name.toLowerCase() : name;
			if (!names.exists(key)) names.set(key, name);
		}
		var result = [for (name in names) name];
		result.sort(compare);
		return result;
	}

	/**
		The paths of every file in a folder and the ones inside of it, each once even when many layers have it.
		@param pattern Only files that match a `Glob` pattern, like `*.png` for the files right in this folder.
	**/
	public function files(folder:String = "", ?pattern:String):Array<String>
	{
		var clean = normalize(folder);
		if (clean == null) return [];
		var seen:Map<String, Bool> = new Map();
		var result:Array<String> = [];
		for (layer in layers)
		{
			if (!layer.enabled) continue;
			var place = layer.mountPoint;
			for (file in layer.files())
			{
				var path = place == "" ? file : place + "/" + file;
				var local = inside(path, clean);
				if (local == null || local == "") continue;
				var key = ignoreCase ? path.toLowerCase() : path;
				if (seen.exists(key)) continue;
				seen.set(key, true);
				if (pattern == null || Glob.matches(pattern, local, ignoreCase)) result.push(clean == "" ? path : clean + "/" + local);
			}
		}
		result.sort(compare);
		return result;
	}

	/**
		Saves a file to the highest layer that can be written to.
		@return Whether there was one and it worked.
	**/
	public function saveBytes(path:String, bytes:Bytes):Bool
	{
		var clean = normalize(path);
		if (clean == null || clean == "") return false;
		for (layer in layers)
		{
			if (!layer.enabled || !layer.writable) continue;
			var local = inside(clean, layer.mountPoint);
			if (local == null || local == "") continue;
			// Keeps the case of a file that is already there, instead of making a second one.
			var existing = layer.find(local, ignoreCase);
			if (!layer.save(existing != null ? existing : local, bytes)) continue;
			__changed();
			return true;
		}
		return false;
	}

	public function saveText(path:String, text:String):Bool
	{
		return saveBytes(path, Bytes.ofString(text));
	}

	/**
		Deletes a file from the highest layer that has it and can be written to. The same file in a layer below
		shows up again.
	**/
	public function delete(path:String):Bool
	{
		var clean = normalize(path);
		if (clean == null || clean == "") return false;
		for (layer in layers)
		{
			if (!layer.writable) continue;
			var found = findIn(layer, clean);
			if (found == null || !layer.delete(found.path)) continue;
			__changed();
			return true;
		}
		return false;
	}

	/**
		Looks for files that changed outside of the game. Call it now and then to reload mods while they are edited.
		@return Whether something changed, in which case `onChange` was called too.
	**/
	public function refresh():Bool
	{
		var changed = false;
		for (layer in layers)
			if (layer.refresh()) changed = true;
		if (changed) __changed();
		return changed;
	}

	/**
		Packs the files as they are seen now into a zip.
	**/
	public function pack(folder:String = "", ?pattern:String):Bytes
	{
		var clean = normalize(folder);
		var zip = new ZipWriter();
		var prefix = clean == null || clean == "" ? 0 : clean.length + 1;
		for (path in files(folder, pattern))
		{
			var bytes = getBytes(path);
			if (bytes != null) zip.add(path.substr(prefix), bytes);
		}
		return zip.finish();
	}

	/**
		Makes `Assets`, and with it OpenFL and Flixel, load from here. The library that had the name until now becomes
		the bottom layer, unless it already is one.
		@param name The asset library to take the place of. `default` is the one used by paths without a library.
	**/
	public function install(name:String = "default"):VirtualAssetLibrary
	{
		if (library == null)
		{
			var mounted = false;
			var current = Assets.getLibrary(name);
			for (layer in layers)
				if ((layer is LibraryLayer) && cast(layer, LibraryLayer).library == current) mounted = true;
			if (!mounted) mountLibrary(name);
			library = new VirtualAssetLibrary(this);
		}
		@:privateAccess
		{
			// `Assets.registerLibrary` would unload the old one, whose files are needed here.
			var old = Assets.libraries.get(name);
			if (old == library) return library;
			if (old != null) old.onChange.remove(Assets.library_onChange);
			Assets.libraries.remove(name);
		}
		Assets.registerLibrary(name, library);
		library.clear();
		return library;
	}

	/**
		Cleans a path: `\` becomes `/`, and empty parts, `.` and `..` are resolved. Returns `null` for a path that
		leaves the root, so files outside of the mounted places can not be reached.
	**/
	public static function normalize(path:String):Null<String>
	{
		if (path == null) return null;
		if (path.indexOf("\\") == -1 && path.indexOf("//") == -1 && path.indexOf("./") == -1 && path != "." && path != ".."
			&& !StringTools.startsWith(path, "/") && !StringTools.endsWith(path, "/") && !StringTools.endsWith(path, "/.")
			&& !StringTools.endsWith(path, "/..")) return path;

		var result:Array<String> = [];
		for (part in StringTools.replace(path, "\\", "/").split("/"))
		{
			if (part == "" || part == ".") continue;
			if (part != "..") result.push(part);
			else if (result.pop() == null) return null;
		}
		return result.join("/");
	}

	@:noCompletion private static function textOf(bytes:Null<Bytes>):Null<String>
	{
		if (bytes == null) return null;
		var start = bytes.length >= 3 && bytes.get(0) == 0xEF && bytes.get(1) == 0xBB && bytes.get(2) == 0xBF ? 3 : 0;
		return bytes.getString(start, bytes.length - start);
	}

	private function findIn(layer:FileLayer, path:String):Null<FoundFile>
	{
		if (!layer.enabled) return null;
		var local = inside(path, layer.mountPoint);
		if (local == null || local == "") return null;
		var found = layer.find(local, ignoreCase);
		return found == null ? null : {layer: layer, path: found};
	}

	/**
		The part of a path after a folder, or `null` when it is not in it.
	**/
	private function inside(path:String, folder:String):Null<String>
	{
		if (folder == "") return path;
		if (path.length < folder.length) return null;
		var start = path.substr(0, folder.length);
		if (start != folder && (!ignoreCase || start.toLowerCase() != folder.toLowerCase())) return null;
		if (path.length == folder.length) return "";
		return path.charAt(folder.length) == "/" ? path.substr(folder.length + 1) : null;
	}

	private static function compare(a:String, b:String):Int
	{
		return a < b ? -1 : (a > b ? 1 : 0);
	}

	@:noCompletion private function __sort():Void
	{
		layers.sort(function(a, b)
		{
			if (a.priority != b.priority) return a.priority > b.priority ? -1 : 1;
			return @:privateAccess b.__order - @:privateAccess a.__order;
		});
		__changed();
	}

	@:noCompletion private function __changed():Void
	{
		if (library != null) library.clear();
		onChange.dispatch();
	}
}

typedef FoundFile =
{
	/**
		The layer the file is in.
	**/
	var layer:FileLayer;

	/**
		The path of the file in that layer, spelled like it is there.
	**/
	var path:String;
}
