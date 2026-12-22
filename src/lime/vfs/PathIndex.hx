package lime.vfs;

/**
	The files and folders of a layer, found with or without caring about upper and lower case.
**/
@:noCompletion class PathIndex
{
	private var exact:Map<String, Bool> = new Map();
	private var lower:Map<String, String> = new Map();
	private var folders:Map<String, String> = new Map();
	private var folderFiles:Map<String, Int> = new Map();

	public function new() {}

	public function add(path:String):Void
	{
		if (exact.exists(path)) return;
		exact.set(path, true);
		var key = path.toLowerCase();
		if (!lower.exists(key)) lower.set(key, path);
		count(path, 1);
	}

	public function remove(path:String):Void
	{
		if (!exact.remove(path)) return;
		var key = path.toLowerCase();
		if (lower.get(key) == path)
		{
			lower.remove(key);
			// Another file may differ only in its case.
			for (other in exact.keys())
			{
				if (other.toLowerCase() == key)
				{
					lower.set(key, other);
					break;
				}
			}
		}
		count(path, -1);
	}

	public function find(path:String, ignoreCase:Bool):Null<String>
	{
		if (exact.exists(path)) return path;
		return ignoreCase ? lower.get(path.toLowerCase()) : null;
	}

	public function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		if (path == "") return "";
		var found = folders.get(path.toLowerCase());
		return found != null && (ignoreCase || found == path) ? found : null;
	}

	public function files():Array<String>
	{
		return [for (path in exact.keys()) path];
	}

	private function count(path:String, change:Int):Void
	{
		var slash = path.lastIndexOf("/");
		while (slash > 0)
		{
			var folder = path.substr(0, slash);
			var key = folder.toLowerCase();
			var total = (folderFiles.exists(key) ? folderFiles.get(key) : 0) + change;
			if (total <= 0)
			{
				folderFiles.remove(key);
				folders.remove(key);
			}
			else
			{
				folderFiles.set(key, total);
				if (!folders.exists(key)) folders.set(key, folder);
			}
			slash = path.lastIndexOf("/", slash - 1);
		}
	}
}
