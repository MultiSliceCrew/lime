package lime.utils;

import haxe.Constraints.IMap;

@:allow(lime.utils.LRUCache)
private class LRUNode<V>
{
	var key:String;
	var value:V;
	var cost:Float;
	var previous:Null<LRUNode<V>> = null;
	var next:Null<LRUNode<V>> = null;

	function new(key:String, value:V, cost:Float)
	{
		this.key = key;
		this.value = value;
		this.cost = cost;
	}
}

class LRUCache<V> implements IMap<String, V>
{
	public var maxCost:Float;
	public var maxEntries:Int;
	public var costOf:Null<V->Float>;
	public var length(default, null):Int = 0;
	public var totalCost(default, null):Float = 0;
	public var hits(default, null):Int = 0;
	public var misses(default, null):Int = 0;
	public var evictions(default, null):Int = 0;
	public var onEvict:Null<String->V->Void> = null;
	public var hitRate(get, never):Float;

	var nodes:Map<String, LRUNode<V>> = new Map();
	var head:Null<LRUNode<V>> = null;
	var tail:Null<LRUNode<V>> = null;
	var pinned:Map<String, Bool> = new Map();

	public function new(maxCost:Float = 0, maxEntries:Int = 0, ?costOf:V->Float)
	{
		this.maxCost = maxCost;
		this.maxEntries = maxEntries;
		this.costOf = costOf;
	}

	public function get(key:String):Null<V>
	{
		var node = nodes.get(key);
		if (node == null)
		{
			misses++;
			return null;
		}
		hits++;
		moveToFront(node);
		return node.value;
	}

	public function peek(key:String):Null<V>
	{
		var node = nodes.get(key);
		return node == null ? null : node.value;
	}

	public function set(key:String, value:V):Void
	{
		var cost:Float = costOf != null ? costOf(value) : 1;
		var node = nodes.get(key);
		if (node != null)
		{
			totalCost += cost - node.cost;
			node.value = value;
			node.cost = cost;
			moveToFront(node);
		}
		else
		{
			node = new LRUNode<V>(key, value, cost);
			nodes.set(key, node);
			length++;
			totalCost += cost;
			linkFront(node);
		}
		trim();
	}

	public function exists(key:String):Bool
	{
		return nodes.exists(key);
	}

	public function remove(key:String):Bool
	{
		var node = nodes.get(key);
		if (node == null) return false;
		unlink(node);
		nodes.remove(key);
		pinned.remove(key);
		length--;
		totalCost -= node.cost;
		return true;
	}

	public function pin(key:String, value:Bool = true):Void
	{
		if (value) pinned.set(key, true);
		else
		{
			pinned.remove(key);
			trim();
		}
	}

	public function isPinned(key:String):Bool
	{
		return pinned.exists(key);
	}

	public function trim(?targetCost:Float, ?targetEntries:Int):Int
	{
		var costLimit:Float = targetCost ?? maxCost;
		var entryLimit:Int = targetEntries ?? maxEntries;
		var removed:Int = 0;
		var node = tail;
		while (node != null && ((costLimit > 0 && totalCost > costLimit) || (entryLimit > 0 && length > entryLimit)))
		{
			var previous = node.previous;
			if (!pinned.exists(node.key))
			{
				remove(node.key);
				evictions++;
				removed++;
				if (onEvict != null) onEvict(node.key, node.value);
			}
			node = previous;
		}
		return removed;
	}

	public function keys():Iterator<String>
	{
		var list:Array<String> = [];
		var node = head;
		while (node != null)
		{
			list.push(node.key);
			node = node.next;
		}
		return list.iterator();
	}

	public function iterator():Iterator<V>
	{
		var list:Array<V> = [];
		var node = head;
		while (node != null)
		{
			list.push(node.value);
			node = node.next;
		}
		return list.iterator();
	}

	public function keyValueIterator():KeyValueIterator<String, V>
	{
		var list:Array<{key:String, value:V}> = [];
		var node = head;
		while (node != null)
		{
			list.push({key: node.key, value: node.value});
			node = node.next;
		}
		return list.iterator();
	}

	public function copy():IMap<String, V>
	{
		var result = new LRUCache<V>(maxCost, maxEntries, costOf);
		var node = tail;
		while (node != null)
		{
			result.set(node.key, node.value);
			node = node.previous;
		}
		return result;
	}

	public function clear():Void
	{
		nodes.clear();
		pinned.clear();
		head = null;
		tail = null;
		length = 0;
		totalCost = 0;
	}

	public function resetStats():Void
	{
		hits = 0;
		misses = 0;
		evictions = 0;
	}

	public function toString():String
	{
		return 'LRUCache(entries: $length, cost: $totalCost, hit rate: ${Math.round(hitRate * 100)}%)';
	}

	function get_hitRate():Float
	{
		var total:Int = hits + misses;
		return total == 0 ? 0 : hits / total;
	}

	function linkFront(node:LRUNode<V>):Void
	{
		node.previous = null;
		node.next = head;
		if (head != null) head.previous = node;
		head = node;
		if (tail == null) tail = node;
	}

	function unlink(node:LRUNode<V>):Void
	{
		if (node.previous != null) node.previous.next = node.next;
		else
			head = node.next;
		if (node.next != null) node.next.previous = node.previous;
		else
			tail = node.previous;
		node.previous = null;
		node.next = null;
	}

	function moveToFront(node:LRUNode<V>):Void
	{
		if (head == node) return;
		unlink(node);
		linkFront(node);
	}
}
