package lime._internal.backend.html5;

import js.html.DeviceMotionEvent;
import js.html.DeviceOrientationEvent;
import js.html.KeyboardEvent;
import js.html.MediaQueryList;
import js.html.MediaQueryListEvent;
import js.Browser;

import lime.app.Application;
import lime.app.FrameOptions;
import lime.app.FrameProfile;
import lime.app.VSyncMode;
import lime.media.AudioManager;
import lime.system.Orientation;
import lime.system.Theme;
import lime.system.Sensor;
import lime.system.SensorType;
import lime.system.System;
import lime.ui.GamepadAxis;
import lime.ui.KeyCode;
import lime.ui.KeyModifier;
import lime.ui.Gamepad;
import lime.ui.GamepadButton;
import lime.ui.Joystick;
import lime.ui.Menu;
import lime.ui.Window;

@:access(lime._internal.backend.html5.HTML5Window)
@:access(lime.app.Application)
@:access(lime.system.Sensor)
@:access(lime.ui.Gamepad)
@:access(lime.ui.Joystick)
@:access(lime.ui.Window)
class HTML5Application
{
	private var accelerometer:Sensor;
	private var gyroscope:Sensor;
	private var systemThemeQuery:MediaQueryList;
	private var currentUpdate:Float;
	// The last few times between animation frames, for the display's period, and when the last came
	private var displayIntervals:Array<Float> = [];
	private var lastAnimationFrame:Float = -1;
	private var deltaTime:Float;
	// What onUpdate's last time rounded off, carried to the next
	private var deltaRemainder:Float = 0;
	private var framePeriod:Float;
	private var lastAnimationFrame:Float;
	private var frameFallbackWorker:Dynamic;
	private var frameFallbackWorkerURL:Dynamic;
	private var frameFallbackTimer:Int = -1;
	private var frameFallbackActive:Bool = false;
	private var gameDeviceCache = new Map<Int, GameDeviceData>();
	// Where the browser says when a pad connects, pads are read only while one is connected
	private var gamepadEvents:Bool;
	private var gamepadsConnected:Int = 0;
	private var hidden:Bool;
	// Where metaHidesKeyUp, the keys other than modifiers that onKeyDown was dispatched for and
	// onKeyUp not yet, in the order they went down
	private var keysDown:Array<KeyCode> = [];
	// Keys given their onKeyUp when Command was released, which can still be held
	private var keysUpWithMeta:Array<KeyCode> = [];
	private var lastUpdate:Float;
	// Browsers on macOS and iOS dispatch no keyup for a key released while Command is held
	private var metaHidesKeyUp:Bool;
	private var nextUpdate:Float;
	private var parent:Application;
	private var preferVisibilityChange:Bool;
	#if stats
	private var stats:Dynamic;
	#end

	public inline function new(parent:Application)
	{
		this.parent = parent;

		currentUpdate = 0;
		lastUpdate = 0;
		nextUpdate = 0;
		lastAnimationFrame = 0;
		framePeriod = -1;

		// mobile Safari sometimes dispatches the blur event, but completely
		// skips the matching focus event. for instance, when opening the tab
		// switcher and returning to the exact same tab. it may depend on which
		// type of HTML element has focus, though.
		//
		// sometimes, mobile Safari doesn't dispatch the blur and focus events
		// at all! however, it always dispatches the visibilitychange event when
		// switching to a different tab, or to a different app, so we prefer to
		// use visibilitychange instead, but only on iOS.
		//
		// on desktop, we should continue to use the blur and focus events
		// because the page will be considered to remain visible when losing
		// focus to another app. the visibilitychange event seems to be
		// dispatched on desktop when changing tabs only. desktop Safari behaves
		// like other desktop browsers.
		//
		// Note: Android behaves more similarly to desktop than to iOS.

		#if haxe4
		preferVisibilityChange = js.Lib.typeof(Browser.document.visibilityState) == "string"
			&& ~/(iPad|iPhone|iPod).*OS/gi.match(Browser.window.navigator.userAgent);
		#else
		preferVisibilityChange = untyped __js__ ('typeof document.visibilityState === "string"')
			&& ~/(iPad|iPhone|iPod).*OS/gi.match(Browser.window.navigator.userAgent);
		#end
		if (preferVisibilityChange)
		{
			hidden = Browser.document.hidden;
		}

		metaHidesKeyUp = ~/Mac|iPhone|iPad|iPod/.match(Browser.navigator.platform);

		AudioManager.init();

		if (Reflect.hasField(Browser.window, "DeviceMotionEvent"))
		{
			accelerometer = Sensor.registerSensor(SensorType.ACCEL, 1);
		}

		if (Reflect.hasField(Browser.window, "DeviceOrientationEvent"))
		{
			gyroscope = Sensor.registerSensor(SensorType.GYRO, 2);
		}
	}

