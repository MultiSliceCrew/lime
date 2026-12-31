package lime.graphics;

import lime.utils.Int32Array;

class ImageHistogram
{
	public final red:Array<Int>;
	public final green:Array<Int>;
	public final blue:Array<Int>;
	public final alpha:Array<Int>;
	public final pixels:Int;

	@:allow(lime.graphics.Image)
	private function new(counts:Int32Array, pixels:Int)
	{
		red = [for (i in 0...256) counts[i]];
		green = [for (i in 0...256) counts[256 + i]];
		blue = [for (i in 0...256) counts[512 + i]];
		alpha = [for (i in 0...256) counts[768 + i]];
		this.pixels = pixels;
	}

	public static function mean(channel:Array<Int>):Float
	{
		var total:Float = 0;
		var count:Float = 0;
		for (value => amount in channel)
		{
			total += value * (amount : Float);
			count += amount;
		}
		return count == 0 ? 0 : total / count;
	}

	public static function percentile(channel:Array<Int>, part:Float):Int
	{
		var count:Float = 0;
		for (amount in channel)
			count += amount;
		var left:Float = count * part;
		for (value => amount in channel)
		{
			left -= amount;
			if (left <= 0 && amount > 0) return value;
		}
		return 255;
	}
}
