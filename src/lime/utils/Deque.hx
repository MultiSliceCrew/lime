package lime.utils;

class Deque<T>
{
	public var length(default, null):Int = 0;

	var items:Array<Null<T>>;
	var head:Int = 0;

	public function new(capacity:Int = 16)
	{
		items = [];
		items.resize(capacity < 4 ? 4 : capacity);
	}

	public function pushBack(value:T):Void
	{
		grow();
		items[(head + length) % items.length] = value;
		length++;
	}

	public function pushFront(value:T):Void
	{
		grow();
		head = (head - 1 + items.length) % items.length;
		items[head] = value;
		length++;
	}

	public function popFront():Null<T>
	{
		if (length == 0) return null;
		var value = items[head];
		items[head] = null;
		head = (head + 1) % items.length;
		length--;
		return value;
	}

	public function popBack():Null<T>
	{
		if (length == 0) return null;
		var index = (head + length - 1) % items.length;
		var value = items[index];
		items[index] = null;
		length--;
		return value;
	}

	public function peekFront():Null<T>
	{
		return length == 0 ? null : items[head];
	}

	public function peekBack():Null<T>
	{
		return length == 0 ? null : items[(head + length - 1) % items.length];
	}

	public function get(index:Int):Null<T>
	{
		if (index < 0 || index >= length) return null;
		return items[(head + index) % items.length];
	}

	public function clear():Void
	{
		for (i in 0...items.length)
			items[i] = null;
		head = 0;
		length = 0;
	}

	public function iterator():Iterator<T>
	{
		var index = 0;
		return {
			hasNext: () -> index < length,
			next: () -> items[(head + index++) % items.length]
		};
	}

	public function toArray():Array<T>
	{
		return [for (value in this) value];
	}

	function grow():Void
	{
		if (length < items.length) return;
		var next:Array<Null<T>> = [];
		next.resize(items.length * 2);
		for (i in 0...length)
			next[i] = items[(head + i) % items.length];
		items = next;
		head = 0;
	}
}
