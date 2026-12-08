package lime.ui;

import lime.math.Rectangle;
import lime.system.System;

typedef SavedWindowState =
{
	var x:Int;
	var y:Int;
	var width:Int;
	var height:Int;
	var maximized:Bool;
	var fullscreen:Bool;
	var display:Int;
}

class WindowState
{
	public static var minimumVisible:Int = 64;

	public static function capture(window:Window):SavedWindowState
	{
		return {
			x: window.x,
			y: window.y,
			width: window.width,
			height: window.height,
			maximized: window.maximized,
			fullscreen: window.fullscreen,
			display: window.display != null ? window.display.id : 0
		};
	}

	public static function apply(window:Window, state:SavedWindowState, restoreFullscreen:Bool = true):Bool
	{
		if (state == null || state.width <= 0 || state.height <= 0) return false;
		var x:Int = state.x;
		var y:Int = state.y;
		var width:Int = state.width;
		var height:Int = state.height;

		final bounds:Null<Rectangle> = findBounds(x, y, width, height, state.display);
		if (bounds == null) return false;

		width = Std.int(Math.min(width, bounds.width));
		height = Std.int(Math.min(height, bounds.height));
		if (!isVisible(x, y, width, height, bounds))
		{
			x = Std.int(bounds.x + (bounds.width - width) / 2);
			y = Std.int(bounds.y + (bounds.height - height) / 2);
		}

		window.resize(width, height);
		window.move(x, y);
		if (state.maximized) window.maximized = true;
		if (restoreFullscreen && state.fullscreen) window.fullscreen = true;
		return true;
	}

	public static function toString(state:SavedWindowState):String
	{
		return haxe.Json.stringify(state);
	}

	public static function fromString(value:String):Null<SavedWindowState>
	{
		try
		{
			final parsed:Dynamic = haxe.Json.parse(value);
			if (parsed == null || parsed.width == null || parsed.height == null) return null;
			return {
				x: Std.int(parsed.x ?? 0),
				y: Std.int(parsed.y ?? 0),
				width: Std.int(parsed.width),
				height: Std.int(parsed.height),
				maximized: parsed.maximized == true,
				fullscreen: parsed.fullscreen == true,
				display: Std.int(parsed.display ?? 0)
			};
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	#if sys
	public static function save(window:Window, path:String):Bool
	{
		return lime.system.AtomicFile.saveContent(path, toString(capture(window)));
	}

	public static function restore(window:Window, path:String, restoreFullscreen:Bool = true):Bool
	{
		final content:Null<String> = lime.system.AtomicFile.getContent(path);
		if (content == null) return false;
		final state = fromString(content);
		return state != null && apply(window, state, restoreFullscreen);
	}
	#end

	static function findBounds(x:Int, y:Int, width:Int, height:Int, preferred:Int):Null<Rectangle>
	{
		final count:Int = System.numDisplays;
		if (count <= 0) return null;
		var best:Null<Rectangle> = null;
		var bestArea:Float = 0;
		for (i in 0...count)
		{
			final display = System.getDisplay(i);
			if (display == null || display.bounds == null) continue;
			final area:Float = overlap(x, y, width, height, display.bounds);
			if (area > bestArea)
			{
				bestArea = area;
				best = display.bounds;
			}
		}
		if (best != null) return best;
		final fallback = System.getDisplay(preferred >= 0 && preferred < count ? preferred : 0);
		return fallback != null ? fallback.bounds : null;
	}

	static function isVisible(x:Int, y:Int, width:Int, height:Int, bounds:Rectangle):Bool
	{
		final visibleWidth:Float = Math.min(x + width, bounds.x + bounds.width) - Math.max(x, bounds.x);
		final visibleHeight:Float = Math.min(y + height, bounds.y + bounds.height) - Math.max(y, bounds.y);
		return visibleWidth >= minimumVisible && visibleHeight >= minimumVisible && y >= bounds.y;
	}

	static function overlap(x:Int, y:Int, width:Int, height:Int, bounds:Rectangle):Float
	{
		final w:Float = Math.min(x + width, bounds.x + bounds.width) - Math.max(x, bounds.x);
		final h:Float = Math.min(y + height, bounds.y + bounds.height) - Math.max(y, bounds.y);
		return w > 0 && h > 0 ? w * h : 0;
	}
}
