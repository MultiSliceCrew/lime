package lime.ui;

import lime.app.Application;
import lime.app.Event;

enum InputBinding
{
	Key(code:Int);
	Button(button:Int);
	Axis(axis:Int, positive:Bool);
	Zone(x:Float, y:Float, width:Float, height:Float);
}

class InputMap
{
	public var deadzone:Float = 0.35;
	public var enabled:Bool = true;
	public var gamepadFilter:Null<Int> = null;
	public var capturing(default, null):Bool = false;

	public var onAction(default, null) = new Event<String->Bool->Void>();
	public var onActionPrecise(default, null) = new Event<String->Bool->Float->Void>();
	public var repeatDelay:Float = 0.4;
	public var repeatRate:Float = 0.075;
	public var doubleTapWindow:Float = 0.25;
	public var bufferTime:Float = 0.15;
	public var historySize:Int = 16;
	public var onInput(default, null) = new Event<InputBinding->Void>();

	var bindings:Map<String, Array<InputBinding>> = new Map();
	var order:Array<String> = [];
	var down:Map<String, Float> = new Map();
	var now:Map<String, Bool> = new Map();
	var previous:Map<String, Bool> = new Map();
	var captureCallback:Null<InputBinding->Void> = null;
	var captureAllowed:Null<InputBinding->Bool> = null;
	var listening:Bool = false;
	var window:Null<Window> = null;
	var gamepadListeners:Map<Int, Array<Dynamic>> = new Map();
	var activeSince:Map<String, Float> = new Map();
	var activeStamp:Map<String, Float> = new Map();
	var lastRelease:Map<String, Float> = new Map();
	var previousPress:Map<String, Float> = new Map();
	var nextRepeat:Map<String, Float> = new Map();
	var repeatedThisFrame:Map<String, Bool> = new Map();
	var bufferedAt:Map<String, Float> = new Map();
	var history:Array<{action:String, time:Float}> = [];
	var touchZones:Map<Int, Array<String>> = new Map();
	var zoneTouches:Map<String, Int> = new Map();

	public function new(autoListen:Bool = true)
	{
		if (autoListen) listen();
	}

	public function bind(action:String, inputs:Array<InputBinding>):InputMap
	{
		if (!bindings.exists(action)) order.push(action);
		bindings.set(action, inputs.copy());
		return this;
	}

	public function add(action:String, input:InputBinding):InputMap
	{
		if (!bindings.exists(action))
		{
			order.push(action);
			bindings.set(action, []);
		}
		final list = bindings.get(action);
		if (!contains(list, input)) list.push(input);
		return this;
	}

	public function remove(action:String, input:InputBinding):Bool
	{
		final list = bindings.get(action);
		if (list == null) return false;
		for (i in 0...list.length)
		{
			if (Type.enumEq(list[i], input))
			{
				list.splice(i, 1);
				return true;
			}
		}
		return false;
	}

	public function unbind(action:String):Void
	{
		bindings.remove(action);
		order.remove(action);
		now.remove(action);
		previous.remove(action);
	}

	public function get(action:String):Array<InputBinding>
	{
		final list = bindings.get(action);
		return list == null ? [] : list.copy();
	}

	public function actions():Array<String>
	{
		return order.copy();
	}

	public function conflicts(input:InputBinding, ?ignore:String):Array<String>
	{
		return [for (action in order) if (action != ignore && contains(bindings.get(action), input)) action];
	}

	public function pressed(action:String):Bool
	{
		return enabled && compute(action) > 0;
	}

	public function justPressed(action:String):Bool
	{
		return enabled && now.get(action) == true && previous.get(action) != true;
	}

	public function justReleased(action:String):Bool
	{
		return enabled && now.get(action) != true && previous.get(action) == true;
	}

	public function value(action:String):Float
	{
		return enabled ? compute(action) : 0;
	}

	public function axis(negative:String, positive:String):Float
	{
		return value(positive) - value(negative);
	}

	public function capture(callback:InputBinding->Void, ?allowed:InputBinding->Bool):Void
	{
		captureCallback = callback;
		captureAllowed = allowed;
		capturing = true;
	}

	public function cancelCapture():Void
	{
		captureCallback = null;
		captureAllowed = null;
		capturing = false;
	}

