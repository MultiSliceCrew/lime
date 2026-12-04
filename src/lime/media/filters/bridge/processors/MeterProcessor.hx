package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class MeterProcessor extends BridgeFilterProcessor
{
	public var decay:Float;
	public var peak(default, null):Float = 0;
	public var rms(default, null):Float = 0;
	public var peakLeft(default, null):Float = 0;
	public var peakRight(default, null):Float = 0;
	public var clipped(default, null):Bool = false;
	public var framesProcessed(default, null):Float = 0;

	public function new(decay:Float = 0.9):Void
	{
		super();

		this.decay = decay;
	}

	public function getPeakDecibels():Float
	{
		return __toDecibels(peak);
	}

	public function getRmsDecibels():Float
	{
		return __toDecibels(rms);
	}

	public function resetClip():Void
	{
		clipped = false;
	}

	public function reset():Void
	{
		peak = rms = peakLeft = peakRight = 0;
		clipped = false;
		framesProcessed = 0;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		if (frameCount <= 0 || channels <= 0)
		{
			return;
		}

		var blockPeak:Float = 0;
		var left:Float = 0;
		var right:Float = 0;
		var sum:Float = 0;
		var clip:Bool = false;

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;

			for (channel in 0...channels)
			{
				final value:Float = Math.abs(frames[offset + channel]);

				sum += value * value;

				if (value > blockPeak)
				{
					blockPeak = value;
				}

				if (value >= 1)
				{
					clip = true;
				}

				if (channel == 0 && value > left)
				{
					left = value;
				}
				else if (channel == 1 && value > right)
				{
					right = value;
				}
			}
		}

		if (channels == 1)
		{
			right = left;
		}

		final keep:Float = Math.max(0, Math.min(1, decay));

		peak = Math.max(blockPeak, peak * keep);
		peakLeft = Math.max(left, peakLeft * keep);
		peakRight = Math.max(right, peakRight * keep);
		rms = Math.sqrt(sum / (frameCount * channels));
		framesProcessed += frameCount;

		if (clip)
		{
			clipped = true;
		}
	}

	@:noCompletion private static function __toDecibels(value:Float):Float
	{
		return value <= 0 ? Math.NEGATIVE_INFINITY : 20 * Math.log(value) / Math.log(10);
	}
}
