package lime.system;

import lime.app.Event;
import lime.math.Rectangle;

@:access(lime.system.DisplayMode)
class Display
{
	/**
		Dispatched when a display is connected, with the display.

		Display IDs are their positions in the system's list of displays, so the
		IDs of other displays may change too. Read them again with
		`System.getDisplay()`.

		Dispatched on native desktop targets but macOS, where the list of displays
		is the one read at start-up, so no display event is dispatched there.
	**/
	public static var onConnect(default, null) = new Event<Display->Void>();

	/**
		Dispatched when a display is disconnected, with the ID it had.

		Display IDs are their positions in the system's list of displays, so the
		IDs of other displays may change too. Read them again with
		`System.getDisplay()`.

		Dispatched on native desktop targets but macOS, where the list of displays
		is the one read at start-up, so no display event is dispatched there.
	**/
	public static var onDisconnect(default, null) = new Event<Int->Void>();

	/**
		Dispatched with a display's ID when it moves, as the displays are arranged
		or the primary display changes. Its `bounds` are then out of date; read it
		again with `System.getDisplay()`.

		Dispatched on native desktop targets but macOS, where the list of displays
		is the one read at start-up, so no display event is dispatched there.
	**/
	public static var onMove(default, null) = new Event<Int->Void>();

	/** The id of the display. */
	public var id(default, null):Int;

	/** The name of the display. */
	public var name(default, null):String;

	/** The position and size of the display in desktop coordinates. */
	public var bounds(default, null):Rectangle;

	/** The area of the display not reserved by the system, such as by a taskbar, menu bar or dock. */
	public var safeArea(default, null):Rectangle;

	/** The suggested scale for content shown on this display, where 1 means no scaling. */
	public var contentScale(default, null):Float;

	/** The current orientation of the display. */
	public var orientation(default, null):Orientation;

	/** The display mode currently in use. */
	public var currentMode(default, null):DisplayMode;

	/** The fullscreen display modes that the display supports. */
	public var supportedModes(default, null):Array<DisplayMode>;

	/** The estimated dots per inch, based on the current mode's pixel density and the content scale. */
	public var dpi(get, never):Float;

	private function new():Void
	{
		id = 0;
		name = "Generic Display";
		bounds = new Rectangle();
		safeArea = new Rectangle();
		contentScale = 1;
		orientation = UNKNOWN;
		currentMode = new DisplayMode();
		supportedModes = [];
	}

	private function get_dpi():Float
	{
		#if mobile
		return contentScale * currentMode.pixelDensity * 160;
		#else
		return contentScale * currentMode.pixelDensity * 96;
		#end
	}
}
