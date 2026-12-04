package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class GainProcessor extends BridgeFilterProcessor
{
	public var gain:Float;
	public var muted:Bool = false;
	public var smoothing:Float;

	@:noCompletion private var __current:Float;

	public function new(gain:Float = 1, smoothing:Float = 0.005):Void
	{
		super();

		this.gain = gain;
		this.smoothing = smoothing;

		__current = gain;
	}

	public function setDecibels(value:Float):Void
	{
		gain = Math.pow(10, value / 20);
	}

	public function getDecibels():Float
	{
		return gain <= 0 ? Math.NEGATIVE_INFINITY : 20 * Math.log(gain) / Math.log(10);
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final target:Float = muted ? 0 : gain;
		final step:Float = smoothing <= 0 ? 1 : Math.min(1, 1 / (smoothing * sampleRate));

		for (frame in 0...frameCount)
		{
			__current += (target - __current) * step;

			final offset:Int = frame * channels;

			for (channel in 0...channels)
			{
				frames[offset + channel] = frames[offset + channel] * __current;
			}
		}
	}
}
