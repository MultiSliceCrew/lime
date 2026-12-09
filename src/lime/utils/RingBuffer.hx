package lime.utils;

class RingBuffer<T>
{
	public var capacity(default, null):Int;
	public var length(default, null):Int = 0;
	public var isFull(get, never):Bool;
	public var isEmpty(get, never):Bool;

	var items:Array<Null<T>>;
	var head:Int = 0;

	public function new(capacity:Int)
	{
		if (capacity < 1) capacity = 1;
		this.capacity = capacity;
		items = [for (_ in 0...capacity) null];
	}

	public function push(value:T):Null<T>
	{
		var index = (head + length) % capacity;
		var dropped:Null<T> = null;
		if (length == capacity)
		{
			dropped = items[head];
			items[head] = value;
			head = (head + 1) % capacity;
		}
		else
		{
			items[index] = value;
			length++;
		}
		return dropped;
	}

	public function shift():Null<T>
	{
		if (length == 0) return null;
		var value = items[head];
		items[head] = null;
		head = (head + 1) % capacity;
		length--;
		return value;
	}

	public function pop():Null<T>
	{
		if (length == 0) return null;
		var index = (head + length - 1) % capacity;
		var value = items[index];
		items[index] = null;
		length--;
		return value;
	}

	public function get(index:Int):Null<T>
	{
		if (index < 0) index += length;
		if (index < 0 || index >= length) return null;
		return items[(head + index) % capacity];
	}

	public function set(index:Int, value:T):Void
	{
		if (index < 0) index += length;
		if (index < 0 || index >= length) return;
		items[(head + index) % capacity] = value;
	}

	public inline function first():Null<T>
	{
		return get(0);
	}

	public inline function last():Null<T>
	{
		return get(length - 1);
	}

	public function clear():Void
	{
		for (i in 0...capacity)
			items[i] = null;
		head = 0;
		length = 0;
	}

	public function resize(newCapacity:Int):Void
	{
		if (newCapacity < 1) newCapacity = 1;
		var values = toArray();
		if (values.length > newCapacity) values = values.slice(values.length - newCapacity);
		capacity = newCapacity;
		items = [for (_ in 0...capacity) null];
		head = 0;
		length = 0;
		for (value in values)
			push(value);
	}

	public function toArray():Array<T>
	{
		return [for (i in 0...length) items[(head + i) % capacity]];
	}

	public function iterator():Iterator<T>
	{
		var i = 0;
		return {
			hasNext: () -> i < length,
			next: () -> items[(head + i++) % capacity]
		};
	}

	function get_isFull():Bool
	{
		return length == capacity;
	}

	function get_isEmpty():Bool
	{
		return length == 0;
	}
}

class FloatRingBuffer extends RingBuffer<Float>
{
	public function sum():Float
	{
		var total = 0.0;
		for (value in this)
			total += value;
		return total;
	}

	public function average():Float
	{
		return length == 0 ? 0 : sum() / length;
	}

	public function min():Float
	{
		var result = Math.POSITIVE_INFINITY;
		for (value in this)
			if (value < result) result = value;
		return length == 0 ? 0 : result;
	}

	public function max():Float
	{
		var result = Math.NEGATIVE_INFINITY;
		for (value in this)
			if (value > result) result = value;
		return length == 0 ? 0 : result;
	}

	public function percentile(p:Float):Float
	{
		if (length == 0) return 0;
		var sorted = toArray();
		sorted.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		var rank = Math.max(0, Math.min(1, p)) * (sorted.length - 1);
		var low = Math.floor(rank);
		var high = Math.ceil(rank);
		return sorted[low] + (sorted[high] - sorted[low]) * (rank - low);
	}

	public function standardDeviation():Float
	{
		if (length < 2) return 0;
		var mean = average();
		var total = 0.0;
		for (value in this)
			total += (value - mean) * (value - mean);
		return Math.sqrt(total / length);
	}
}
