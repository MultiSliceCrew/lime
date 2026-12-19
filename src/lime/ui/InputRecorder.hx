package lime.ui;

import haxe.Int64;
import haxe.Json;
import haxe.Timer;
import lime.app.Application;
import lime.app.Event;

enum abstract InputEventType(Int) from Int to Int
{
	var KEY_DOWN = 0;
	var KEY_UP = 1;
	var TEXT_INPUT = 2;
	var MOUSE_DOWN = 3;
	var MOUSE_UP = 4;
	var MOUSE_MOVE = 5;
	var MOUSE_WHEEL = 6;
	var TOUCH_START = 7;
	var TOUCH_MOVE = 8;
	var TOUCH_END = 9;
	var TOUCH_CANCEL = 10;
	var GAMEPAD_DOWN = 11;
	var GAMEPAD_UP = 12;
	var GAMEPAD_AXIS = 13;
}

typedef RecordedInput =
{
	var t:Float;
	var e:InputEventType;
	var a:Array<Float>;
	@:optional var s:String;
}

class InputRecorder
{
	public static inline final FORMAT_VERSION:Int = 1;

	public var recording(default, null):Bool = false;
	public var events(default, null):Array<RecordedInput> = [];
	public var duration(get, never):Float;
	public var window(default, null):Window;

	public var recordKeyboard:Bool = true;
	public var recordMouse:Bool = true;
	public var recordTouch:Bool = true;
	public var recordGamepad:Bool = true;
	public var recordMouseMove:Bool = true;

	var startTime:Float = 0;
	var gamepadListeners:Map<Gamepad, Array<Void->Void>> = new Map();

	public function new(?window:Window)
	{
		this.window = window != null ? window : (Application.current != null ? Application.current.window : null);
	}

	public function start(clear:Bool = true):Void
	{
		if (recording) return;
		if (clear) events = [];
		startTime = Timer.stamp() - (clear || events.length == 0 ? 0 : events[events.length - 1].t);
		recording = true;

		if (window != null)
		{
			window.onKeyDown.add(onKeyDown);
			window.onKeyUp.add(onKeyUp);
			window.onTextInput.add(onTextInput);
			window.onMouseDown.add(onMouseDown);
			window.onMouseUp.add(onMouseUp);
			window.onMouseMove.add(onMouseMove);
			window.onMouseWheel.add(onMouseWheel);
		}

		Touch.onStart.add(onTouchStart);
		Touch.onMove.add(onTouchMove);
		Touch.onEnd.add(onTouchEnd);
		Touch.onCancel.add(onTouchCancel);

		for (gamepad in Gamepad.devices)
			attachGamepad(gamepad);
		Gamepad.onConnect.add(attachGamepad);
	}

	public function stop():Void
	{
		if (!recording) return;
		recording = false;

		if (window != null)
		{
			window.onKeyDown.remove(onKeyDown);
			window.onKeyUp.remove(onKeyUp);
			window.onTextInput.remove(onTextInput);
			window.onMouseDown.remove(onMouseDown);
			window.onMouseUp.remove(onMouseUp);
			window.onMouseMove.remove(onMouseMove);
			window.onMouseWheel.remove(onMouseWheel);
		}

		Touch.onStart.remove(onTouchStart);
		Touch.onMove.remove(onTouchMove);
		Touch.onEnd.remove(onTouchEnd);
		Touch.onCancel.remove(onTouchCancel);

		Gamepad.onConnect.remove(attachGamepad);
		for (removers in gamepadListeners)
			for (remove in removers)
				remove();
		gamepadListeners.clear();
	}

	public function clear():Void
	{
		events = [];
		startTime = Timer.stamp();
	}

	public function mark(label:String):Void
	{
		if (recording) events.push({t: now(), e: TEXT_INPUT, a: [-1], s: label});
	}

	public function toJson():String
	{
		return Json.stringify({version: FORMAT_VERSION, events: events});
	}