	public function alert(type:lime.ui.MessageBoxType, message:String, title:String, buttons:Array<String>):Int
	{
		if (message != null)
		{
			Browser.alert(message);
			return 0;
		}

		return -1;
	}

	private function convertKeyCode(keyCode:Int):KeyCode
	{
		if (keyCode >= 65 && keyCode <= 90)
		{
			return keyCode + 32;
		}
		else if (keyCode >= 112 && keyCode <= 135)
		{
			return KeyCode.F1 + (keyCode - 112);
		}

		switch (keyCode)
		{
			case 12:
				return KeyCode.CLEAR;
			case 16:
				return KeyCode.LEFT_SHIFT;
			case 17:
				return KeyCode.LEFT_CTRL;
			case 18:
				return KeyCode.LEFT_ALT;
			case 19:
				return KeyCode.PAUSE;
			case 20:
				return KeyCode.CAPS_LOCK;
			case 33:
				return KeyCode.PAGE_UP;
			case 34:
				return KeyCode.PAGE_DOWN;
			case 35:
				return KeyCode.END;
			case 36:
				return KeyCode.HOME;
			case 37:
				return KeyCode.LEFT;
			case 38:
				return KeyCode.UP;
			case 39:
				return KeyCode.RIGHT;
			case 40:
				return KeyCode.DOWN;
			case 41:
				return KeyCode.SELECT;
			case 43:
				return KeyCode.EXECUTE;
			case 44:
				return KeyCode.PRINT_SCREEN;
			case 45:
				return KeyCode.INSERT;
			case 46:
				return KeyCode.DELETE;
			case 91:
				return KeyCode.LEFT_META;
			case 92:
				return KeyCode.RIGHT_META;
			case 93:
				return KeyCode.APPLICATION;
			case 95:
				return KeyCode.SLEEP;
			case 96:
				return KeyCode.NUMPAD_0;
			case 97:
				return KeyCode.NUMPAD_1;
			case 98:
				return KeyCode.NUMPAD_2;
			case 99:
				return KeyCode.NUMPAD_3;
			case 100:
				return KeyCode.NUMPAD_4;
			case 101:
				return KeyCode.NUMPAD_5;
			case 102:
				return KeyCode.NUMPAD_6;
			case 103:
				return KeyCode.NUMPAD_7;
			case 104:
				return KeyCode.NUMPAD_8;
			case 105:
				return KeyCode.NUMPAD_9;
			case 106:
				return KeyCode.NUMPAD_MULTIPLY;
			case 107:
				return KeyCode.NUMPAD_PLUS;
			case 108:
				return KeyCode.NUMPAD_COMMA;
			case 109:
				return KeyCode.NUMPAD_MINUS;
			case 110:
				return KeyCode.NUMPAD_PERIOD;
			case 111:
				return KeyCode.NUMPAD_DIVIDE;
			case 144:
				return KeyCode.NUM_LOCK;
			case 145:
				return KeyCode.SCROLL_LOCK;
			case 160:
				return KeyCode.CARET;
			case 161:
				return KeyCode.EXCLAMATION;
			case 163:
				return KeyCode.HASH;
			case 164:
				return KeyCode.DOLLAR;
			case 166:
				return KeyCode.APP_CONTROL_BACK;
			case 167:
				return KeyCode.APP_CONTROL_FORWARD;
			case 168:
				return KeyCode.APP_CONTROL_REFRESH;
			case 170:
				return KeyCode.ASTERISK;
			case 171:
				return KeyCode.GRAVE;
			case 173:
				return KeyCode.MUTE;
			case 174:
				return KeyCode.VOLUME_DOWN;
			case 175:
				return KeyCode.VOLUME_UP;
			case 176:
				return KeyCode.MEDIA_NEXT_TRACK;
			case 177:
				return KeyCode.MEDIA_PREVIOUS_TRACK;
			case 178:
				return KeyCode.MEDIA_STOP;
			case 179:
				return KeyCode.MEDIA_PLAY;
			case 181:
				return KeyCode.MUTE;
			case 186:
				return KeyCode.SEMICOLON;
			case 187:
				return KeyCode.EQUALS;
			case 188:
				return KeyCode.COMMA;
			case 189:
				return KeyCode.MINUS;
			case 190:
				return KeyCode.PERIOD;
			case 191:
				return KeyCode.SLASH;
			case 192:
				return KeyCode.GRAVE;
			case 193:
				return KeyCode.QUESTION;
			case 219:
				return KeyCode.LEFT_BRACKET;
			case 220:
				return KeyCode.BACKSLASH;
			case 221:
				return KeyCode.RIGHT_BRACKET;
			case 222:
				return KeyCode.SINGLE_QUOTE;
			case 223:
				return KeyCode.GRAVE;
			case 224:
				return KeyCode.LEFT_META;
			case 226:
				return KeyCode.BACKSLASH;
		}

		return keyCode;
	}

