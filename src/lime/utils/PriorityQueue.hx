package lime.utils;

class PriorityQueue<T>
{
	public var length(get, never):Int;
	public var isEmpty(get, never):Bool;

	var heap:Array<T> = [];
	var priorities:Array<Float> = [];
	var order:Array<Int> = [];
	var counter:Int = 0;
	var maxFirst:Bool;

	public function new(maxFirst:Bool = false)
	{
		this.maxFirst = maxFirst;
	}

	public function push(value:T, priority:Float):Void
	{
		heap.push(value);
		priorities.push(priority);
		order.push(counter++);
		siftUp(heap.length - 1);
	}

	public function pop():Null<T>
	{
		if (heap.length == 0) return null;
		var top = heap[0];
		var last = heap.length - 1;
		if (last > 0)
		{
			heap[0] = heap[last];
			priorities[0] = priorities[last];
			order[0] = order[last];
		}
		heap.pop();
		priorities.pop();
		order.pop();
		if (heap.length > 0) siftDown(0);
		return top;
	}

	public function peek():Null<T>
	{
		return heap.length == 0 ? null : heap[0];
	}

	public function peekPriority():Float
	{
		return priorities.length == 0 ? Math.NaN : priorities[0];
	}

	public function contains(value:T):Bool
	{
		return heap.indexOf(value) >= 0;
	}

	public function remove(value:T):Bool
	{
		var index = heap.indexOf(value);
		if (index < 0) return false;
		var last = heap.length - 1;
		if (index != last)
		{
			swap(index, last);
		}
		heap.pop();
		priorities.pop();
		order.pop();
		if (index < heap.length)
		{
			siftDown(index);
			siftUp(index);
		}
		return true;
	}

	public function update(value:T, priority:Float):Bool
	{
		var index = heap.indexOf(value);
		if (index < 0) return false;
		priorities[index] = priority;
		siftDown(index);
		siftUp(index);
		return true;
	}

	public function clear():Void
	{
		heap.resize(0);
		priorities.resize(0);
		order.resize(0);
		counter = 0;
	}

	public function drain():Array<T>
	{
		var result:Array<T> = [];
		while (heap.length > 0)
			result.push(pop());
		return result;
	}

	public function toArray():Array<T>
	{
		return heap.copy();
	}

	public function iterator():Iterator<T>
	{
		return heap.copy().iterator();
	}

	inline function get_length():Int
	{
		return heap.length;
	}

	inline function get_isEmpty():Bool
	{
		return heap.length == 0;
	}

	inline function before(a:Int, b:Int):Bool
	{
		var pa = priorities[a];
		var pb = priorities[b];
		if (pa == pb) return order[a] < order[b];
		return maxFirst ? pa > pb : pa < pb;
	}

	function siftUp(index:Int):Void
	{
		while (index > 0)
		{
			var parent = (index - 1) >> 1;
			if (!before(index, parent)) break;
			swap(index, parent);
			index = parent;
		}
	}

	function siftDown(index:Int):Void
	{
		var size = heap.length;
		while (true)
		{
			var left = index * 2 + 1;
			var right = left + 1;
			var best = index;
			if (left < size && before(left, best)) best = left;
			if (right < size && before(right, best)) best = right;
			if (best == index) break;
			swap(index, best);
			index = best;
		}
	}

	inline function swap(a:Int, b:Int):Void
	{
		var value = heap[a];
		heap[a] = heap[b];
		heap[b] = value;
		var priority = priorities[a];
		priorities[a] = priorities[b];
		priorities[b] = priority;
		var position = order[a];
		order[a] = order[b];
		order[b] = position;
	}
}