	public static function fromJson(content:String):Array<RecordedInput>
	{
		var data:Dynamic = Json.parse(content);
		if (data == null || data.events == null) return [];
		var list:Array<RecordedInput> = [];
		for (item in (data.events : Array<Dynamic>))
		{
			if (item == null || item.t == null || item.e == null) continue;
			var args:Array<Float> = item.a != null ? [for (value in (item.a : Array<Dynamic>)) (value : Float)] : [];
			var entry:RecordedInput = {t: item.t, e: item.e, a: args};
			if (item.s != null) entry.s = item.s;
			list.push(entry);
		}
		list.sort(function(a, b) return a.t < b.t ? -1 : (a.t > b.t ? 1 : 0));
		return list;
	}

	inline function now():Float
	{
		return Timer.stamp() - startTime;
	}

	inline function push(type:InputEventType, args:Array<Float>, ?text:String):Void
	{
		if (InputPlayer.dispatching) return;
		var entry:RecordedInput = {t: now(), e: type, a: args};
		if (text != null) entry.s = text;
		events.push(entry);
	}

	function onKeyDown(key:KeyCode, modifier:KeyModifier):Void
	{
		if (recordKeyboard) push(KEY_DOWN, [(key : Int), (modifier : Int)]);
	}

	function onKeyUp(key:KeyCode, modifier:KeyModifier):Void
	{
		if (recordKeyboard) push(KEY_UP, [(key : Int), (modifier : Int)]);
	}

	function onTextInput(text:String):Void
	{
		if (recordKeyboard) push(TEXT_INPUT, [], text);
	}

	function onMouseDown(x:Float, y:Float, button:MouseButton):Void
	{
		if (recordMouse) push(MOUSE_DOWN, [x, y, (button : Int)]);
	}

	function onMouseUp(x:Float, y:Float, button:Int):Void
	{
		if (recordMouse) push(MOUSE_UP, [x, y, button]);
	}

	function onMouseMove(x:Float, y:Float):Void
	{
		if (recordMouse && recordMouseMove) push(MOUSE_MOVE, [x, y]);
	}

	function onMouseWheel(dx:Float, dy:Float, mode:MouseWheelMode):Void
	{
		if (recordMouse) push(MOUSE_WHEEL, [dx, dy, Type.enumIndex(mode)]);
	}

	inline function touchArgs(touch:Touch):Array<Float>
	{
		return [touch.id, touch.x, touch.y, touch.dx, touch.dy, touch.pressure, touch.device];
	}

	function onTouchStart(touch:Touch):Void
	{
		if (recordTouch) push(TOUCH_START, touchArgs(touch));
	}

	function onTouchMove(touch:Touch):Void
	{
		if (recordTouch) push(TOUCH_MOVE, touchArgs(touch));
	}

	function onTouchEnd(touch:Touch):Void
	{
		if (recordTouch) push(TOUCH_END, touchArgs(touch));
	}

	function onTouchCancel(touch:Touch):Void
	{
		if (recordTouch) push(TOUCH_CANCEL, touchArgs(touch));
	}

	function attachGamepad(gamepad:Gamepad):Void
	{
		if (gamepad == null || gamepadListeners.exists(gamepad)) return;

		var down = function(button:GamepadButton):Void
		{
			if (recordGamepad) push(GAMEPAD_DOWN, [gamepad.id, (button : Int)]);
		};
		var up = function(button:GamepadButton):Void
		{
			if (recordGamepad) push(GAMEPAD_UP, [gamepad.id, (button : Int)]);
		};
		var axis = function(axis:GamepadAxis, value:Float):Void
		{
			if (recordGamepad) push(GAMEPAD_AXIS, [gamepad.id, (axis : Int), value]);
		};
		var disconnect:Void->Void = null;
		disconnect = function():Void
		{
			var removers = gamepadListeners.get(gamepad);
			if (removers != null) for (remove in removers)
				remove();
			gamepadListeners.remove(gamepad);
		};

		gamepad.onButtonDown.add(down);
		gamepad.onButtonUp.add(up);
		gamepad.onAxisMove.add(axis);
		gamepad.onDisconnect.add(disconnect);

		gamepadListeners.set(gamepad, [
			function() gamepad.onButtonDown.remove(down),
			function() gamepad.onButtonUp.remove(up),
			function() gamepad.onAxisMove.remove(axis),
			function() gamepad.onDisconnect.remove(disconnect)
		]);
	}

