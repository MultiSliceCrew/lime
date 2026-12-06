package lime.ui;

import haxe.Timer;
import lime.app.Application;
import lime.app.Event;

class InputIdle
{
	public static var onIdle(default, null):Event<Float->Void> = new Event<Float->Void>();
	public static var onActive(default, null):Event<Float->Void> = new Event<Float->Void>();
	public static var onInput(default, null):Event<InputKind->Void> = new Event<InputKind->Void>();

	public static var threshold:Float = 60;
	public static var axisDeadzone:Float = 0.25;

	public static var started(default, null):Bool = false;
	public static var idle(default, null):Bool = false;
	public static var lastKind(default, null):InputKind = NONE;
	public static var seconds(get, never):Float;
	public static var inputs(default, null):Int = 0;

	static var lastInput:Float = 0;
	static var checker:Null<Timer> = null;
	static var hookedWindows:Array<Window> = [];
	static var hookedGamepads:Array<Gamepad> = [];

	public static function start(?idleSeconds:Float):Void
	{
		if (idleSeconds != null && idleSeconds > 0) threshold = idleSeconds;
		lastInput = Timer.stamp();
		if (started) return;
		started = true;
		var app:Null<Application> = Application.current;
		if (app != null)
		{
			for (window in app.windows)
				hookWindow(window);
			app.onCreateWindow.add(hookWindow);
		}
		Touch.onStart.add(onTouch);
		Touch.onMove.add(onTouch);
		for (gamepad in Gamepad.devices)
			hookGamepad(gamepad);
		Gamepad.onConnect.add(hookGamepad);
		checker = new Timer(250);
		checker.run = check;
	}

	public static function stop():Void
	{
		if (!started) return;
		started = false;
		var app:Null<Application> = Application.current;
		if (app != null) app.onCreateWindow.remove(hookWindow);
		for (window in hookedWindows)
		{
			window.onKeyDown.remove(onKey);
			window.onTextInput.remove(onText);
			window.onMouseDown.remove(onMouseDown);
			window.onMouseMove.remove(onMouseMove);
			window.onMouseWheel.remove(onMouseWheel);
		}
		hookedWindows = [];
		for (gamepad in hookedGamepads)
		{
			gamepad.onButtonDown.remove(onButton);
			gamepad.onAxisMove.remove(onAxis);
		}
		hookedGamepads = [];
		Touch.onStart.remove(onTouch);
		Touch.onMove.remove(onTouch);
		Gamepad.onConnect.remove(hookGamepad);
		if (checker != null) checker.stop();
		checker = null;
		idle = false;
	}

	public static function poke(kind:InputKind = OTHER):Void
	{
		var now:Float = Timer.stamp();
		var away:Float = now - lastInput;
		lastInput = now;
		lastKind = kind;
		inputs++;
		onInput.dispatch(kind);
		if (idle)
		{
			idle = false;
			onActive.dispatch(away);
		}
	}

	static function check():Void
	{
		if (!idle && seconds >= threshold)
		{
			idle = true;
			onIdle.dispatch(seconds);
		}
	}

	static function hookWindow(window:Window):Void
	{
		if (window == null || hookedWindows.indexOf(window) >= 0) return;
		hookedWindows.push(window);
		window.onKeyDown.add(onKey);
		window.onTextInput.add(onText);
		window.onMouseDown.add(onMouseDown);
		window.onMouseMove.add(onMouseMove);
		window.onMouseWheel.add(onMouseWheel);
		window.onClose.add(() -> hookedWindows.remove(window));
	}

	static function hookGamepad(gamepad:Gamepad):Void
	{
		if (gamepad == null || hookedGamepads.indexOf(gamepad) >= 0) return;
		hookedGamepads.push(gamepad);
		gamepad.onButtonDown.add(onButton);
		gamepad.onAxisMove.add(onAxis);
		gamepad.onDisconnect.add(() -> hookedGamepads.remove(gamepad));
	}

	static function onKey(_:KeyCode, _:KeyModifier):Void
		poke(KEYBOARD);

	static function onText(_:String):Void
		poke(KEYBOARD);

	static function onMouseDown(_:Float, _:Float, _:MouseButton):Void
		poke(MOUSE);

	static function onMouseMove(_:Float, _:Float):Void
		poke(MOUSE);

	static function onMouseWheel(_:Float, _:Float, _:MouseWheelMode):Void
		poke(MOUSE);

	static function onTouch(_:Touch):Void
		poke(TOUCH);

	static function onButton(_:GamepadButton):Void
		poke(GAMEPAD);

	static function onAxis(_:GamepadAxis, value:Float):Void
	{
		if (Math.abs(value) >= axisDeadzone) poke(GAMEPAD);
	}

	static function get_seconds():Float
	{
		return started ? Timer.stamp() - lastInput : 0;
	}
}

enum abstract InputKind(String) to String
{
	var NONE = "none";
	var KEYBOARD = "keyboard";
	var MOUSE = "mouse";
	var TOUCH = "touch";
	var GAMEPAD = "gamepad";
	var OTHER = "other";
}
