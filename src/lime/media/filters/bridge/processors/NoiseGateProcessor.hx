package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class NoiseGateProcessor extends BridgeFilterProcessor
{
	public var threshold:Float;
	public var attack:Float;
	public var release:Float;
	public var hold:Float;
	public var open(default, null):Bool = false;

	@:noCompletion private var __gain:Float = 0;
	@:noCompletion private var __holdLeft:Float = 0;

	public function new(threshold:Float = -45, attack:Float = 0.002, release:Float = 0.08, hold:Float = 0.03):Void
	{
		super();

		this.threshold = threshold;
		this.attack = attack;
		this.release = release;
		this.hold = hold;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final limit:Float = Math.pow(10, threshold / 20);
		final attackStep:Float = attack <= 0 ? 1 : 1 / (attack * sampleRate);
		final releaseStep:Float = release <= 0 ? 1 : 1 / (release * sampleRate);
		final frameTime:Float = 1 / sampleRate;

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;
			var peak:Float = 0;

			for (channel in 0...channels)
			{
				final value:Float = Math.abs(frames[offset + channel]);
				if (value > peak) peak = value;
			}

			if (peak >= limit)
			{
				__holdLeft = hold;
				__gain = Math.min(1, __gain + attackStep);
			}
			else if (__holdLeft > 0)
			{
				__holdLeft -= frameTime;
			}
			else
			{
				__gain = Math.max(0, __gain - releaseStep);
			}

			for (channel in 0...channels)
			{
				frames[offset + channel] = frames[offset + channel] * __gain;
			}
		}

		open = __gain > 0;
	}
}