	public function update():Void
	{
		final time:Float = haxe.Timer.stamp();
		repeatedThisFrame.clear();
		for (action => due in nextRepeat)
		{
			if (time < due || compute(action) <= 0) continue;
			repeatedThisFrame.set(action, true);
			nextRepeat.set(action, Math.max(due + repeatRate, time - repeatRate));
		}
		for (action in order)
		{
			final state:Bool = compute(action) > 0;
			final was:Bool = now.get(action) == true;
			previous.set(action, was);
			now.set(action, state);
			if (state != was) onAction.dispatch(action, state);
		}
	}

	public function reset():Void
	{
		down.clear();
		now.clear();
		previous.clear();
		activeSince.clear();
		activeStamp.clear();
		touchZones.clear();
		zoneTouches.clear();
		nextRepeat.clear();
		repeatedThisFrame.clear();
		bufferedAt.clear();
	}

	public function heldTime(action:String):Float
	{
		final since:Null<Float> = activeSince.get(action);
		return since == null || !pressed(action) ? 0 : haxe.Timer.stamp() - since;
	}

	public function pressTimestamp(action:String):Float
	{
		final stamp:Null<Float> = activeStamp.get(action);
		return stamp == null ? -1 : stamp;
	}

	public function releaseTime(action:String):Float
	{
		final time:Null<Float> = lastRelease.get(action);
		return time == null ? -1 : haxe.Timer.stamp() - time;
	}

	public function repeated(action:String):Bool
	{
		return enabled && (justPressed(action) || repeatedThisFrame.get(action) == true);
	}

	public function doubleTapped(action:String):Bool
	{
		if (!justPressed(action)) return false;
		final last:Null<Float> = previousPress.get(action);
		final current:Null<Float> = activeSince.get(action);
		return last != null && current != null && current - last <= doubleTapWindow;
	}

	public function buffered(action:String, ?window:Float):Bool
	{
		final time:Null<Float> = bufferedAt.get(action);
		return enabled && time != null && haxe.Timer.stamp() - time <= (window != null ? window : bufferTime);
	}

	public function consume(action:String, ?window:Float):Bool
	{
		if (!buffered(action, window)) return false;
		bufferedAt.remove(action);
		return true;
	}

	public function sequence(actions:Array<String>, window:Float = 0.6, consumeOnMatch:Bool = true):Bool
	{
		if (actions.length == 0 || history.length < actions.length) return false;
		final start:Int = history.length - actions.length;
		for (i in 0...actions.length)
			if (history[start + i].action != actions[i]) return false;
		if (haxe.Timer.stamp() - history[start].time > window) return false;
		if (consumeOnMatch) history.resize(0);
		return true;
	}

	public function chord(actions:Array<String>):Bool
	{
		if (actions.length == 0) return false;
		var anyJust:Bool = false;
		for (action in actions)
		{
			if (!pressed(action)) return false;
			if (justPressed(action)) anyJust = true;
		}
		return anyJust;
	}

	function trackTransitions(input:InputBinding, before:Array<String>, stamp:Float):Void
	{
		final time:Float = haxe.Timer.stamp();
		for (action in order)
		{
			if (!contains(bindings.get(action), input)) continue;
			final was:Bool = before.indexOf(action) >= 0;
			final active:Bool = compute(action) > 0;
			if (active == was) continue;
			if (active)
			{
				if (activeSince.exists(action)) previousPress.set(action, activeSince.get(action));
				activeSince.set(action, time);
				activeStamp.set(action, stamp);
				nextRepeat.set(action, time + repeatDelay);
				bufferedAt.set(action, time);
				history.push({action: action, time: time});
				while (history.length > historySize)
					history.shift();
			}
			else
			{
				lastRelease.set(action, time);
				nextRepeat.remove(action);
			}
			onActionPrecise.dispatch(action, active, stamp);
		}
	}

	static function clockNanoseconds():Float
	{
		return haxe.Timer.stamp() * 1e9;
	}

	public function listen(?target:Window):Void
	{
		if (listening) return;
		final app = Application.current;
		if (app == null) return;
		window = target != null ? target : app.window;
		if (window == null) return;
		listening = true;
		window.onKeyDownPrecise.add(handleKeyDown);
		window.onKeyUpPrecise.add(handleKeyUp);
		window.onFocusOut.add(reset);
		app.onUpdate.add(handleUpdate);
		for (gamepad in Gamepad.devices)
			attachGamepad(gamepad);
		Gamepad.onConnect.add(attachGamepad);
		Touch.onStart.add(handleTouch);
		Touch.onMove.add(handleTouch);
		Touch.onEnd.add(handleTouchEnd);
		Touch.onCancel.add(handleTouchEnd);
	}

