package lime.ui;

import lime.app.Application;
import lime.app.Event;
import lime.graphics.Image;
import lime.graphics.RenderContext;
import lime.graphics.RenderContextAttributes;
import lime.math.Rectangle;
import lime.system.Display;
import lime.system.DisplayMode;
import lime.utils.DroppedFile;

#if (js && html5)
import js.html.Element;
#end

#if openfl
import openfl.display.Stage;
#else
typedef Stage = Dynamic;
#end

class Window
{
	public var application(default, null):Application;
	public var borderless(get, set):Bool;
	public var context(default, null):RenderContext;
	public var cursor(get, set):MouseCursor;
	public var display(get, null):Display;

	/**
		The display mode the window uses in fullscreen. Setting a mode makes fullscreen
		exclusive at that mode, and setting `null` returns it to desktop (borderless)
		fullscreen, which is not minimized when another window takes focus.
	**/
	public var displayMode(get, set):DisplayMode;
	public var safeArea(get, never):Rectangle;
	#if (!lime_doc_gen || (js && html5))
	public var element(default, null):#if (js && html5) Element #else Dynamic #end;
	#end
	public var nativeHandle(get, null):Dynamic;

	/**
	 * The current frame rate (measured in frames-per-second) of the window.
	 *
	 * On some platforms, a frame rate of 60 or greater may imply vsync, which will
	 * perform more quickly on displays with a higher refresh rate
	**/
	public var frameRate(get, set):Float;

	public var fullscreen(get, set):Bool;
	public var height(get, set):Int;
	public var hidden(get, null):Bool;
	public var keepScreenOn(get, set):Bool;
	public var id(default, null):Int;
	public var maxHeight(get, set):Int;
	public var maximized(get, set):Bool;
	public var maxWidth(get, set):Int;
	public var minHeight(get, set):Int;
	public var minimized(get, set):Bool;
	public var minWidth(get, set):Int;
	public var mouseLock(get, set):Bool;
	public var onActivate(default, null) = new Event<Void->Void>();
	public var onClose(default, null) = new Event<Void->Void>();
	public var onDeactivate(default, null) = new Event<Void->Void>();
	public var onDropFile(default, null) = new Event<DroppedFile->String->Float->Float->Void>();
	public var onDropText(default, null) = new Event<String->String->Float->Float->Void>();
	public var onDropBegin(default, null) = new Event<Void->Void>();
	public var onDropComplete(default, null) = new Event<Float->Float->Void>();
	public var onDropPosition(default, null) = new Event<Float->Float->Void>();
	public var onEnter(default, null) = new Event<Void->Void>();
	public var onExpose(default, null) = new Event<Void->Void>();
	public var onFocusIn(default, null) = new Event<Void->Void>();
	public var onFocusOut(default, null) = new Event<Void->Void>();
	public var onFullscreen(default, null) = new Event<Void->Void>();
	public var onHide(default, null) = new Event<Void->Void>();

	/**
		Fired when the user presses a key down when this window has focus.
	**/
	public var onKeyDown(default, null) = new Event<KeyCode->KeyModifier->Void>();

	public var onKeyDownPrecise(default, null) = new Event<KeyCode->KeyModifier->haxe.Int64->Void>();

	/**
		Fired when the user releases a key that was down.
	**/
	public var onKeyUp(default, null) = new Event<KeyCode->KeyModifier->Void>();

	public var onKeyUpPrecise(default, null) = new Event<KeyCode->KeyModifier->haxe.Int64->Void>();

	public var onLeave(default, null) = new Event<Void->Void>();

	/**
		Fired when the window is maximized.
	**/
	public var onMaximize(default, null) = new Event<Void->Void>();

	/**
		Fired when the window is minimized.
	**/
	public var onMinimize(default, null) = new Event<Void->Void>();

	/**
		Fired when the user pressed a mouse button down.
	**/
	public var onMouseDown(default, null) = new Event<Float->Float->MouseButton->Void>();

	/**
		Fired when the mouse is moved over the window.
	**/
	public var onMouseMove(default, null) = new Event<Float->Float->Void>();

	public var onMouseMoveRelative(default, null) = new Event<Float->Float->Void>();

