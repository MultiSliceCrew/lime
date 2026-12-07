package lime.utils;

import haxe.Constraints.IMap;

import lime.media.AudioBuffer;
import lime.graphics.Image;

class AssetCache
{
	public var audio:IMap<String, AudioBuffer>;
	public var enabled:Bool = true;
	public var image:IMap<String, Image>;
	public var font:IMap<String, Dynamic /*Font*/>;
	public var version:Int;
	public var imageBudget(default, null):Float = 0;
	public var audioBudget(default, null):Float = 0;

	public function new()
	{
		audio = new Map<String, AudioBuffer>();
		font = new Map<String, Dynamic /*Font*/>();
		image = new Map<String, Image>();

		#if (macro || lime_disable_assets_version)
		version = 0;
		#elseif lime_assets_version
		version = Std.parseInt(haxe.macro.Compiler.getDefine("lime-assets-version"));
		#else
		version = lime._internal.macros.AssetsMacro.cacheVersion();
		#end
	}

	public function setBudget(imageBytes:Float, audioBytes:Float = 0):Void
	{
		imageBudget = imageBytes;
		audioBudget = audioBytes;
		var oldImages = image;
		var oldAudio = audio;
		image = makeImageMap();
		audio = makeAudioMap();
		for (key => value in oldImages)
			image.set(key, value);
		for (key => value in oldAudio)
			audio.set(key, value);
	}

	public static function imageCost(value:Image):Float
	{
		return value == null ? 0 : value.width * value.height * 4;
	}

	public static function audioCost(value:AudioBuffer):Float
	{
		return value == null || value.data == null ? 0 : value.data.byteLength;
	}

	function makeImageMap():IMap<String, Image>
	{
		return imageBudget > 0 ? new LRUCache<Image>(imageBudget, 0, imageCost) : new Map<String, Image>();
	}

	function makeAudioMap():IMap<String, AudioBuffer>
	{
		return audioBudget > 0 ? new LRUCache<AudioBuffer>(audioBudget, 0, audioCost) : new Map<String, AudioBuffer>();
	}

	public function usage():{images:Int, imageBytes:Float, sounds:Int, soundBytes:Float}
	{
		var images:Int = 0;
		var imageBytes:Float = 0;
		for (value in image)
		{
			images++;
			imageBytes += imageCost(value);
		}
		var sounds:Int = 0;
		var soundBytes:Float = 0;
		for (value in audio)
		{
			sounds++;
			soundBytes += audioCost(value);
		}
		return {images: images, imageBytes: imageBytes, sounds: sounds, soundBytes: soundBytes};
	}

	public function exists(id:String, ?type:AssetType):Bool
	{
		if (type == AssetType.IMAGE || type == null)
		{
			if (image.exists(id))
				return true;
		}

		if (type == AssetType.FONT || type == null)
		{
			if (font.exists(id))
				return true;
		}

		if (type == AssetType.SOUND || type == AssetType.MUSIC || type == null)
		{
			if (audio.exists(id))
				return true;
		}

		return false;
	}

	public function set(id:String, type:AssetType, asset:Dynamic):Void
	{
		switch (type)
		{
			case FONT:
				font.set(id, asset);

			case IMAGE:
				if (!(asset is Image))
					throw "Cannot cache non-Image asset: " + asset + " as Image";

				image.set(id, asset);

			case SOUND, MUSIC:
				if (!(asset is AudioBuffer))
					throw "Cannot cache non-AudioBuffer asset: " + asset + " as AudioBuffer";

				audio.set(id, asset);

			default:
				throw type + " assets are not cachable";
		}
	}

	public function clear(prefix:String = null):Void
	{
		if (prefix == null)
		{
			audio = makeAudioMap();
			font = new Map<String, Dynamic /*Font*/>();
			image = makeImageMap();
		}
		else
		{
			var keys = audio.keys();

			for (key in keys)
			{
				if (StringTools.startsWith(key, prefix))
				{
					audio.remove(key);
				}
			}

			var keys = font.keys();

			for (key in keys)
			{
				if (StringTools.startsWith(key, prefix))
				{
					font.remove(key);
				}
			}

			var keys = image.keys();

			for (key in keys)
			{
				if (StringTools.startsWith(key, prefix))
				{
					image.remove(key);
				}
			}
		}
	}
}
