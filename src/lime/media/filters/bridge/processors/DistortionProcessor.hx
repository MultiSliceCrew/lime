package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class DistortionProcessor extends BridgeFilterProcessor
{
	public var drive:Float;
	public var mix:Float;
	public var output:Float;

	public function new(drive:Float = 4, mix:Float = 1, output:Float = 1):Void
	{
		super();

		this.drive = drive;
		this.mix = mix;
		this.output = output;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final amount:Float = Math.max(1, drive);
		final wet:Float = Math.max(0, Math.min(1, mix));
		final normalize:Float = 1 / __tanh(amount);
		final total:Int = frameCount * channels;

		for (i in 0...total)
		{
			final dry:Float = frames[i];
			final shaped:Float = __tanh(dry * amount) * normalize;

			frames[i] = (dry + (shaped - dry) * wet) * output;
		}
	}

	@:noCompletion private static inline function __tanh(value:Float):Float
	{
		if (value > 20)
		{
			return 1;
		}

		if (value < -20)
		{
			return -1;
		}

		final e:Float = Math.exp(2 * value);

		return (e - 1) / (e + 1);
	}
}