	/**
		Fired when the user releases a mouse button that was pressed down.
	**/
	public var onMouseUp(default, null) = new Event<Float->Float->Int->Void>();

	/**
		Fired when the user interacts with the mouse wheel.
	**/
	public var onMouseWheel(default, null) = new Event<Float->Float->MouseWheelMode->Void>();

	/**
		Fired when the window is moved to a new position.
	**/
	public var onMove(default, null) = new Event<Float->Float->Void>();

	public var onRender(default, null) = new Event<RenderContext->Void>();
	public var onRenderContextLost(default, null) = new Event<Void->Void>();
	public var onRenderContextRestored(default, null) = new Event<RenderContext->Void>();

	/**
		Fired when the window is resized with new dimensions.
	**/
	public var onResize(default, null) = new Event<Int->Int->Void>();

	/**
		Fired when the window display scale is changed.
	**/
	public var onDisplayScaleChange(default, null) = new Event<Float->Float->Void>();

	public var onRestore(default, null) = new Event<Void->Void>();
	public var onSafeAreaChange(default, null) = new Event<Rectangle->Void>();
	/**
		Dispatched when the window moves to another screen, with the new screen.
	**/
	public var onDisplayChange(default, null) = new Event<Display->Void>();
	/**
		Index of the screen the window is on, for `System.getDisplay`. `-1` when it is not known.
	**/
	public var displayIndex(get, never):Int;
	/**
		Refresh rate of the screen the window is on, in hertz. `0` when it is not known.
	**/
	public var refreshRate(get, never):Float;
	/**
		Space taken by notches, rounded corners and system bars on each side, in window pixels.
	**/
	public var safeAreaInsets(get, never):{left:Float, top:Float, right:Float, bottom:Float};
	public var onShow(default, null) = new Event<Void->Void>();
	public var onTextEdit(default, null) = new Event<String->Int->Int->Void>();
	public var onTextInput(default, null) = new Event<String->Void>();

	public var opacity(get, set):Float;
	public var parameters:Dynamic;
	public var resizable(get, set):Bool;
	public var scale(get, null):Float;
	public var displayScale(get, null):Float;
	#if (!lime_doc_gen || openfl)
	public var stage(default, null):Stage;
	#end
	public var textInputEnabled(get, set):Bool;
	public var title(get, set):String;
	public var visible(get, set):Bool;
	public var alwaysOnTop(get, set):Bool;
	public var keyboardGrab(get, set):Bool;
	public var focusable(get, set):Bool;
	public var progressState(get, set):WindowProgressState;
	public var progress(get, set):Float;
	public var width(get, set):Int;
	public var x(get, set):Int;
	public var y(get, set):Int;

	@:allow(openfl.display.Stage)
	@:allow(lime.app.Application)
	@:allow(lime._internal.backend.html5.HTML5Window)
	private var clickCount:Int = 0;

	@:noCompletion private var __attributes:WindowAttributes;
	@:noCompletion private var __backend:WindowBackend;
	@:noCompletion private var __borderless:Bool;
	@:noCompletion private var __fullscreen:Bool;
	@:noCompletion private var __height:Int;
	@:noCompletion private var __hidden:Bool;
	@:noCompletion private var __maximized:Bool;
	@:noCompletion private var __minimized:Bool;
	@:noCompletion private var __resizable:Bool;
	@:noCompletion private var __scale:Float;
	@:noCompletion private var __displayScale:Float;
	@:noCompletion private var __title:String;
	@:noCompletion private var __alwaysOnTop:Bool;
	@:noCompletion private var __focusable:Bool = true;
	@:noCompletion private var __progressState:WindowProgressState = NONE;
	@:noCompletion private var __progress:Float = 0;
	@:noCompletion private var __width:Int;
	@:noCompletion private var __x:Int;
	@:noCompletion private var __y:Int;
	@:noCompletion private var __minWidth:Int = 0;
	@:noCompletion private var __minHeight:Int = 0;
	@:noCompletion private var __maxWidth:Int = 0x7FFFFFFF;
	@:noCompletion private var __maxHeight:Int = 0x7FFFFFFF;

