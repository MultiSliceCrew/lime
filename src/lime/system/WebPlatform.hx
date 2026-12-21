package lime.system;

import lime.app.Event;

/**
	Browser features for web builds: fullscreen, screen orientation lock, unlocking audio on the first
	tap, keeping the screen awake, and finding out what kind of browser the game runs in.
	Everything is safe to call on other targets, where it does nothing and reports `false`.

	```haxe
	WebPlatform.init();
	WebPlatform.onFirstInteraction.add(() -> trace("audio can play now"));
	if (WebPlatform.isMobile) WebPlatform.requestFullscreen(LANDSCAPE);
	```
**/
class WebPlatform
{
	/**
		Whether the game runs in a browser.
	**/
	public static var isWeb(get, never):Bool;

	/**
		Whether the browser runs on a phone or tablet.
	**/
	public static var isMobile(get, never):Bool;

	/**
		Whether the browser runs on an iPhone or iPad.
	**/
	public static var isIOS(get, never):Bool;

	/**
		Whether the browser runs on Android.
	**/
	public static var isAndroid(get, never):Bool;

	/**
		Whether the game runs inside an Android app's web view instead of a browser.
	**/
	public static var isAndroidWebView(get, never):Bool;

	/**
		Whether the game was opened as an installed web app, from the home screen.
	**/
	public static var isStandalone(get, never):Bool;

	/**
		Whether the page can go fullscreen. iPhones cannot, so add the game to the home screen there.
	**/
	public static var fullscreenSupported(get, never):Bool;

	/**
		Whether the page is fullscreen right now.
	**/
	public static var isFullscreen(get, never):Bool;

	/**
		Whether the player already tapped, clicked or pressed a key, so the browser allows sound.
	**/
	public static var interacted(default, null):Bool = false;

	/**
		Whether the page is in the background, like another tab is open.
	**/
	public static var hidden(get, never):Bool;

	/**
		How many screen pixels make one page pixel.
	**/
	public static var pixelRatio(get, never):Float;

	/**
		Whether the screen is kept awake right now.
	**/
	public static var wakeLocked(default, null):Bool = false;

	/**
		Dispatched once, on the first tap, click or key press, after audio was unlocked.
	**/
	public static var onFirstInteraction(default, null):Event<Void->Void> = new Event<Void->Void>();

	/**
		Dispatched when the page goes to the background (`true`) or comes back (`false`).
	**/
	public static var onHiddenChange(default, null):Event<Bool->Void> = new Event<Bool->Void>();

	/**
		Dispatched when the pixel ratio changes, like when the page is zoomed or moved to another screen.
	**/
	public static var onPixelRatioChange(default, null):Event<Float->Void> = new Event<Float->Void>();

	/**
		Dispatched when the page enters (`true`) or leaves (`false`) fullscreen.
	**/
	public static var onFullscreenChange(default, null):Event<Bool->Void> = new Event<Bool->Void>();

	/**
		Whether the screen should stay awake. The browser drops the lock when the page is hidden,
		so it is taken again when the page comes back.
	**/
	public static var keepAwake(default, set):Bool = false;

	@:noCompletion private static var initialized:Bool = false;
	@:noCompletion private static var wakeLock:Dynamic = null;
	@:noCompletion private static var lastPixelRatio:Float = 1;

	/**
		Starts listening to the browser. Called by lime when a web build starts; calling it again does nothing.
	**/
	public static function init():Void
	{
		if (initialized) return;
		initialized = true;

		#if (js && html5)
		var window = js.Browser.window;
		var document = js.Browser.document;
		if (window == null || document == null) return;

		lastPixelRatio = pixelRatio;

		for (type in ["pointerdown", "touchend", "mousedown", "keydown"])
		{
			window.addEventListener(type, onInteraction, true);
		}

		document.addEventListener("visibilitychange", function(_)
		{
			var isHidden = document.hidden;
			if (!isHidden && keepAwake) requestWakeLock();
			onHiddenChange.dispatch(isHidden);
		});

		document.addEventListener("fullscreenchange", function(_) onFullscreenChange.dispatch(isFullscreen));
		document.addEventListener("webkitfullscreenchange", function(_) onFullscreenChange.dispatch(isFullscreen));

		watchPixelRatio();
		#end
	}

