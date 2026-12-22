package lime.vfs;

import haxe.io.Bytes;
import lime.app.Event;
import lime.utils.Assets;
import lime.utils.Glob;

class VirtualFileSystem
{
	public var ignoreCase:Bool = true;

	public var layers(default, null):Array<FileLayer> = [];

	public var onChange = new Event<Void->Void>();

	public var library(default, null):VirtualAssetLibrary;

	@:noCompletion private var __mounted:Int = 0;

	public function new() {}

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

	public function mountLibrary(name:String = "default", priority:Int = -1000, mountPoint:String = ""):Null<LibraryLayer>
	{
		var source = Assets.getLibrary(name);
		if (source == null || source == library) return null;
		return mount(new LibraryLayer(source, name), priority, mountPoint);
	}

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

	public function getText(path:String):Null<String>
	{
		return textOf(getBytes(path));
	}

	public function getSize(path:String):Int
	{
		var found = find(path);
		return found == null ? -1 : found.layer.getSize(found.path);
	}

	public function getTime(path:String):Float
	{
		var found = find(path);
		return found == null ? 0 : found.layer.getTime(found.path);
	}

	public function getRealPath(path:String):Null<String>
	{
		var found = find(path);
		return found == null ? null : found.layer.getRealPath(found.path);
	}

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

	public function saveBytes(path:String, bytes:Bytes):Bool
	{
		var clean = normalize(path);
		if (clean == null || clean == "") return false;
		for (layer in layers)
		{
			if (!layer.enabled || !layer.writable) continue;
			var local = inside(clean, layer.mountPoint);
			if (local == null || local == "") continue;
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

	public function refresh():Bool
	{
		var changed = false;
		for (layer in layers)
			if (layer.refresh()) changed = true;
		if (changed) __changed();
		return changed;
	}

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
			var old = Assets.libraries.get(name);
			if (old == library) return library;
			if (old != null) old.onChange.remove(Assets.library_onChange);
			Assets.libraries.remove(name);
		}
		Assets.registerLibrary(name, library);
		library.clear();
		return library;
	}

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
	var layer:FileLayer;

	var path:String;
}