	@:noCompletion private function new(application:Application, attributes:WindowAttributes)
	{
		this.application = application;
		__attributes = attributes != null ? attributes : {};

		if (Reflect.hasField(__attributes, "parameters"))
			parameters = __attributes.parameters;

		__width = 0;
		__height = 0;
		__fullscreen = false;
		__scale = 1;
		__displayScale = 1;
		__x = 0;
		__y = 0;
		__title = Reflect.hasField(__attributes, "title") ? __attributes.title : "";
		__hidden = false;
		__borderless = Reflect.hasField(__attributes, "borderless") ? __attributes.borderless : false;
		__resizable = Reflect.hasField(__attributes, "resizable") ? __attributes.resizable : false;
		__maximized = Reflect.hasField(__attributes, "maximized") ? __attributes.maximized : false;
		__minimized = Reflect.hasField(__attributes, "minimized") ? __attributes.minimized : false;

		id = -1;

		__backend = new WindowBackend(this);
	}

	public function alert(?type:MessageBoxType = INFORMATION, message:String = null, title:String = null, buttons:Array<String> = null):Int
	{
		return __backend.alert(type, message, title, buttons);
	}

	public function close():Void
	{
		__backend.close();
	}

	public function focus():Void
	{
		__backend.focus();
	}

	/**
	 * Sets the swap interval for the current window.
	 * @return `false` if the swap interval could not be set
	**/
	public function setVSyncMode(mode:lime.ui.WindowVSyncMode):Bool
	{
		return __backend.setVSyncMode(mode);
	}

	/**
	 * Limits how many finished frames may wait for the GPU. Drivers keep two or three frames in line when the GPU is
	 * busy, and each one delays what the player sees after pressing a button. `1` gives the lowest delay while the
	 * processor and the GPU still work at the same time, and `0` leaves it to the driver.
	 * @return `false` if this device or renderer does not support it
	**/
	public function setFrameQueueLimit(frames:Int):Bool
	{
		#if js
		return false;
		#else
		return __backend.setFrameQueueLimit(frames);
		#end
	}

	/**
	 * How long the last frame waited for the GPU because of `setFrameQueueLimit`, in milliseconds.
	**/
	public function getFrameQueueWait():Float
	{
		#if js
		return 0;
		#else
		return __backend.getFrameQueueWait();
		#end
	}

	public function move(x:Int, y:Int):Void
	{
		__backend.move(x, y);

		__x = x;
		__y = y;
	}

	public function readPixels(rect:Rectangle = null):Image
	{
		return __backend.readPixels(rect);
	}

	public function readPixelsAsync(callback:Image->Void, rect:Rectangle = null):Void
	{
		__backend.readPixelsAsync(rect, callback);
	}

	public function resize(width:Int, height:Int):Void
	{
		if (width < __minWidth)
		{
			width = __minWidth;
		}
		else if (width > __maxWidth)
		{
			width = __maxWidth;
		}
		if (height < __minHeight)
		{
			height = __minHeight;
		}
		else if (height > __maxHeight)
		{
			height = __maxHeight;
		}

		__backend.resize(width, height);

		__width = width;
		__height = height;
	}

	public function setMinSize(width:Int, height:Int):Void
	{
		__backend.setMinSize(width, height);

		__minWidth = width;
		__minHeight = height;
		if (__width < __minWidth || __height < __minHeight)
		{
			resize(__width, __height);
		}
	}

	public function setMaxSize(width:Int, height:Int):Void
	{
		__backend.setMaxSize(width, height);

		__maxWidth = width;
		__maxHeight = height;
		if (__width > __maxWidth || __height > __maxHeight)
		{
			resize(__width, __height);
		}
	}

	public function setIcon(image:Image):Void
	{
		if (image == null)
		{
			return;
		}

		__backend.setIcon(image);
	}

	public function setIconWithAlternatives(image:Image, altImages:Array<Image>):Void
	{
		if (image == null || altImages == null)
		{
			return;
		}

		__backend.setIconWithAlternatives(image, altImages);
	}

	public function toString():String
	{
		return "[object Window]";
	}

	public function warpMouse(x:Int, y:Int):Void
	{
		__backend.warpMouse(x, y);
	}

