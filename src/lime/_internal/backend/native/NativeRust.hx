package lime._internal.backend.native;

#if (lime_cffi && cpp && !macro)
import haxe.io.Bytes;
import lime.utils.ArrayBufferView;
import lime.utils.DataPointer;
import lime.utils.Float64Array;
import lime.utils.Int32Array;
import lime.utils.UInt8Array;

@:access(lime._internal.backend.native.NativeCFFI)
class NativeRust
{
	public static inline final TRANSFORM:Int = 0;
	public static inline final MATRIX:Int = 1;
	public static inline final CHANNEL:Int = 2;
	public static inline final MERGE:Int = 3;
	public static inline final THRESHOLD:Int = 4;
	public static inline final BOUNDS:Int = 5;
	public static inline final FLOOD:Int = 6;
	public static inline final CONVERT:Int = 7;

	public static var available(get, never):Bool;
	public static var wide(get, never):Bool;

	private static var features:Int = -1;

	private static function read():Int
	{
		if (features == -1) features = NativeCFFI.lime_rust_get_features();
		return features;
	}

	private static inline function get_available():Bool
	{
		return read() & 1 != 0;
	}

	private static inline function get_wide():Bool
	{
		return read() & 2 != 0;
	}

	public static function image(operation:Int, dest:UInt8Array, source:Null<UInt8Array>, params:Float64Array):Int
	{
		if (!available || dest == null) return -1;
		return NativeCFFI.lime_rust_image_apply(operation, view(dest), source == null ? 0 : view(source), view(params));
	}

	public static function histogram(data:UInt8Array, offset:Int, stride:Int, width:Int, height:Int, format:Int, premultiplied:Bool):Null<Int32Array>
	{
		if (!available) return null;
		final counts:Int32Array = new Int32Array(1024);
		return NativeCFFI.lime_rust_image_histogram(view(data) + offset, stride, width, height, format, premultiplied, view(counts)) ? counts : null;
	}

	public static function colors(data:UInt8Array, offset:Int, stride:Int, width:Int, height:Int, format:Int, premultiplied:Bool, ignoreDark:Bool):Null<Int32Array>
	{
		if (!available) return null;
		final result:Int32Array = new Int32Array(2);
		return NativeCFFI.lime_rust_image_colors(view(data) + offset, stride, width, height, format, premultiplied, ignoreDark, view(result)) ? result : null;
	}

	public static function hash(kind:Int, bytes:Bytes, offset:Int, length:Int, seed:Int):Int
	{
		return NativeCFFI.lime_rust_hash_bytes(kind, memory(bytes) + offset, length, seed);
	}

	public static function digestStart(kind:Int):Bytes
	{
		final state:Bytes = Bytes.alloc(NativeCFFI.lime_rust_hash_size());
		NativeCFFI.lime_rust_hash_start(memory(state), kind);
		return state;
	}

	public static function digestUpdate(state:Bytes, bytes:Bytes, offset:Int, length:Int):Void
	{
		if (length > 0) NativeCFFI.lime_rust_hash_update(memory(state), memory(bytes) + offset, length);
	}

	public static function digestFinish(state:Bytes):Bytes
	{
		final result:Bytes = Bytes.alloc(32);
		final length:Int = NativeCFFI.lime_rust_hash_finish(memory(state), memory(result));
		return result.sub(0, length);
	}

	public static function encodeBase64(bytes:Bytes, links:Bool, padding:Bool):String
	{
		if (bytes.length == 0) return "";
		final result:Bytes = Bytes.alloc(Std.int((bytes.length + 2) / 3) * 4);
		final length:Int = NativeCFFI.lime_rust_encode_base64(memory(result), memory(bytes), bytes.length, links, padding);
		return result.getString(0, length, RawNative);
	}

	public static function decodeBase64(text:String):Null<Bytes>
	{
		final source:Bytes = Bytes.ofString(text, RawNative);
		if (source.length == 0) return Bytes.alloc(0);
		if (source.length != text.length) return null;
		final result:Bytes = Bytes.alloc(Std.int((source.length + 3) / 4) * 3);
		final length:Int = NativeCFFI.lime_rust_decode_base64(memory(result), memory(source), source.length);
		if (length < 0) return null;
		return length == result.length ? result : result.sub(0, length);
	}

	private static inline function view(data:ArrayBufferView):Float
	{
		return (DataPointer.fromArrayBufferView(data) : Float);
	}

	private static inline function memory(bytes:Bytes):Float
	{
		return (DataPointer.fromBytes(bytes) : Float);
	}
}
#end
