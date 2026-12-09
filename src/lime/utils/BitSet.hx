package lime.utils;

class BitSet
{
	public var size(default, null):Int;

	var words:Array<Int>;

	public function new(size:Int = 32)
	{
		this.size = size < 0 ? 0 : size;
		words = [for (_ in 0...wordCount(this.size)) 0];
	}

	public static function fromArray(indices:Array<Int>):BitSet
	{
		var max = -1;
		for (index in indices)
			if (index > max) max = index;
		var set = new BitSet(max + 1);
		for (index in indices)
			set.set(index);
		return set;
	}

	static inline function wordCount(bits:Int):Int
	{
		return (bits + 31) >>> 5;
	}

	function ensure(index:Int):Void
	{
		if (index < size) return;
		size = index + 1;
		while (words.length < wordCount(size))
			words.push(0);
	}

	public function get(index:Int):Bool
	{
		if (index < 0 || index >= size) return false;
		return (words[index >>> 5] & (1 << (index & 31))) != 0;
	}

	public function set(index:Int, value:Bool = true):BitSet
	{
		if (index < 0) return this;
		if (!value)
		{
			if (index < size) words[index >>> 5] &= ~(1 << (index & 31));
			return this;
		}
		ensure(index);
		words[index >>> 5] |= 1 << (index & 31);
		return this;
	}

	public inline function clear(index:Int):BitSet
	{
		return set(index, false);
	}

	public function toggle(index:Int):Bool
	{
		var value = !get(index);
		set(index, value);
		return value;
	}

	public function setRange(from:Int, to:Int, value:Bool = true):BitSet
	{
		for (index in from...to)
			set(index, value);
		return this;
	}

	public function clearAll():BitSet
	{
		for (i in 0...words.length)
			words[i] = 0;
		return this;
	}

	public function count():Int
	{
		var total = 0;
		for (word in words)
		{
			var v = word;
			v = v - ((v >>> 1) & 0x55555555);
			v = (v & 0x33333333) + ((v >>> 2) & 0x33333333);
			total += (((v + (v >>> 4)) & 0x0F0F0F0F) * 0x01010101) >>> 24;
		}
		return total;
	}

	public function isEmpty():Bool
	{
		for (word in words)
			if (word != 0) return false;
		return true;
	}

	public function nextSet(from:Int = 0):Int
	{
		var index = from < 0 ? 0 : from;
		while (index < size)
		{
			var word = words[index >>> 5] >>> (index & 31);
			if (word == 0)
			{
				index = ((index >>> 5) + 1) << 5;
				continue;
			}
			while ((word & 1) == 0)
			{
				word >>>= 1;
				index++;
			}
			return index < size ? index : -1;
		}
		return -1;
	}

	public function nextClear(from:Int = 0):Int
	{
		var index = from < 0 ? 0 : from;
		while (index < size && get(index))
			index++;
		return index;
	}

	public function union(other:BitSet):BitSet
	{
		if (other.size > size) ensure(other.size - 1);
		for (i in 0...other.words.length)
			words[i] |= other.words[i];
		return this;
	}

	public function intersect(other:BitSet):BitSet
	{
		for (i in 0...words.length)
			words[i] &= i < other.words.length ? other.words[i] : 0;
		return this;
	}

	public function subtract(other:BitSet):BitSet
	{
		for (i in 0...words.length)
			if (i < other.words.length) words[i] &= ~other.words[i];
		return this;
	}

	public function intersects(other:BitSet):Bool
	{
		var count = words.length < other.words.length ? words.length : other.words.length;
		for (i in 0...count)
			if ((words[i] & other.words[i]) != 0) return true;
		return false;
	}

	public function equals(other:BitSet):Bool
	{
		var count = words.length > other.words.length ? words.length : other.words.length;
		for (i in 0...count)
		{
			var a = i < words.length ? words[i] : 0;
			var b = i < other.words.length ? other.words[i] : 0;
			if (a != b) return false;
		}
		return true;
	}

	public function copy():BitSet
	{
		var result = new BitSet(size);
		for (i in 0...words.length)
			result.words[i] = words[i];
		return result;
	}

	public function toArray():Array<Int>
	{
		var result:Array<Int> = [];
		var index = nextSet(0);
		while (index >= 0)
		{
			result.push(index);
			index = nextSet(index + 1);
		}
		return result;
	}

	public function iterator():Iterator<Int>
	{
		return toArray().iterator();
	}

	public function toString():String
	{
		return '{' + toArray().join(', ') + '}';
	}
}
