package lime.vfs;

import haxe.io.Path;
import lime.app.Future;
import lime.graphics.Image;
import lime.media.AudioBuffer;
import lime.text.Font;
import lime.utils.AssetLibrary;
import lime.utils.AssetType;
import lime.utils.Bytes;

/**
	Lets `Assets` load from a `VirtualFileSystem`. Make one with `VirtualFileSystem.install`.
**/
class VirtualAssetLibrary extends AssetLibrary
{
	public var files(default, null):VirtualFileSystem;

	/**
		The type of asset each file extension is. Files with others are `BINARY`, and can be read as text too.
	**/
	public static var extensions:Map<String, AssetType> = [
		"png" => IMAGE, "jpg" => IMAGE, "jpeg" => IMAGE, "gif" => IMAGE, "bmp" => IMAGE, "webp" => IMAGE,
		"ogg" => SOUND, "wav" => SOUND, "mp3" => SOUND, "opus" => SOUND, "flac" => SOUND, "m4a" => SOUND,
		"ttf" => FONT, "otf" => FONT,
		"txt" => TEXT, "json" => TEXT, "xml" => TEXT, "csv" => TEXT, "md" => TEXT, "ini" => TEXT, "html" => TEXT, "css" => TEXT,
		"js" => TEXT, "lua" => TEXT, "hx" => TEXT, "hxc" => TEXT, "frag" => TEXT, "vert" => TEXT, "glsl" => TEXT
	];

	public function new(files:VirtualFileSystem)
	{
		super();
		this.files = files;
		loaded = true;
	}

	/**
		Forgets the assets that were loaded, so the next time they come from the layers as they are now.
	**/
	public function clear():Void
	{
		cachedAudioBuffers = new Map();
		cachedBytes = new Map();
		cachedFonts = new Map();
		cachedImages = new Map();
		cachedText = new Map();
		onChange.dispatch();
	}

	public static function typeOf(path:String):AssetType
	{
		var type = extensions.get(Path.extension(path).toLowerCase());
		return type != null ? type : BINARY;
	}

	public override function exists(id:String, type:String):Bool
	{
		var found = files.find(id);
		if (found == null) return false;
		if (type == null || type == (BINARY : String) || type == (TEXT : String)) return true;
		if ((found.layer is LibraryLayer)) return cast(found.layer, LibraryLayer).library.exists(found.path, type);
		var actual:String = typeOf(found.path);
		if (type == (MUSIC : String)) type = SOUND;
		return actual == type;
	}

	public override function isLocal(id:String, type:String):Bool
	{
		var library = libraryOf(id);
		if (library != null) return library.library.isLocal(library.path, type);
		return exists(id, type);
	}

	public override function list(type:String):Array<String>
	{
		return [for (path in files.files()) if (type == null || exists(path, type)) path];
	}

	public override function getPath(id:String):String
	{
		return files.getRealPath(id);
	}

	public override function getBytes(id:String):Bytes
	{
		if (cachedBytes.exists(id)) return cachedBytes.get(id);
		return Bytes.fromBytes(files.getBytes(id));
	}

	public override function getText(id:String):String
	{
		if (cachedText.exists(id)) return cachedText.get(id);
		var library = libraryOf(id);
		if (library != null) return library.library.getText(library.path);
		return files.getText(id);
	}

	public override function getImage(id:String):Image
	{
		if (cachedImages.exists(id)) return cachedImages.get(id);
		var library = libraryOf(id);
		if (library != null) return library.library.getImage(library.path);
		var bytes = getBytes(id);
		return bytes == null ? null : Image.fromBytes(bytes);
	}

	public override function getAudioBuffer(id:String):AudioBuffer
	{
		if (cachedAudioBuffers.exists(id)) return cachedAudioBuffers.get(id);
		var library = libraryOf(id);
		if (library != null) return library.library.getAudioBuffer(library.path);
		var bytes = getBytes(id);
		return bytes == null ? null : AudioBuffer.fromBytes(bytes);
	}

	public override function getFont(id:String):Font
	{
		if (cachedFonts.exists(id)) return cachedFonts.get(id);
		var library = libraryOf(id);
		if (library != null) return library.library.getFont(library.path);
		var bytes = getBytes(id);
		var font = bytes == null ? null : Font.fromBytes(bytes);
		if (font != null) cachedFonts.set(id, font);
		return font;
	}

	public override function loadBytes(id:String):Future<Bytes>
	{
		var library = libraryOf(id);
		if (library != null) return library.library.loadBytes(library.path);
		return later(id, function() return getBytes(id));
	}

	public override function loadText(id:String):Future<String>
	{
		var library = libraryOf(id);
		if (library != null) return library.library.loadText(library.path);
		return later(id, function() return getText(id));
	}

	public override function loadImage(id:String):Future<Image>
	{
		if (cachedImages.exists(id)) return Future.withValue(cachedImages.get(id));
		var library = libraryOf(id);
		if (library != null) return library.library.loadImage(library.path);
		return loadBytes(id).then(function(bytes) return Image.loadFromBytes(bytes));
	}

	public override function loadAudioBuffer(id:String):Future<AudioBuffer>
	{
		if (cachedAudioBuffers.exists(id)) return Future.withValue(cachedAudioBuffers.get(id));
		var library = libraryOf(id);
		if (library != null) return library.library.loadAudioBuffer(library.path);
		return loadBytes(id).then(function(bytes) return AudioBuffer.loadFromBytes(bytes));
	}

	public override function loadFont(id:String):Future<Font>
	{
		if (cachedFonts.exists(id)) return Future.withValue(cachedFonts.get(id));
		var library = libraryOf(id);
		if (library != null) return library.library.loadFont(library.path);
		return loadBytes(id).then(function(bytes) return Font.loadFromBytes(bytes));
	}

	public override function load():Future<AssetLibrary>
	{
		return Future.withValue((this : AssetLibrary));
	}

	/**
		When a file comes from the assets of the game, their library knows best how to load it.
	**/
	private function libraryOf(id:String):Null<{library:AssetLibrary, path:String}>
	{
		var found = files.find(id);
		if (found == null || !(found.layer is LibraryLayer)) return null;
		return {library: cast(found.layer, LibraryLayer).library, path: found.path};
	}

	private static function later<T>(id:String, read:Void->T):Future<T>
	{
		return new Future<T>(function()
		{
			var result = read();
			if (result == null) throw 'There is no file "$id"';
			return result;
		}, true);
	}
}
