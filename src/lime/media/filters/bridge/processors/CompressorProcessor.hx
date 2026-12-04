package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class CompressorProcessor extends BridgeFilterProcessor
{
	public var threshold:Float;
	public var ratio:Float;
	public var attack:Float;
	public var release:Float;
	public var makeup:Float;
	public var gainReduction(default, null):Float = 0;

	@:noCompletion private var __envelope:Float = 0;

	public function new(threshold:Float = -18, ratio:Float = 4, attack:Float = 0.005, release:Float = 0.12, makeup:Float = 0):Void
	{
		super();

		this.threshold = threshold;
		this.ratio = ratio;
		this.attack = attack;
		this.release = release;
		this.makeup = makeup;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final attackCoef:Float = attack <= 0 ? 0 : Math.exp(-1 / (attack * sampleRate));
		final releaseCoef:Float = release <= 0 ? 0 : Math.exp(-1 / (release * sampleRate));
		final slope:Float = ratio <= 1 ? 0 : 1 - 1 / ratio;
		final makeupGain:Float = Math.pow(10, makeup / 20);
		var maxReduction:Float = 0;

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;
			var peak:Float = 0;

			for (channel in 0...channels)
			{
				final value:Float = Math.abs(frames[offset + channel]);
				if (value > peak) peak = value;
			}

			final coef:Float = peak > __envelope ? attackCoef : releaseCoef;
			__envelope = peak + coef * (__envelope - peak);

			var gain:Float = makeupGain;

			if (__envelope > 0)
			{
				final level:Float = 20 * Math.log(__envelope) / Math.log(10);
				final over:Float = level - threshold;

				if (over > 0)
				{
					final reduction:Float = over * slope;
					if (reduction > maxReduction) maxReduction = reduction;
					gain *= Math.pow(10, -reduction / 20);
				}
			}

			for (channel in 0...channels)
			{
				frames[offset + channel] = frames[offset + channel] * gain;
			}
		}

		gainReduction = maxReduction;
	}
}