	public function flash(mode:WindowFlashMode = BRIEFLY):Bool
	{
		return __backend.flash(mode);
	}

	public function confineMouse(rect:Null<Rectangle>):Bool
	{
		return __backend.setMouseRect(rect);
	}

	public function setAspectRatio(minAspect:Float, maxAspect:Float):Bool
	{
		return __backend.setAspectRatio(minAspect, maxAspect);
	}

	public function showSystemMenu(x:Int, y:Int):Bool
	{
		return __backend.showSystemMenu(x, y);
	}

	public function setProgress(state:WindowProgressState, value:Float = -1):Void
	{
		progressState = state;
		if (value >= 0) progress = value;
	}

	@:noCompletion private function get_keyboardGrab():Bool
	{
		return __backend.getKeyboardGrab();
	}

	@:noCompletion private function set_keyboardGrab(value:Bool):Bool
	{
		return __backend.setKeyboardGrab(value);
	}

	@:noCompletion private function get_focusable():Bool
	{
		return __focusable;
	}

	@:noCompletion private function set_focusable(value:Bool):Bool
	{
		if (__backend.setFocusable(value)) __focusable = value;
		return __focusable;
	}

	@:noCompletion private function get_progressState():WindowProgressState
	{
		return __progressState;
	}

	@:noCompletion private function set_progressState(value:WindowProgressState):WindowProgressState
	{
		__backend.setProgressState(value);
		return __progressState = value;
	}

	@:noCompletion private function get_progress():Float
	{
		return __progress;
	}

	@:noCompletion private function set_progress(value:Float):Float
	{
		value = value < 0 ? 0 : (value > 1 ? 1 : value);
		__backend.setProgressValue(value);
		return __progress = value;
	}

	// Get & Set Methods
	@:noCompletion private function get_cursor():MouseCursor
	{
		return __backend.getCursor();
	}

	@:noCompletion private function set_cursor(value:MouseCursor):MouseCursor
	{
		return __backend.setCursor(value);
	}

	@:noCompletion private function get_display():Display
	{
		return __backend.getDisplay();
	}

	@:noCompletion private function get_safeArea():Rectangle
	{
		return __backend.getSafeArea();
	}

	/**
		Moves the window to another screen.
		@param index The screen, from `0` to `System.numDisplays - 1`.
		@param center Places the window in the middle of that screen, instead of keeping its place on it.
		@return Whether the screen exists.
	**/
	public function moveToDisplay(index:Int, center:Bool = true):Bool
	{
		if (index < 0 || index >= lime.system.System.numDisplays) return false;
		var target = lime.system.System.getDisplay(index);
		if (target == null || target.bounds == null) return false;

		var bounds = target.bounds;
		if (center)
		{
			move(Std.int(bounds.x + (bounds.width - width) / 2), Std.int(bounds.y + (bounds.height - height) / 2));
		}
		else
		{
			var current = display;
			var offsetX = current != null && current.bounds != null ? x - current.bounds.x : 0;
			var offsetY = current != null && current.bounds != null ? y - current.bounds.y : 0;
			move(Std.int(bounds.x + offsetX), Std.int(bounds.y + offsetY));
		}

		__checkDisplay();
		return true;
	}

	@:noCompletion private function get_displayIndex():Int
	{
		var current = display;
		return current != null ? current.id : -1;
	}

	@:noCompletion private function get_refreshRate():Float
	{
		var current = display;
		if (current == null || current.currentMode == null) return 0;
		return current.currentMode.refreshRate;
	}

	@:noCompletion private function get_safeAreaInsets():{left:Float, top:Float, right:Float, bottom:Float}
	{
		var area = safeArea;
		if (area == null) return {left: 0, top: 0, right: 0, bottom: 0};
		return {
			left: Math.max(0, area.x),
			top: Math.max(0, area.y),
			right: Math.max(0, width - area.x - area.width),
			bottom: Math.max(0, height - area.y - area.height)
		};
	}

	@:noCompletion private var __lastDisplayId:Int = -2;