	public function stopListening():Void
	{
		if (!listening) return;
		listening = false;
		if (window != null)
		{
			window.onKeyDownPrecise.remove(handleKeyDown);
			window.onKeyUpPrecise.remove(handleKeyUp);
			window.onFocusOut.remove(reset);
		}
		final app = Application.current;
		if (app != null) app.onUpdate.remove(handleUpdate);
		Gamepad.onConnect.remove(attachGamepad);
		Touch.onStart.remove(handleTouch);
		Touch.onMove.remove(handleTouch);
		Touch.onEnd.remove(handleTouchEnd);
		Touch.onCancel.remove(handleTouchEnd);
		for (id => listeners in gamepadListeners)
		{
			final gamepad = Gamepad.devices.get(id);
			if (gamepad == null) continue;
			gamepad.onButtonDownPrecise.remove(listeners[0]);
			gamepad.onButtonUpPrecise.remove(listeners[1]);
			gamepad.onAxisMovePrecise.remove(listeners[2]);
		}
		gamepadListeners.clear();
		reset();
	}

	public function destroy():Void
	{
		stopListening();
		bindings.clear();
		order = [];
		cancelCapture();
	}

	public function serialize():String
	{
		final data:Dynamic = {};
		for (action in order)
			Reflect.setField(data, action, [for (input in bindings.get(action)) bindingToString(input)]);
		return haxe.Json.stringify(data);
	}