	public function configureFrameTiming(profile:FrameProfile, frameRate:Float, options:FrameOptions):Void
	{
		// 0 runs a frame on every animation frame; any other rate is a cap, 60 and above too
		if (frameRate == 0)
		{
			framePeriod = -1;
		}
		else if (frameRate > 0)
		{
			framePeriod = 1000.0 / frameRate;
		}
		else
		{
			framePeriod = 1000;
		}

		var idleFrameRate:Null<Float> = Reflect.hasField(options, "idleFrameRate") ? options.idleFrameRate : null;
		idlePeriod = (idleFrameRate != null && idleFrameRate > 0) ? 1000.0 / idleFrameRate : 0;
	}

	public function requestFrame():Void
	{
		// Taken on the browser's next animation frame
		frameRequested = true;
	}

	public function requestDelivery():Void
	{
		// Taken on the browser's next animation frame, by its update if one is due
		deliveryRequested = true;
	}

	public function exec():Int
	{
		Browser.window.addEventListener("keydown", handleKeyEvent, false);
		Browser.window.addEventListener("keyup", handleKeyEvent, false);
		Browser.window.addEventListener("focus", handleWindowEvent, false);
		Browser.window.addEventListener("blur", handleWindowEvent, false);
		Browser.window.addEventListener("focus", handleFrameFallbackState, false);
		Browser.window.addEventListener("blur", handleFrameFallbackState, false);
		Browser.document.addEventListener("visibilitychange", handleFrameFallbackState, false);
		Browser.window.addEventListener("resize", handleWindowEvent, false);
		Browser.window.addEventListener("beforeunload", handleWindowEvent, false);
		Browser.window.addEventListener("canvasVisibilityChange", handleWindowEvent, false);

		untyped #if haxe4 js.Syntax.code #else __js__ #end ("
			var canvas = document.querySelector('canvas');
			if (canvas && 'IntersectionObserver' in window) {
				var observer = new IntersectionObserver(function(entries) {
					var visible = entries[0].isIntersecting;

					// idk if js has an event for what i want but that works for now
					var event = new CustomEvent('canvasVisibilityChange', {
						detail: { visible: visible }
					});

					window.dispatchEvent(event);
				});
				observer.observe(canvas);
			}
		");

		if (accelerometer != null)
		{
			Browser.window.addEventListener("devicemotion", handleAccelEvent, false);
		}

		if (gyroscope != null)
		{
			Browser.window.addEventListener("deviceorientation", handleGyroEvent, false);
		}

		systemThemeQuery = Browser.window.matchMedia("(prefers-color-scheme: dark)");

		systemThemeQuery.addEventListener("change", handleSystemThemeChange);

		#if stats
		stats = untyped js.Syntax.code("new Stats ()");
		stats.domElement.style.position = "absolute";
		stats.domElement.style.top = "0px";
		Browser.document.body.appendChild(stats.domElement);
		#end

		untyped js.Syntax.code("
			if (!CanvasRenderingContext2D.prototype.isPointInStroke) {
				CanvasRenderingContext2D.prototype.isPointInStroke = function (path, x, y) {
					return false;
				};
			}
			if (!CanvasRenderingContext2D.prototype.isPointInPath) {
				CanvasRenderingContext2D.prototype.isPointInPath = function (path, x, y) {
					return false;
				};
			}

			if ('performance' in window == false) {
				window.performance = {};
			}

			if ('now' in window.performance == false) {
				var offset = Date.now();
				if (performance.timing && performance.timing.navigationStart) {
					offset = performance.timing.navigationStart
				}
				window.performance.now = function now() {
					return Date.now() - offset;
				}
			}

			var lastTime = 0;
			var vendors = ['ms', 'moz', 'webkit', 'o'];
			for (var x = 0; x < vendors.length && !window.requestAnimationFrame; ++x) {
				window.requestAnimationFrame = window[vendors[x]+'RequestAnimationFrame'];
				window.cancelAnimationFrame = window[vendors[x]+'CancelAnimationFrame'] || window[vendors[x]+'CancelRequestAnimationFrame'];
			}

			if (!window.requestAnimationFrame)
				window.requestAnimationFrame = function(callback, element) {
					var currTime = window.performance.now();
					var timeToCall = Math.max(0, 16 - (currTime - lastTime));
					var id = window.setTimeout(function() { callback(currTime + timeToCall); },
					  timeToCall);
					lastTime = currTime + timeToCall;
					return id;
				};

			if (!window.cancelAnimationFrame)
				window.cancelAnimationFrame = function(id) {
					clearTimeout(id);
				};

			window.requestAnimFrame = window.requestAnimationFrame;
		");

		lastUpdate = Browser.window.performance.now();
		lastAnimationFrame = lastUpdate;

		handleApplicationEvent();
		Browser.window.requestAnimationFrame(cast handleAnimationFrame);

		handleFrameFallbackState();

		return 0;
	}

	public function exit():Void
	{
		stopFrameFallback();
	}

	public function getDeviceOrientation():Orientation
	{
		if (Browser.window.screen.orientation != null)
		{
			switch (Browser.window.screen.orientation.type)
			{
				case PORTRAIT_PRIMARY:
					return PORTRAIT;
				case PORTRAIT_SECONDARY:
					return PORTRAIT_FLIPPED;
				case LANDSCAPE_PRIMARY:
					return LANDSCAPE;
				case LANDSCAPE_SECONDARY:
					return LANDSCAPE_FLIPPED;
				default:
					// fall through to unknown
			}
		}
		return UNKNOWN;
	}

	private function handleAnimationFrame(?__):Void
	{
		lastAnimationFrame = Browser.window.performance.now();
		handleApplicationEvent();
		Browser.window.requestAnimationFrame(cast handleAnimationFrame);
	}

	private function handleApplicationEvent(?__):Void
	{
		// TODO: Support independent window frame rates

		// navigator.getGamepads() makes a new snapshot each time, so it isn't called while no pad is
		// connected, as browsers expose a pad only once it is used on the page and say so
		if (!gamepadEvents || gamepadsConnected > 0)
		{
			updateGameDevices();
		}

		// The time requestAnimationFrame gives is when the browser's frame began, which comes at
		// even intervals where performance.now() in the callback doesn't
		currentUpdate = (timestamp != null && timestamp > 0) ? timestamp : Browser.window.performance.now();

		currentUpdate = Browser.window.performance.now();
		if (lastAnimationFrame < currentUpdate)
		{
			lastAnimationFrame = currentUpdate;
		}

		// While no frame is asked for, frames come at the idle rate where that is the slower
		if (due && idlePeriod > 0 && idlePeriod > framePeriod && !frameRequested)
		{
			due = currentUpdate >= lastUpdate + idlePeriod - FRAME_SLACK;
		}

		if (due)
		{
			#if stats
			stats.begin();
			#end

			// A new size clears the canvas, so it is taken in a frame that draws again before the
			// page is painted (#2556)
			for (window in parent.__windows)
			{
				window.__backend.updateSizeForFrame();
			}

			// This frame is the one that was asked for. One asked for while it runs comes after it.
			frameRequested = false;
			// And its update hands over what waits for the main thread
			deliveryRequested = false;
			lastDelivery = currentUpdate;
			deltaTime = currentUpdate - lastUpdate;
			parent.frameDeltaTime = deltaTime;

			// Whole milliseconds, which add up to the time that passed, as on native targets
			var elapsed = deltaTime + deltaRemainder;
			var rounded = Math.round(elapsed);
			deltaRemainder = elapsed - rounded;

			for (window in parent.__windows)
			{
				parent.onUpdate.dispatch(deltaTime);
				if (window.context != null)
					window.onRender.dispatch(window.context);
			}

			#if stats
			stats.end();
			#end

			if (framePeriod < 0)
			{
				nextUpdate = currentUpdate;
			}
			else
			{
				// From when this frame was due, so frames that come late keep the rate, or from when
				// it came if that was earlier, so a display a little faster than the rate never
				// builds up enough to skip one. A frame more than a period late starts afresh.
				// A display faster than the rate by more than a frame a second is held to the rate,
				// from when each frame was due, so frames that come up to FRAME_SLACK early can't
				// let every display frame through (#2621)
				var rate = 1000 / framePeriod;
				var fasterDisplay = displayPeriod <= 0 || displayPeriod < framePeriod * rate / (rate + 1);
				nextUpdate = (fasterDisplay ? nextUpdate : Math.min(currentUpdate, nextUpdate)) + framePeriod;
				if (nextUpdate < currentUpdate) nextUpdate = currentUpdate + framePeriod;
			}

			lastUpdate = currentUpdate;
		}
	}

	private function handleFrameFallbackState(?__):Void
	{
		#if html5
		var hidden:Bool = Browser.document.hidden;
		var focused:Bool = untyped Browser.document.hasFocus();
		var shouldRunFallback:Bool = hidden || !focused;

		if (shouldRunFallback)
		{
			startFrameFallback();
		}
		else
		{
			stopFrameFallback();
		}
		#end
	}

	private function startFrameFallback():Void
	{
		if (frameFallbackActive)
			return;

		frameFallbackActive = true;

		try
		{
			frameFallbackWorkerURL = untyped js.Syntax.code("URL.createObjectURL(new Blob([\"setInterval(function(){postMessage(0);},16);\"],{type:\"application/javascript\"}))");
			frameFallbackWorker = untyped js.Syntax.code("new Worker({0})", frameFallbackWorkerURL);
			frameFallbackWorker.onmessage = function(_)
			{
				var now:Float = Browser.window.performance.now();
				if (now - lastAnimationFrame >= 50)
				{
					handleApplicationEvent();
				}
			};
		}
		catch (error:Dynamic)
		{
			frameFallbackTimer = Browser.window.setInterval(function()
			{
				var now:Float = Browser.window.performance.now();
				if (now - lastAnimationFrame >= 50)
				{
					handleApplicationEvent();
				}
			}, 16);
		}
	}

	private function stopFrameFallback():Void
	{
		if (!frameFallbackActive)
			return;

		frameFallbackActive = false;

		if (frameFallbackWorker != null)
		{
			untyped frameFallbackWorker.terminate();
			frameFallbackWorker = null;
		}

		if (frameFallbackWorkerURL != null)
		{
			untyped Browser.window.URL.revokeObjectURL(frameFallbackWorkerURL);
			frameFallbackWorkerURL = null;
		}

		if (frameFallbackTimer >= 0)
		{
			Browser.window.clearInterval(frameFallbackTimer);
			frameFallbackTimer = -1;
		}
	}

	private function handleSystemThemeChange(event:MediaQueryListEvent):Void
	{
		parent.onThemeChange.dispatch();
	}

	// The display's period, the median of the last few times between animation frames, or 0 until
	// there are enough of them since the page last stopped giving frames
	private function updateDisplayPeriod(time:Float):Float
	{
		var interval = time - lastAnimationFrame;
		lastAnimationFrame = time;

		if (interval <= 0 || interval > 100)
		{
			displayIntervals = [];
			return 0;
		}

		displayIntervals.push(interval);
		if (displayIntervals.length > 5) displayIntervals.shift();
		if (displayIntervals.length < 3) return 0;

		var sorted = displayIntervals.copy();
		sorted.sort(Reflect.compare);
		return sorted[sorted.length >> 1];
	}

	public function setMenu(menu:Menu):Void
	{
		// Shown by the windows without a menu of their own
		for (window in parent.__windows)
		{
			if (window.__menu == null) window.__backend.setMenu(null);
		}
	}

	public function setVSyncMode(mode:VSyncMode):Void {}

	private function handleKeyEvent(event:KeyboardEvent):Void
	{
		if (parent.window != null)
		{
			// space and arrow keys

			// switch (event.keyCode) {

			// 	case 32, 37, 38, 39, 40: event.preventDefault ();

			// }

			// TODO: Use event.key instead where supported

			var keyCode = cast convertKeyCode(event.keyCode != null ? event.keyCode : event.which);
			var modifier = (event.shiftKey ? (KeyModifier.SHIFT) : 0) | (event.ctrlKey ? (KeyModifier.CTRL) : 0) | (event.altKey ? (KeyModifier.ALT) : 0) | (event.metaKey ? (KeyModifier.META) : 0);
			var timestamp = haxe.Int64.fromFloat(event.timeStamp * 1e+6);

			if (event.type == "keydown")
			{
				parent.window.onKeyDown.dispatch(keyCode, modifier);
				parent.window.onKeyDownPrecise.dispatch(keyCode, modifier, timestamp);

				if ((parent.window.onKeyDown.canceled || parent.window.onKeyDownPrecise.canceled) && event.cancelable)
				{
					event.preventDefault();
				}
			}
			else
			{
				parent.window.onKeyUp.dispatch(keyCode, modifier);
				parent.window.onKeyUpPrecise.dispatch(keyCode, modifier, timestamp);

				if ((parent.window.onKeyUp.canceled || parent.window.onKeyUpPrecise.canceled) && event.cancelable)
				{
					event.preventDefault();
				}
			}
		}
	}

	private function handleAccelEvent(event:DeviceMotionEvent):Void
	{
		if (accelerometer != null)
		{
			accelerometer.onUpdate.dispatch(event.accelerationIncludingGravity.x, event.accelerationIncludingGravity.y, event.accelerationIncludingGravity.z);
		}
	}

	private function handleGyroEvent(event:DeviceOrientationEvent):Void
	{
		if (gyroscope != null)
		{
			gyroscope.onUpdate.dispatch(event.beta, event.gamma, event.alpha);
		}
	}

	@:keep
	private function handleWindowEvent(event:js.html.Event):Void
	{
		if (parent.window != null)
		{
			switch (event.type)
			{
				case "focus":
					if (!preferVisibilityChange && hidden)
					{
						parent.window.onFocusIn.dispatch();
						parent.window.onActivate.dispatch();
						hidden = false;
					}

				case "blur":
					// Keys released while the page has no focus dispatch no keyup to it
					keysDown = [];

					if (!preferVisibilityChange && !hidden)
					{
						parent.window.onFocusOut.dispatch();
						parent.window.onDeactivate.dispatch();
						hidden = true;
					}

				case 'canvasVisibilityChange':
					var e:js.html.CustomEvent = cast event;
					if (!e.detail.visible)
					{
						if (!hidden)
						{
							parent.window.onFocusOut.dispatch();
							parent.window.onDeactivate.dispatch();
							hidden = true;
						}
					}
					else
					{
						if (hidden)
						{
							parent.window.onFocusIn.dispatch();
							parent.window.onActivate.dispatch();
							hidden = false;
						}
					}

				case "visibilitychange":
					if (Browser.document.hidden) keysDown = [];

					if (Browser.document.hidden && !hidden)
					{
						parent.window.onFocusOut.dispatch();
						parent.window.onDeactivate.dispatch();
						hidden = true;
					}
					else if (!Browser.document.hidden && hidden)
					{
						parent.window.onFocusIn.dispatch();
						parent.window.onActivate.dispatch();
						hidden = false;
					}

				case "resize":
					parent.window.__backend.handleResizeEvent(event);

				case "beforeunload":
					// Mobile Chrome dispatches 'beforeunload' after device sleep,
					// but returns later without reloading the page. This triggers
					// a window.onClose(), without us creating the window again.
					//
					// For now, let focus in/out and activate/deactivate trigger
					// on blur and focus, and do not dispatch a closed window event
					// since it may actually never close.

					// if (!event.defaultPrevented) {

					// 		parent.window.onClose.dispatch ();

					// 		if (parent.window != null && parent.window.onClose.canceled && event.cancelable) {

					// 			event.preventDefault ();

					// 		}

					// 	}
			}
		}
	}

	private function handleGamepadEvent(event:Dynamic):Void
	{
		switch (event.type)
		{
			case "gamepadconnected":
				gamepadsConnected++;

			case "gamepaddisconnected":
				if (gamepadsConnected > 0) gamepadsConnected--;

				// Some browsers leave a pad out of getGamepads() once it's gone, so polling wouldn't see it go
				forgetGameDevice(event.gamepad != null ? event.gamepad.index : -1);

			default:
		}
	}

	private function updateGameDevices():Void
	{
		var devices = Joystick.__getDeviceData();
		if (devices == null)
			return;

		var id, gamepad, joystick, data:Dynamic, cache;

		for (i in 0...devices.length)
		{
			id = i;
			data = devices[id];

			if (data == null)
				continue;

			if (!gameDeviceCache.exists(id))
			{
				cache = new GameDeviceData();
				cache.id = id;
				cache.connected = data.connected;

				for (i in 0...data.buttons.length)
				{
					cache.buttons.push(data.buttons[i].value);
				}

				for (i in 0...data.axes.length)
				{
					cache.axes.push(data.axes[i]);
				}

				if (data.mapping == "standard")
				{
					cache.isGamepad = true;
				}

				gameDeviceCache.set(id, cache);

				if (data.connected)
				{
					Joystick.__connect(id);

					if (cache.isGamepad)
					{
						Gamepad.__connect(id);
					}
				}
			}

			cache = gameDeviceCache.get(id);

			joystick = Joystick.devices.get(id);
			gamepad = Gamepad.devices.get(id);

			if (data.connected)
			{
				var button:GamepadButton;
				var value:Float;

				for (i in 0...data.buttons.length)
				{
					value = data.buttons[i].value;
					// When the browser last read the gamepad, on the clock key events use
					var timestamp = data.timestamp != null ? Std.int(data.timestamp) : System.getTimer();

					if (value != cache.buttons[i])
					{
						if (i == 6)
						{
							joystick.onAxisMove.dispatch(data.axes.length, value);
							if (gamepad != null)
								gamepad.onAxisMove.dispatch(GamepadAxis.TRIGGER_LEFT, value);
						}
						else if (i == 7)
						{
							joystick.onAxisMove.dispatch(data.axes.length + 1, value);
							if (gamepad != null)
								gamepad.onAxisMove.dispatch(GamepadAxis.TRIGGER_RIGHT, value);
						}
						else
						{
							if (value > 0)
							{
								joystick.onButtonDown.dispatch(i);
							}
							else
							{
								joystick.onButtonUp.dispatch(i);
							}

							if (gamepad != null)
							{
								button = switch (i)
								{
									case 0: GamepadButton.SOUTH;
									case 1: GamepadButton.EAST;
									case 2: GamepadButton.WEST;
									case 3: GamepadButton.NORTH;
									case 4: GamepadButton.LEFT_SHOULDER;
									case 5: GamepadButton.RIGHT_SHOULDER;
									case 8: GamepadButton.BACK;
									case 9: GamepadButton.START;
									case 10: GamepadButton.LEFT_STICK;
									case 11: GamepadButton.RIGHT_STICK;
									case 12: GamepadButton.DPAD_UP;
									case 13: GamepadButton.DPAD_DOWN;
									case 14: GamepadButton.DPAD_LEFT;
									case 15: GamepadButton.DPAD_RIGHT;
									case 16: GamepadButton.GUIDE;
									default: continue;
								}

								var timestamp = haxe.Int64.fromFloat(js.Browser.window.performance.now() * 1e+6);

								if (value > 0)
								{
									gamepad.onButtonDown.dispatch(button);
									gamepad.onButtonDownPrecise.dispatch(button, timestamp);
								}
								else
								{
									gamepad.onButtonUp.dispatch(button);
									gamepad.onButtonUpPrecise.dispatch(button, timestamp);
								}
							}
						}

						cache.buttons[i] = value;
					}
				}

				for (i in 0...data.axes.length)
				{
					if (data.axes[i] != cache.axes[i])
					{
						joystick.onAxisMove.dispatch(i, data.axes[i]);
						if (gamepad != null)
							gamepad.onAxisMove.dispatch(i, data.axes[i]);
						cache.axes[i] = data.axes[i];
					}
				}
			}
			else
			{
				forgetGameDevice(id);
			}
		}

		// Or the list can end before it
		for (id in [for (id in gameDeviceCache.keys()) if (id >= devices.length) id])
		{
			forgetGameDevice(id);
		}
	}

	/** Forgets a pad that has gone, so one that connects at its index after it is connected afresh **/
	private function forgetGameDevice(id:Int):Void
	{
		var cache = gameDeviceCache.get(id);
		if (cache == null || !cache.connected) return;

		gameDeviceCache.remove(id);
		Joystick.__disconnect(id);
		Gamepad.__disconnect(id);
	}
}

class GameDeviceData
{
	public var connected:Bool;
	public var id:Int;
	public var isGamepad:Bool;
	public var buttons:Array<Float>;
	public var axes:Array<Float>;

	public function new()
	{
		connected = true;
		buttons = [];
		axes = [];
	}
}