	@:noCompletion private function __checkDisplay():Void
	{
		var current = display;
		if (current == null) return;

		var id = current.id;
		if (id == __lastDisplayId) return;

		var first = __lastDisplayId == -2;
		__lastDisplayId = id;
		if (!first) onDisplayChange.dispatch(current);
	}

	@:noCompletion private var __lastSafeArea:Rectangle;

	@:noCompletion private function __checkSafeArea():Void
	{
		var area = __backend.getSafeArea();
		if (area == null) return;

		var last = __lastSafeArea;
		if (last != null && last.x == area.x && last.y == area.y && last.width == area.width && last.height == area.height) return;

		__lastSafeArea = area.clone();
		if (last != null) onSafeAreaChange.dispatch(area);
	}

	@:noCompletion private function get_displayMode():DisplayMode
	{
		return __backend.getDisplayMode();
	}

	@:noCompletion private function set_displayMode(value:DisplayMode):DisplayMode
	{
		return __backend.setDisplayMode(value);
	}

	@:noCompletion private function get_nativeHandle():Dynamic
	{
		return __backend.getNativeHandle();
	}

	@:noCompletion private inline function get_borderless():Bool
	{
		return __borderless;
	}

	@:noCompletion private function set_borderless(value:Bool):Bool
	{
		return __borderless = __backend.setBorderless(value);
	}

	@:noCompletion private inline function get_frameRate():Float
	{
		return __backend.getFrameRate();
	}

	@:noCompletion private inline function set_frameRate(value:Float):Float
	{
		return __backend.setFrameRate(value);
	}

	@:noCompletion private inline function get_fullscreen():Bool
	{
		return __fullscreen;
	}

	@:noCompletion private function set_fullscreen(value:Bool):Bool
	{
		return __fullscreen = __backend.setFullscreen(value);
	}

	@:noCompletion private inline function get_height():Int
	{
		return __height;
	}

	@:noCompletion private function set_height(value:Int):Int
	{
		resize(__width, value);
		return __height;
	}

	@:noCompletion private inline function get_hidden():Bool
	{
		return __hidden;
	}

	@:noCompletion private inline function get_maxHeight():Int
	{
		return __maxHeight;
	}

	@:noCompletion private function set_maxHeight(value:Int):Int
	{
		setMaxSize(__maxWidth, value);
		return __maxHeight;
	}

	@:noCompletion private inline function get_maximized():Bool
	{
		return __maximized;
	}

	@:noCompletion private inline function set_maximized(value:Bool):Bool
	{
		__minimized = false;
		return __maximized = __backend.setMaximized(value);
	}

	@:noCompletion private inline function get_maxWidth():Int
	{
		return __maxWidth;
	}

	@:noCompletion private function set_maxWidth(value:Int):Int
	{
		setMaxSize(value, __maxHeight);
		return __maxWidth;
	}

	@:noCompletion private inline function get_minHeight():Int
	{
		return __minHeight;
	}

	@:noCompletion private function set_minHeight(value:Int):Int
	{
		setMinSize(__minWidth, value);
		return __minHeight;
	}

	@:noCompletion private inline function get_minimized():Bool
	{
		return __minimized;
	}

	@:noCompletion private function set_minimized(value:Bool):Bool
	{
		__maximized = false;
		return __minimized = __backend.setMinimized(value);
	}

	@:noCompletion private inline function get_minWidth():Int
	{
		return __minWidth;
	}

	@:noCompletion private function set_minWidth(value:Int):Int
	{
		setMinSize(value, __minHeight);
		return __minWidth;
	}

	@:noCompletion private function get_mouseLock():Bool
	{
		return __backend.getMouseLock();
	}

	@:noCompletion private function set_mouseLock(value:Bool):Bool
	{
		__backend.setMouseLock(value);
		return value;
	}

	@:noCompletion private function get_opacity():Float
	{
		return __backend.getOpacity();
	}

	@:noCompletion private function set_opacity(value:Float):Float
	{
		__backend.setOpacity(value);
		return value;
	}

	@:noCompletion private inline function get_resizable():Bool
	{
		return __resizable;
	}

	@:noCompletion private function set_resizable(value:Bool):Bool
	{
		__resizable = __backend.setResizable(value);
		return __resizable;
	}