	public function load(json:String, replace:Bool = true):Bool
	{
		try
		{
			final data:Dynamic = haxe.Json.parse(json);
			for (action in Reflect.fields(data))
			{
				final values:Array<String> = Reflect.field(data, action);
				final list:Array<InputBinding> = [];
				for (value in values)
				{
					final input = bindingFromString(value);
					if (input != null) list.push(input);
				}
				if (replace) bind(action, list);
				else
					for (input in list)
						add(action, input);
			}
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public static function bindingToString(input:InputBinding):String
	{
		return switch (input)
		{
			case Key(code): 'k:$code';
			case Button(button): 'b:$button';
			case Axis(axis, positive): 'a:$axis' + (positive ? '+' : '-');
			case Zone(x, y, width, height): 'z:$x,$y,$width,$height';
		}
	}

	public static function bindingFromString(value:String):Null<InputBinding>
	{
		if (value == null || value.length < 3 || value.charAt(1) != ':') return null;
		final body:String = value.substr(2);
		return switch (value.charAt(0))
		{
			case 'k': Std.parseInt(body) != null ? Key(Std.parseInt(body)) : null;
			case 'b': Std.parseInt(body) != null ? Button(Std.parseInt(body)) : null;
			case 'a':
				final sign:String = body.charAt(body.length - 1);
				final axis:Null<Int> = Std.parseInt(body.substr(0, body.length - 1));
				axis != null && (sign == '+' || sign == '-') ? Axis(axis, sign == '+') : null;
			case 'z':
				final parts:Array<Float> = [for (part in body.split(',')) Std.parseFloat(part)];
				parts.length == 4 && parts.filter(Math.isNaN).length == 0 ? Zone(parts[0], parts[1], parts[2], parts[3]) : null;
			default: null;
		}
	}

	public static function describe(input:InputBinding):String
	{
		return switch (input)
		{
			case Key(code): 'Key ' + code;
			case Button(button): (button : GamepadButton).toString();
			case Axis(axis, positive): (axis : GamepadAxis).toString() + (positive ? ' +' : ' -');
			case Zone(x, y, width, height): 'Touch ${Math.round(x * 100)}% ${Math.round(y * 100)}%';
		}
	}

	function compute(action:String):Float
	{
		final list = bindings.get(action);
		if (list == null) return 0;
		var best:Float = 0;
		for (input in list)
		{
			final amount:Null<Float> = down.get(bindingToString(input));
			if (amount != null && amount > best) best = amount;
		}
		return best;
	}

	function press(input:InputBinding, amount:Float, ?timestamp:Float):Void
	{
		final key:String = bindingToString(input);
		final wasDown:Bool = down.exists(key);
		final before:Array<String> = [for (action in order) if (enabled && contains(bindings.get(action), input) && compute(action) > 0) action];
		if (amount > 0) down.set(key, amount);
		else down.remove(key);
		if (enabled) trackTransitions(input, before, timestamp != null && timestamp > 0 ? timestamp : clockNanoseconds());
		if (amount > 0 && !wasDown)
		{
			onInput.dispatch(input);
			if (captureCallback != null && (captureAllowed == null || captureAllowed(input)))
			{
				final callback = captureCallback;
				cancelCapture();
				down.remove(key);
				callback(input);
			}
		}
	}

	function handleKeyDown(code:KeyCode, modifier:KeyModifier, timestamp:haxe.Int64):Void
	{
		press(Key(code), 1, toNanoseconds(timestamp));
	}

	function handleKeyUp(code:KeyCode, modifier:KeyModifier, timestamp:haxe.Int64):Void
	{
		press(Key(code), 0, toNanoseconds(timestamp));
	}

	static function toNanoseconds(value:haxe.Int64):Float
	{
		final high:Float = value.high;
		final low:Float = value.low;
		return high * 4294967296.0 + (low < 0 ? low + 4294967296.0 : low);
	}

	function handleUpdate(_:Float):Void
	{
		update();
	}

	function attachGamepad(gamepad:Gamepad):Void
	{
		if (gamepad == null || gamepadListeners.exists(gamepad.id)) return;
		final id:Int = gamepad.id;
		final onDown = (button:GamepadButton, timestamp:haxe.Int64) -> if (accepts(id)) press(Button(button), 1, toNanoseconds(timestamp));
		final onUp = (button:GamepadButton, timestamp:haxe.Int64) -> if (accepts(id)) press(Button(button), 0, toNanoseconds(timestamp));
		final onAxis = (axis:GamepadAxis, value:Float, timestamp:haxe.Int64) ->
		{
			if (!accepts(id)) return;
			final stamp:Float = toNanoseconds(timestamp);
			final strength:Float = Math.abs(value) < deadzone ? 0 : (Math.abs(value) - deadzone) / (1 - deadzone);
			press(Axis(axis, true), value > 0 ? strength : 0, stamp);
			press(Axis(axis, false), value < 0 ? strength : 0, stamp);
		};
		gamepad.onButtonDownPrecise.add(onDown);
		gamepad.onButtonUpPrecise.add(onUp);
		gamepad.onAxisMovePrecise.add(onAxis);
		gamepad.onDisconnect.add(() -> gamepadListeners.remove(id));
		gamepadListeners.set(id, [onDown, onUp, onAxis]);
	}

	function handleTouch(touch:Touch):Void
	{
		final inside:Array<String> = [];
		final zones:Array<InputBinding> = [];
		for (action in order)
			for (input in bindings.get(action))
				switch (input)
				{
					case Zone(x, y, width, height) if (touch.x >= x && touch.x <= x + width && touch.y >= y && touch.y <= y + height):
						final key:String = bindingToString(input);
						if (inside.indexOf(key) < 0)
						{
							inside.push(key);
							zones.push(input);
						}
					default:
				}
		final previousZones:Array<String> = touchZones.exists(touch.id) ? touchZones.get(touch.id) : [];
		for (key in previousZones)
		{
			if (inside.indexOf(key) >= 0) continue;
			final count:Int = (zoneTouches.exists(key) ? zoneTouches.get(key) : 1) - 1;
			if (count <= 0)
			{
				zoneTouches.remove(key);
				final input:Null<InputBinding> = bindingFromString(key);
				if (input != null) press(input, 0);
			}
			else
				zoneTouches.set(key, count);
		}
		for (i in 0...inside.length)
		{
			final key:String = inside[i];
			if (previousZones.indexOf(key) >= 0) continue;
			final count:Int = (zoneTouches.exists(key) ? zoneTouches.get(key) : 0) + 1;
			zoneTouches.set(key, count);
			if (count == 1) press(zones[i], 1);
		}
		touchZones.set(touch.id, inside);
	}

	function handleTouchEnd(touch:Touch):Void
	{
		final previousZones:Null<Array<String>> = touchZones.get(touch.id);
		touchZones.remove(touch.id);
		if (previousZones == null) return;
		for (key in previousZones)
		{
			final count:Int = (zoneTouches.exists(key) ? zoneTouches.get(key) : 1) - 1;
			if (count > 0)
			{
				zoneTouches.set(key, count);
				continue;
			}
			zoneTouches.remove(key);
			final input:Null<InputBinding> = bindingFromString(key);
			if (input != null) press(input, 0);
		}
	}

	inline function accepts(id:Int):Bool
	{
		return gamepadFilter == null || gamepadFilter == id;
	}

	static function contains(list:Array<InputBinding>, input:InputBinding):Bool
	{
		if (list == null) return false;
		for (item in list)
			if (Type.enumEq(item, input)) return true;
		return false;
	}
}