	/**
		Makes the page fullscreen and, on phones, locks the orientation. Browsers only allow this
		right after a tap or key press, so call it from an input handler.
		@param orientation `ANY` leaves the orientation free.
		@return Whether the browser accepted the request.
	**/
	public static function requestFullscreen(orientation:WebOrientation = ANY):Bool
	{
		#if (js && html5)
		var element:Dynamic = js.Browser.document.documentElement;
		var request:Dynamic = element.requestFullscreen != null ? element.requestFullscreen : element.webkitRequestFullscreen;
		if (request == null) return false;

		try
		{
			var result:Dynamic = js.Syntax.code("{0}.call({1}, {navigationUI: 'hide'})", request, element);
			if (orientation != ANY)
			{
				if (result != null && result.then != null)
				{
					result.then(function(_) lockOrientation(orientation));
				}
				else
				{
					lockOrientation(orientation);
				}
			}
			return true;
		}
		catch (e:Dynamic)
		{
			return false;
		}
		#else
		return false;
		#end
	}

	/**
		Leaves fullscreen.
	**/
	public static function exitFullscreen():Void
	{
		#if (js && html5)
		var document:Dynamic = js.Browser.document;
		if (!isFullscreen) return;
		if (document.exitFullscreen != null) document.exitFullscreen();
		else if (document.webkitExitFullscreen != null) document.webkitExitFullscreen();
		#end
	}

	/**
		Locks the screen orientation. Most browsers only allow this while fullscreen.
		@return Whether the browser has the orientation API.
	**/
	public static function lockOrientation(orientation:WebOrientation):Bool
	{
		#if (js && html5)
		var screen:Dynamic = js.Browser.window.screen;
		if (screen == null || screen.orientation == null || screen.orientation.lock == null) return false;

		try
		{
			if (orientation == ANY)
			{
				screen.orientation.unlock();
				return true;
			}

			var result:Dynamic = screen.orientation.lock((orientation : String));
			if (result != null && result.then != null) result.then(null, function(_) {});
			return true;
		}
		catch (e:Dynamic)
		{
			return false;
		}
		#else
		return false;
		#end
	}

	/**
		Lets the browser rotate the screen freely again.
	**/
	public static function unlockOrientation():Void
	{
		lockOrientation(ANY);
	}

	/**
		Resumes every audio context the browser paused before the first interaction.
	**/
	public static function unlockAudio():Void
	{
		#if (js && html5)
		var context:Dynamic = #if lime_miniaudio null #else lime.media.AudioManager.audioContext #end;
		resumeContext(context);

		var howler:Dynamic = untyped js.Browser.window.Howler;
		if (howler != null)
		{
			resumeContext(howler.ctx);
			if (howler._unlockAudio != null) js.Syntax.code("try { {0}._unlockAudio(); } catch (e) {}", howler);
		}
		#end
	}

	@:noCompletion private static function resumeContext(context:Dynamic):Void
	{
		#if (js && html5)
		if (context == null || context.state != "suspended" || context.resume == null) return;
		var result:Dynamic = context.resume();
		if (result != null && result.then != null) result.then(null, function(_) {});

		var buffer:Dynamic = context.createBuffer(1, 1, 22050);
		var source:Dynamic = context.createBufferSource();
		source.buffer = buffer;
		source.connect(context.destination);
		if (source.start != null) source.start(0);
		#end
	}

	@:noCompletion private static function onInteraction(_):Void
	{
		unlockAudio();

		if (interacted) return;
		interacted = true;

		if (keepAwake && !wakeLocked) requestWakeLock();

		onFirstInteraction.dispatch();
	}

	@:noCompletion private static function watchPixelRatio():Void
	{
		#if (js && html5)
		var window:Dynamic = js.Browser.window;
		if (window.matchMedia == null) return;

		var query:Dynamic = window.matchMedia('(resolution: ${pixelRatio}dppx)');
		var handler:Dynamic = null;
		handler = function(_)
		{
			if (query.removeEventListener != null) query.removeEventListener("change", handler);
			var ratio = pixelRatio;
			if (ratio != lastPixelRatio)
			{
				lastPixelRatio = ratio;
				onPixelRatioChange.dispatch(ratio);
			}
			watchPixelRatio();
		};

		if (query.addEventListener != null) query.addEventListener("change", handler);
		#end
	}

