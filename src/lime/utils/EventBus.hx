package lime.utils;

private typedef EventBusListener =
{
	var callback:Dynamic->Void;
	var priority:Int;
	var once:Bool;
	var owner:Dynamic;
}

class EventBus
{
	public static var global(get, null):EventBus;

	static function get_global():EventBus
	{
		if (global == null) global = new EventBus();
		return global;
	}

	public var enabled:Bool = true;

	var listeners:Map<String, Array<EventBusListener>> = new Map();
	var sticky:Map<String, Dynamic> = new Map();
	var dispatching:Int = 0;
	var pendingRemoval:Bool = false;

	public function new() {}

	public function on(event:String, callback:Dynamic->Void, priority:Int = 0, ?owner:Dynamic):Void
	{
		add(event, callback, priority, false, owner);
	}

	public function once(event:String, callback:Dynamic->Void, priority:Int = 0, ?owner:Dynamic):Void
	{
		add(event, callback, priority, true, owner);
	}

	public function off(event:String, ?callback:Dynamic->Void):Void
	{
		var list = listeners.get(event);
		if (list == null) return;
		if (callback == null)
		{
			for (listener in list)
				listener.callback = null;
		}
		else
		{
			for (listener in list)
				if (Reflect.compareMethods(listener.callback, callback)) listener.callback = null;
		}
		cleanup();
	}

	public function offOwner(owner:Dynamic):Void
	{
		for (list in listeners)
			for (listener in list)
				if (listener.owner == owner) listener.callback = null;
		cleanup();
	}

	public function emit(event:String, ?data:Dynamic):Int
	{
		if (!enabled) return 0;
		var list = listeners.get(event);
		var called = 0;
		if (list != null)
		{
			dispatching++;
			for (listener in list.copy())
			{
				var callback = listener.callback;
				if (callback == null) continue;
				if (listener.once) listener.callback = null;
				callback(data);
				called++;
			}
			dispatching--;
			cleanup();
		}
		var wildcard = listeners.get("*");
		if (wildcard != null && event != "*")
		{
			dispatching++;
			for (listener in wildcard.copy())
			{
				var callback = listener.callback;
				if (callback == null) continue;
				if (listener.once) listener.callback = null;
				callback({event: event, data: data});
				called++;
			}
			dispatching--;
			cleanup();
		}
		return called;
	}

	public function emitSticky(event:String, ?data:Dynamic):Int
	{
		sticky.set(event, data);
		return emit(event, data);
	}

	public function clearSticky(?event:String):Void
	{
		if (event == null) sticky.clear();
		else sticky.remove(event);
	}

	public function has(event:String):Bool
	{
		var list = listeners.get(event);
		if (list == null) return false;
		for (listener in list)
			if (listener.callback != null) return true;
		return false;
	}

	public function count(event:String):Int
	{
		var list = listeners.get(event);
		if (list == null) return 0;
		var total = 0;
		for (listener in list)
			if (listener.callback != null) total++;
		return total;
	}

	public function events():Array<String>
	{
		return [for (event in listeners.keys()) if (has(event)) event];
	}

	public function clear():Void
	{
		for (list in listeners)
			for (listener in list)
				listener.callback = null;
		listeners = new Map();
		sticky.clear();
	}

	function add(event:String, callback:Dynamic->Void, priority:Int, once:Bool, owner:Dynamic):Void
	{
		if (callback == null) return;
		if (sticky.exists(event))
		{
			callback(sticky.get(event));
			if (once) return;
		}
		var list = listeners.get(event);
		if (list == null)
		{
			list = [];
			listeners.set(event, list);
		}
		var listener:EventBusListener = {callback: callback, priority: priority, once: once, owner: owner};
		var index = list.length;
		for (i in 0...list.length)
		{
			if (list[i].priority < priority)
			{
				index = i;
				break;
			}
		}
		list.insert(index, listener);
	}

	function cleanup():Void
	{
		if (dispatching > 0) return;
		for (event in [for (key in listeners.keys()) key])
		{
			var list = listeners.get(event).filter(listener -> listener.callback != null);
			if (list.length == 0) listeners.remove(event);
			else listeners.set(event, list);
		}
	}
}