	function get_duration():Float
	{
		return events.length == 0 ? 0 : events[events.length - 1].t;
	}
}

class InputPlayer
{
	public static var dispatching(default, null):Bool = false;

	public var onComplete(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onMark(default, null):Event<String->Void> = new Event<String->Void>();

	public var events(default, null):Array<RecordedInput>;
	public var playing(default, null):Bool = false;
	public var paused(default, null):Bool = false;
	public var time(default, null):Float = 0;
	public var speed:Float = 1;
	public var loop:Bool = false;
	public var blockLiveInput(default, set):Bool = false;
	public var window(default, null):Window;

	var index:Int = 0;
	var lastStamp:Float = 0;
	var blocking:Bool = false;
	var blockers:Array<Void->Void> = [];

	public function new(events:Array<RecordedInput>, ?window:Window)
	{
		this.events = events != null ? events : [];
		this.window = window != null ? window : (Application.current != null ? Application.current.window : null);
	}

	public static function fromJson(content:String, ?window:Window):InputPlayer
	{
		return new InputPlayer(InputRecorder.fromJson(content), window);
	}

	public function play(from:Float = 0):Void
	{
		seek(from);
		paused = false;
		if (!playing)
		{
			playing = true;
			lastStamp = Timer.stamp();
			if (Application.current != null) Application.current.onUpdate.add(update);
		}
		refreshBlocking();
	}

	public function pause():Void
	{
		paused = true;
	}

	public function resume():Void
	{
		if (!playing) return;
		paused = false;
		lastStamp = Timer.stamp();
	}

	public function stop():Void
	{
		if (!playing) return;
		playing = false;
		paused = false;
		if (Application.current != null) Application.current.onUpdate.remove(update);
		refreshBlocking();
	}

	public function seek(value:Float):Void
	{
		time = Math.max(0, value);
		index = 0;
		while (index < events.length && events[index].t < time)
			index++;
	}

	function update(_:Float):Void
	{
		var stamp:Float = Timer.stamp();
		var delta:Float = stamp - lastStamp;
		lastStamp = stamp;
		if (paused) return;

		time += delta * speed;
		while (index < events.length && events[index].t <= time)
		{
			dispatch(events[index]);
			index++;
		}

		if (index >= events.length)
		{
			if (loop && events.length > 0)
			{
				seek(0);
			}
			else
			{
				stop();
				onComplete.dispatch();
			}
		}
	}

	public function dispatch(input:RecordedInput):Void
	{
		var a:Array<Float> = input.a;
		var stamp:Int64 = Int64.fromFloat(Timer.stamp() * 1000000000);
		dispatching = true;
		try
		{
			switch (input.e)
			{
				case KEY_DOWN:
					if (window != null)
					{
						window.onKeyDown.dispatch(Std.int(a[0]), Std.int(a[1]));
						window.onKeyDownPrecise.dispatch(Std.int(a[0]), Std.int(a[1]), stamp);
					}
				case KEY_UP:
					if (window != null)
					{
						window.onKeyUp.dispatch(Std.int(a[0]), Std.int(a[1]));
						window.onKeyUpPrecise.dispatch(Std.int(a[0]), Std.int(a[1]), stamp);
					}
				case TEXT_INPUT:
					if (a.length > 0 && a[0] == -1) onMark.dispatch(input.s);
					else if (window != null && input.s != null) window.onTextInput.dispatch(input.s);
				case MOUSE_DOWN:
					if (window != null) window.onMouseDown.dispatch(a[0], a[1], Std.int(a[2]));
				case MOUSE_UP:
					if (window != null) window.onMouseUp.dispatch(a[0], a[1], Std.int(a[2]));
				case MOUSE_MOVE:
					if (window != null) window.onMouseMove.dispatch(a[0], a[1]);
				case MOUSE_WHEEL:
					if (window != null) window.onMouseWheel.dispatch(a[0], a[1], Type.createEnumIndex(MouseWheelMode, Std.int(a[2])));
				case TOUCH_START:
					Touch.onStart.dispatch(touch(a, stamp));
				case TOUCH_MOVE:
					Touch.onMove.dispatch(touch(a, stamp));
				case TOUCH_END:
					Touch.onEnd.dispatch(touch(a, stamp));
				case TOUCH_CANCEL:
					Touch.onCancel.dispatch(touch(a, stamp));
				case GAMEPAD_DOWN:
					var gamepad:Gamepad = Gamepad.devices.get(Std.int(a[0]));
					if (gamepad != null)
					{
						gamepad.onButtonDown.dispatch(Std.int(a[1]));
						gamepad.onButtonDownPrecise.dispatch(Std.int(a[1]), stamp);
					}
				case GAMEPAD_UP:
					var gamepad:Gamepad = Gamepad.devices.get(Std.int(a[0]));
					if (gamepad != null)
					{
						gamepad.onButtonUp.dispatch(Std.int(a[1]));
						gamepad.onButtonUpPrecise.dispatch(Std.int(a[1]), stamp);
					}
				case GAMEPAD_AXIS:
					var gamepad:Gamepad = Gamepad.devices.get(Std.int(a[0]));
					if (gamepad != null)
					{
						gamepad.onAxisMove.dispatch(Std.int(a[1]), a[2]);
						gamepad.onAxisMovePrecise.dispatch(Std.int(a[1]), a[2], stamp);
					}
			}
		}
		catch (e:Dynamic)
		{
			dispatching = false;
			throw e;
		}
		dispatching = false;
	}

	static function touch(a:Array<Float>, stamp:Int64):Touch
	{
		return new Touch(a[1], a[2], Std.int(a[0]), a[3], a[4], a[5], Std.int(a[6]), stamp);
	}

	function set_blockLiveInput(value:Bool):Bool
	{
		blockLiveInput = value;
		refreshBlocking();
		return value;
	}

	function refreshBlocking():Void
	{
		var want:Bool = blockLiveInput && playing;
		if (want == blocking) return;
		blocking = want;

		if (!want)
		{
			for (remove in blockers)
				remove();
			blockers = [];
			return;
		}

		if (window != null)
		{
			var w:Window = window;
			block(w.onKeyDown, function(_, _) cancelLive(w.onKeyDown));
			block(w.onKeyDownPrecise, function(_, _, _) cancelLive(w.onKeyDownPrecise));
			block(w.onKeyUp, function(_, _) cancelLive(w.onKeyUp));
			block(w.onKeyUpPrecise, function(_, _, _) cancelLive(w.onKeyUpPrecise));
			block(w.onTextInput, function(_) cancelLive(w.onTextInput));
			block(w.onMouseDown, function(_, _, _) cancelLive(w.onMouseDown));
			block(w.onMouseUp, function(_, _, _) cancelLive(w.onMouseUp));
			block(w.onMouseMove, function(_, _) cancelLive(w.onMouseMove));
			block(w.onMouseWheel, function(_, _, _) cancelLive(w.onMouseWheel));
		}
		block(Touch.onStart, function(_) cancelLive(Touch.onStart));
		block(Touch.onMove, function(_) cancelLive(Touch.onMove));
		block(Touch.onEnd, function(_) cancelLive(Touch.onEnd));
		block(Touch.onCancel, function(_) cancelLive(Touch.onCancel));
		for (gamepad in Gamepad.devices)
		{
			var g:Gamepad = gamepad;
			block(g.onButtonDown, function(_) cancelLive(g.onButtonDown));
			block(g.onButtonDownPrecise, function(_, _) cancelLive(g.onButtonDownPrecise));
			block(g.onButtonUp, function(_) cancelLive(g.onButtonUp));
			block(g.onButtonUpPrecise, function(_, _) cancelLive(g.onButtonUpPrecise));
			block(g.onAxisMove, function(_, _) cancelLive(g.onAxisMove));
			block(g.onAxisMovePrecise, function(_, _, _) cancelLive(g.onAxisMovePrecise));
		}
	}

	function block(event:Dynamic, listener:Dynamic):Void
	{
		event.add(listener, false, 100000);
		blockers.push(function() event.remove(listener));
	}

	static function cancelLive(event:Dynamic):Void
	{
		if (!dispatching) event.cancel();
	}
}