	@:noCompletion private static function requestWakeLock():Void
	{
		#if (js && html5)
		var navigator:Dynamic = js.Browser.navigator;
		if (navigator == null || navigator.wakeLock == null || hidden) return;

		try
		{
			var result:Dynamic = navigator.wakeLock.request("screen");
			result.then(function(lock:Dynamic)
			{
				if (!keepAwake)
				{
					lock.release();
					return;
				}

				wakeLock = lock;
				wakeLocked = true;
				lock.addEventListener("release", function(_)
				{
					wakeLocked = false;
					wakeLock = null;
				});
			}, function(_) {});
		}
		catch (e:Dynamic) {}
		#end
	}

	@:noCompletion private static function set_keepAwake(value:Bool):Bool
	{
		keepAwake = value;

		#if (js && html5)
		if (value)
		{
			requestWakeLock();
		}
		else if (wakeLock != null)
		{
			wakeLock.release();
			wakeLock = null;
			wakeLocked = false;
		}
		#end

		return value;
	}

	@:noCompletion private static function userAgent():String
	{
		#if (js && html5)
		var navigator = js.Browser.navigator;
		return navigator != null && navigator.userAgent != null ? navigator.userAgent : "";
		#else
		return "";
		#end
	}

	@:noCompletion private static function get_isWeb():Bool
	{
		#if (js && html5)
		return true;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_isIOS():Bool
	{
		#if (js && html5)
		var agent = userAgent();
		if (~/iPad|iPhone|iPod/.match(agent)) return true;
		var navigator:Dynamic = js.Browser.navigator;
		return navigator.platform == "MacIntel" && navigator.maxTouchPoints != null && navigator.maxTouchPoints > 1;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_isAndroid():Bool
	{
		return userAgent().indexOf("Android") >= 0;
	}

	@:noCompletion private static function get_isAndroidWebView():Bool
	{
		var agent = userAgent();
		return agent.indexOf("Android") >= 0 && (agent.indexOf("; wv)") >= 0 || ~/Version\/[\d.]+ Chrome/.match(agent));
	}

	@:noCompletion private static function get_isMobile():Bool
	{
		#if (js && html5)
		var navigator:Dynamic = js.Browser.navigator;
		if (navigator.userAgentData != null && navigator.userAgentData.mobile == true) return true;
		return isIOS || isAndroid || ~/Mobile|Tablet|Silk|Kindle/.match(userAgent());
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_isStandalone():Bool
	{
		#if (js && html5)
		var window:Dynamic = js.Browser.window;
		if (window.navigator.standalone == true) return true;
		if (window.matchMedia == null) return false;
		return window.matchMedia("(display-mode: standalone)").matches == true || window.matchMedia("(display-mode: fullscreen)").matches == true;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_fullscreenSupported():Bool
	{
		#if (js && html5)
		var document:Dynamic = js.Browser.document;
		return document.fullscreenEnabled == true || document.webkitFullscreenEnabled == true;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_isFullscreen():Bool
	{
		#if (js && html5)
		var document:Dynamic = js.Browser.document;
		return document.fullscreenElement != null || document.webkitFullscreenElement != null;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_hidden():Bool
	{
		#if (js && html5)
		return js.Browser.document != null && js.Browser.document.hidden;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_pixelRatio():Float
	{
		#if (js && html5)
		var ratio:Dynamic = js.Browser.window.devicePixelRatio;
		return ratio != null && ratio > 0 ? ratio : 1;
		#else
		return 1;
		#end
	}
}

/**
	Screen orientations a web page can lock to.
**/
enum abstract WebOrientation(String) from String to String
{
	var ANY = "any";
	var LANDSCAPE = "landscape";
	var PORTRAIT = "portrait";
	var LANDSCAPE_PRIMARY = "landscape-primary";
	var PORTRAIT_PRIMARY = "portrait-primary";
}
