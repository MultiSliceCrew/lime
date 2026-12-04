package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class LimiterProcessor extends BridgeFilterProcessor
{
	public var ceiling:Float;
	public var release:Float;
	public var limiting(default, null):Bool = false;

	@:noCompletion private var __gain:Float = 1;

	public function new(ceiling:Float = -1, release:Float = 0.05):Void
	{
		super();

		this.ceiling = ceiling;
		this.release = release;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final limit:Float = Math.pow(10, Math.min(0, ceiling) / 20);
		final releaseCoef:Float = release <= 0 ? 0 : Math.exp(-1 / (release * sampleRate));
		var active:Bool = false;

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;
			var peak:Float = 0;

			for (channel in 0...channels)
			{
				final value:Float = Math.abs(frames[offset + channel]);
				if (value > peak) peak = value;
			}

			final target:Float = peak * __gain > limit && peak > 0 ? limit / peak : 1;

			if (target < __gain)
			{
				__gain = target;
				active = true;
			}
			else
			{
				__gain = target + releaseCoef * (__gain - target);
			}

			for (channel in 0...channels)
			{
				var value:Float = frames[offset + channel] * __gain;
				if (value > limit) value = limit;
				else if (value < -limit) value = -limit;
				frames[offset + channel] = value;
			}
		}

		limiting = active;
	}
}
