package lime.ui;

import lime.app.Application;
import lime.app.Event;

enum InputBinding
{
	Key(code:Int);
	Button(button:Int);
	Axis(axis:Int, positive:Bool);
}

class InputMap
{
	public var deadzone:Float = 0.35;
	public var enabled:Bool = true;
	public var gamepadFilter:Null<Int> = null;
	public var capturing(default, null):Bool = false;

	public var onAction(default, null) = new Event<String->Bool->Void>();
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
	}

	public function listen(?target:Window):Void
	{
		if (listening) return;
		final app = Application.current;
		if (app == null) return;
		window = target != null ? target : app.window;
		if (window == null) return;
		listening = true;
		window.onKeyDown.add(handleKeyDown);
		window.onKeyUp.add(handleKeyUp);
		window.onFocusOut.add(reset);
		app.onUpdate.add(handleUpdate);
		for (gamepad in Gamepad.devices)
			attachGamepad(gamepad);
		Gamepad.onConnect.add(attachGamepad);
	}

	public function stopListening():Void
	{
		if (!listening) return;
		listening = false;
		if (window != null)
		{
			window.onKeyDown.remove(handleKeyDown);
			window.onKeyUp.remove(handleKeyUp);
			window.onFocusOut.remove(reset);
		}
		final app = Application.current;
		if (app != null) app.onUpdate.remove(handleUpdate);
		Gamepad.onConnect.remove(attachGamepad);
		for (id => listeners in gamepadListeners)
		{
			final gamepad = Gamepad.devices.get(id);
			if (gamepad == null) continue;
			gamepad.onButtonDown.remove(listeners[0]);
			gamepad.onButtonUp.remove(listeners[1]);
			gamepad.onAxisMove.remove(listeners[2]);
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

	function press(input:InputBinding, amount:Float):Void
	{
		final key:String = bindingToString(input);
		final wasDown:Bool = down.exists(key);
		if (amount > 0) down.set(key, amount);
		else down.remove(key);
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

	function handleKeyDown(code:KeyCode, modifier:KeyModifier):Void
	{
		press(Key(code), 1);
	}

	function handleKeyUp(code:KeyCode, modifier:KeyModifier):Void
	{
		press(Key(code), 0);
	}

	function handleUpdate(_:Float):Void
	{
		update();
	}

	function attachGamepad(gamepad:Gamepad):Void
	{
		if (gamepad == null || gamepadListeners.exists(gamepad.id)) return;
		final id:Int = gamepad.id;
		final onDown = (button:GamepadButton) -> if (accepts(id)) press(Button(button), 1);
		final onUp = (button:GamepadButton) -> if (accepts(id)) press(Button(button), 0);
		final onAxis = (axis:GamepadAxis, value:Float) ->
		{
			if (!accepts(id)) return;
			final strength:Float = Math.abs(value) < deadzone ? 0 : (Math.abs(value) - deadzone) / (1 - deadzone);
			press(Axis(axis, true), value > 0 ? strength : 0);
			press(Axis(axis, false), value < 0 ? strength : 0);
		};
		gamepad.onButtonDown.add(onDown);
		gamepad.onButtonUp.add(onUp);
		gamepad.onAxisMove.add(onAxis);
		gamepad.onDisconnect.add(() -> gamepadListeners.remove(id));
		gamepadListeners.set(id, [onDown, onUp, onAxis]);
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
