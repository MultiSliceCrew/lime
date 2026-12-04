package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class ProcessorChain extends BridgeFilterProcessor
{
	public var processors(get, never):Array<BridgeFilterProcessor>;
	public var bypass:Bool = false;

	@:noCompletion private var __processors:Array<BridgeFilterProcessor>;

	public function new(?processors:Array<BridgeFilterProcessor>):Void
	{
		super();

		__processors = processors != null ? processors.filter(p -> p != null) : [];
	}

	public function add(processor:BridgeFilterProcessor):BridgeFilterProcessor
	{
		if (processor == null || processor == this || __processors.contains(processor))
		{
			return null;
		}

		final copy:Array<BridgeFilterProcessor> = __processors.copy();

		copy.push(processor);

		__processors = copy;

		return processor;
	}

	public function insert(index:Int, processor:BridgeFilterProcessor):BridgeFilterProcessor
	{
		if (processor == null || processor == this || __processors.contains(processor))
		{
			return null;
		}

		final copy:Array<BridgeFilterProcessor> = __processors.copy();

		copy.insert(Std.int(Math.max(0, Math.min(index, copy.length))), processor);

		__processors = copy;

		return processor;
	}

	public function remove(processor:BridgeFilterProcessor):Bool
	{
		if (!__processors.contains(processor))
		{
			return false;
		}

		final copy:Array<BridgeFilterProcessor> = __processors.copy();

		copy.remove(processor);

		__processors = copy;

		return true;
	}

	public function clear():Void
	{
		__processors = [];
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		if (bypass)
		{
			return;
		}

		for (processor in __processors)
		{
			processor.process(frames, frameCount, channels, sampleRate);
		}
	}

	@:noCompletion private function get_processors():Array<BridgeFilterProcessor>
	{
		return __processors.copy();
	}
}
