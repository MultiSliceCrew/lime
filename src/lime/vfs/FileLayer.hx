package lime.vfs;

import haxe.io.Bytes;

/**
	One source of files in a `VirtualFileSystem`: a folder, a zip, memory or an asset library.
	Extend it to add your own. Paths are always relative to the layer, clean and separated by `/`.
**/
class FileLayer
{
	/**
		A name to recognize the layer by, such as the name of a mod.
	**/
	public var name:String;

	/**
		Where in the virtual file system the files of this layer appear. Empty for the root.
	**/
	public var mountPoint(default, null):String = "";

	/**
		Layers with a higher priority hide the files of the others. Among equals, the last one mounted wins.
	**/
	public var priority(default, set):Int = 0;

	/**
		Turns the layer off without unmounting it.
	**/
	public var enabled(default, set):Bool = true;

	/**
		Whether files can be saved to this layer.
	**/
	public var writable(default, null):Bool = false;

	@:noCompletion private var __system:VirtualFileSystem;
	@:noCompletion private var __order:Int = 0;

	private function new(name:String)
	{
		this.name = name;
	}

	/**
		Finds a file and returns its path as the layer spells it, or `null`.
	**/
	public function find(path:String, ignoreCase:Bool):Null<String>
	{
		return null;
	}

	/**
		Finds a folder and returns its path as the layer spells it, or `null`.
	**/
	public function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		return null;
	}

	/**
		The contents of a file, with a path that came from `find`.
	**/
	public function getBytes(path:String):Null<Bytes>
	{
		return null;
	}

	/**
		The size of a file in bytes, or `-1` when it is not known.
	**/
	public function getSize(path:String):Int
	{
		return -1;
	}

	/**
		When a file changed, in milliseconds since 1970, or `0` when it is not known.
	**/
	public function getTime(path:String):Float
	{
		return 0;
	}

	/**
		The path of a file on the disk, or `null` when it is not a file of its own there.
	**/
	public function getRealPath(path:String):Null<String>
	{
		return null;
	}

	/**
		The paths of every file in the layer.
	**/
	public function files():Array<String>
	{
		return [];
	}

	public function save(path:String, bytes:Bytes):Bool
	{
		return false;
	}

	public function delete(path:String):Bool
	{
		return false;
	}

	/**
		Forgets what is known about the files, for when they changed outside of the game.
		@return Whether anything changed since the last time.
	**/
	public function refresh():Bool
	{
		return false;
	}

	/**
		Lets go of open files. Called when the layer is unmounted.
	**/
	public function close():Void {}

	public function toString():String
	{
		return Type.getClassName(Type.getClass(this)).split(".").pop() + "(" + name + (mountPoint == "" ? "" : " at " + mountPoint) + ")";
	}

	@:noCompletion private function set_priority(value:Int):Int
	{
		if (value != priority)
		{
			priority = value;
			if (__system != null) @:privateAccess __system.__sort();
		}
		return value;
	}

	@:noCompletion private function set_enabled(value:Bool):Bool
	{
		if (value != enabled)
		{
			enabled = value;
			if (__system != null) @:privateAccess __system.__changed();
		}
		return value;
	}
}
