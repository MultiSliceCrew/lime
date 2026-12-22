package lime.vfs;

import haxe.io.Bytes;
import lime.utils.AssetLibrary;

/**
	The files of an asset library, usually the assets built into the game, with everything else mounted over them.
**/
@:access(lime.utils.AssetLibrary)
class LibraryLayer extends FileLayer
{
	public var library(default, null):AssetLibrary;

	@:noCompletion private var __index:PathIndex;

	public function new(library:AssetLibrary, name:String = "assets")
	{
		super(name);
		this.library = library;
	}

	public override function find(path:String, ignoreCase:Bool):Null<String>
	{
		if (library.exists(path, null)) return path;
		return ignoreCase ? index().find(path, true) : null;
	}

	public override function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		return index().findFolder(path, ignoreCase);
	}

	public override function getBytes(path:String):Null<Bytes>
	{
		return library.getBytes(path);
	}

	public override function getSize(path:String):Int
	{
		return library.sizes.exists(path) ? library.sizes.get(path) : -1;
	}

	public override function getRealPath(path:String):Null<String>
	{
		return library.getPath(path);
	}

	public override function files():Array<String>
	{
		return index().files();
	}

	public override function refresh():Bool
	{
		__index = null;
		return false;
	}

	private function index():PathIndex
	{
		if (__index == null)
		{
			__index = new PathIndex();
			for (id in library.list(null)) __index.add(id);
		}
		return __index;
	}
}