	@:noCompletion private inline function get_scale():Float
	{
		return __scale;
	}

	@:noCompletion private inline function get_displayScale():Float
	{
		return __displayScale;
	}

	@:noCompletion private inline function get_textInputEnabled():Bool
	{
		return __backend.getTextInputEnabled();
	}

	@:noCompletion private inline function set_textInputEnabled(value:Bool):Bool
	{
		return __backend.setTextInputEnabled(value);
	}

	public function setTextInputRect(value:Rectangle):Rectangle
	{
		return __backend.setTextInputRect(value);
	}

	public var textInputType(default, set):TextInputType = TextInputType.TEXT;

	public var textInputCapitalization(default, set):TextInputCapitalization = TextInputCapitalization.NONE;

	public var textInputAutocorrect(default, set):Bool = true;

	public var textInputMultiline(default, set):Bool = false;

	public function setTextInputOptions(type:TextInputType, capitalization:TextInputCapitalization = TextInputCapitalization.NONE, autocorrect:Bool = true, multiline:Bool = false):Void
	{
		@:bypassAccessor textInputType = type;
		@:bypassAccessor textInputCapitalization = capitalization;
		@:bypassAccessor textInputAutocorrect = autocorrect;
		@:bypassAccessor textInputMultiline = multiline;
		__applyTextInputOptions();
	}

	@:noCompletion private function set_textInputType(value:TextInputType):TextInputType
	{
		textInputType = value;
		__applyTextInputOptions();
		return value;
	}

	@:noCompletion private function set_textInputCapitalization(value:TextInputCapitalization):TextInputCapitalization
	{
		textInputCapitalization = value;
		__applyTextInputOptions();
		return value;
	}

	@:noCompletion private function set_textInputAutocorrect(value:Bool):Bool
	{
		textInputAutocorrect = value;
		__applyTextInputOptions();
		return value;
	}

	@:noCompletion private function set_textInputMultiline(value:Bool):Bool
	{
		textInputMultiline = value;
		__applyTextInputOptions();
		return value;
	}

	@:noCompletion private function __applyTextInputOptions():Void
	{
		if (__backend != null) __backend.setTextInputOptions(textInputType, textInputCapitalization, textInputAutocorrect, textInputMultiline);
	}

	@:noCompletion private inline function get_title():String
	{
		return __title;
	}

	@:noCompletion private function set_title(value:String):String
	{
		return __title = __backend.setTitle(value);
	}

	@:noCompletion private inline function get_visible():Bool
	{
		return !__hidden;
	}

	@:noCompletion private function set_visible(value:Bool):Bool
	{
		__hidden = !__backend.setVisible(value);
		return !__hidden;
	}

	@:noCompletion private inline function get_alwaysOnTop():Bool
	{
		return __alwaysOnTop;
	}

	@:noCompletion private function set_alwaysOnTop(value:Bool):Bool
	{
		return __alwaysOnTop = __backend.setAlwaysOnTop(value);
	}

	@:noCompletion private inline function get_width():Int
	{
		return __width;
	}

	@:noCompletion private function set_width(value:Int):Int
	{
		resize(value, __height);
		return __width;
	}

	@:noCompletion private inline function get_x():Int
	{
		return __x;
	}

	@:noCompletion private function set_x(value:Int):Int
	{
		move(value, __y);
		return __x;
	}

	@:noCompletion private inline function get_y():Int
	{
		return __y;
	}

	@:noCompletion private function set_y(value:Int):Int
	{
		move(__x, value);
		return __y;
	}

	@:noCompletion private function get_keepScreenOn():Bool
	{
		return lime.system.ScreenWake.isHeld("window:" + id);
	}

	@:noCompletion private function set_keepScreenOn(value:Bool):Bool
	{
		if (value) lime.system.ScreenWake.keepOn("window:" + id);
		else
			lime.system.ScreenWake.release("window:" + id);
		return value;
	}
}

#if (js && html5)
@:noCompletion private typedef WindowBackend = lime._internal.backend.html5.HTML5Window;
#else
@:noCompletion private typedef WindowBackend = lime._internal.backend.native.NativeWindow;
#end
