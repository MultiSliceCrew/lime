package lime._internal.graphics;

import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.PixelFormat;
import lime.utils.Float64Array;
import lime.utils.UInt8Array;
#if (lime_cffi && cpp && !macro)
import lime._internal.backend.native.NativeRust;
#end

@:access(lime.graphics.ImageBuffer)
class ImageTransformUtil
{
	public static function flip(image:Image, horizontal:Bool, vertical:Bool):Void
	{
		if (!horizontal && !vertical) return;
		normalize(image);
		var buffer:ImageBuffer = image.buffer;
		var width:Int = buffer.width;
		var height:Int = buffer.height;
		var data:UInt8Array = buffer.data;
		var result:UInt8Array = new UInt8Array(width * height * 4);
		if (nativeTransform(result, data, horizontal ? (vertical ? 2 : 0) : 1, width, height))
		{
			replace(image, result, width, height);
			return;
		}
		for (y in 0...height)
		{
			var sourceY:Int = vertical ? height - 1 - y : y;
			for (x in 0...width)
			{
				var sourceX:Int = horizontal ? width - 1 - x : x;
				var from:Int = (sourceY * width + sourceX) * 4;
				var to:Int = (y * width + x) * 4;
				result[to] = data[from];
				result[to + 1] = data[from + 1];
				result[to + 2] = data[from + 2];
				result[to + 3] = data[from + 3];
			}
		}
		replace(image, result, width, height);
	}

	public static function rotate(image:Image, quarterTurns:Int):Void
	{
		var turns:Int = ((quarterTurns % 4) + 4) % 4;
		if (turns == 0) return;
		if (turns == 2)
		{
			flip(image, true, true);
			return;
		}
		normalize(image);
		var buffer:ImageBuffer = image.buffer;
		var width:Int = buffer.width;
		var height:Int = buffer.height;
		var data:UInt8Array = buffer.data;
		var result:UInt8Array = new UInt8Array(width * height * 4);
		if (nativeTransform(result, data, turns == 1 ? 3 : 4, width, height))
		{
			replace(image, result, height, width);
			return;
		}
		for (y in 0...height)
		{
			for (x in 0...width)
			{
				var from:Int = (y * width + x) * 4;
				var newX:Int = turns == 1 ? height - 1 - y : y;
				var newY:Int = turns == 1 ? x : width - 1 - x;
				var to:Int = (newY * height + newX) * 4;
				result[to] = data[from];
				result[to + 1] = data[from + 1];
				result[to + 2] = data[from + 2];
				result[to + 3] = data[from + 3];
			}
		}
		replace(image, result, height, width);
	}

	public static function crop(image:Image, x:Int, y:Int, width:Int, height:Int):Image
	{
		normalize(image);
		var buffer:ImageBuffer = image.buffer;
		var left:Int = x < 0 ? 0 : x;
		var top:Int = y < 0 ? 0 : y;
		var right:Int = x + width > buffer.width ? buffer.width : x + width;
		var bottom:Int = y + height > buffer.height ? buffer.height : y + height;
		var cropWidth:Int = right > left ? right - left : 0;
		var cropHeight:Int = bottom > top ? bottom - top : 0;
		var result:UInt8Array = new UInt8Array(cropWidth * cropHeight * 4);
		var data:UInt8Array = buffer.data;
		for (row in 0...cropHeight)
		{
			var from:Int = ((top + row) * buffer.width + left) * 4;
			var to:Int = row * cropWidth * 4;
			#if (cpp && !macro)
			result.buffer.blit(result.byteOffset + to, data.buffer, data.byteOffset + from, cropWidth * 4);
			#else
			for (i in 0...cropWidth * 4)
				result[to + i] = data[from + i];
			#end
		}
		var output:ImageBuffer = new ImageBuffer(result, cropWidth, cropHeight, buffer.bitsPerPixel, buffer.format);
		output.premultiplied = buffer.premultiplied;
		output.transparent = buffer.transparent;
		return new Image(output, 0, 0, cropWidth, cropHeight);
	}

	public static function grayscale(image:Image, amount:Float):Void
	{
		var mix:Float = clamp(amount, 0, 1);
		if (mix == 0) return;
		var keep:Float = 1 - mix;
		if (nativeMatrix(image, [
			keep + 0.299 * mix, 0.587 * mix, 0.114 * mix, 0,
			0.299 * mix, keep + 0.587 * mix, 0.114 * mix, 0,
			0.299 * mix, 0.587 * mix, keep + 0.114 * mix, 0
		])) return;
		eachPixel(image, function(data:UInt8Array, r:Int, g:Int, b:Int)
		{
			var gray:Float = data[r] * 0.299 + data[g] * 0.587 + data[b] * 0.114;
			data[r] = channel(data[r] + (gray - data[r]) * mix);
			data[g] = channel(data[g] + (gray - data[g]) * mix);
			data[b] = channel(data[b] + (gray - data[b]) * mix);
		});
	}

	public static function invert(image:Image):Void
	{
		if (nativeMatrix(image, [-1, 0, 0, 255, 0, -1, 0, 255, 0, 0, -1, 255])) return;
		eachPixel(image, function(data:UInt8Array, r:Int, g:Int, b:Int)
		{
			data[r] = 255 - data[r];
			data[g] = 255 - data[g];
			data[b] = 255 - data[b];
		});
	}

	public static function adjust(image:Image, brightness:Float, contrast:Float, saturation:Float):Void
	{
		var add:Float = clamp(brightness, -1, 1) * 255;
		var c:Float = clamp(contrast, -1, 1);
		var factor:Float = c >= 0 ? 1 + c * 3 : 1 + c;
		var sat:Float = 1 + clamp(saturation, -1, 1);
		if (add == 0 && factor == 1 && sat == 1) return;
		var base:Float = 128 - 128 * factor + add;
		var scale:Float = factor * sat;
		var red:Float = 0.299 * (1 - sat) * factor;
		var green:Float = 0.587 * (1 - sat) * factor;
		var blue:Float = 0.114 * (1 - sat) * factor;
		if (nativeMatrix(image, [red + scale, green, blue, base, red, green + scale, blue, base, red, green, blue + scale, base])) return;
		eachPixel(image, function(data:UInt8Array, r:Int, g:Int, b:Int)
		{
			var red:Float = ((data[r] : Int) - 128) * factor + 128 + add;
			var green:Float = ((data[g] : Int) - 128) * factor + 128 + add;
			var blue:Float = ((data[b] : Int) - 128) * factor + 128 + add;
			if (sat != 1)
			{
				var gray:Float = red * 0.299 + green * 0.587 + blue * 0.114;
				red = gray + (red - gray) * sat;
				green = gray + (green - gray) * sat;
				blue = gray + (blue - gray) * sat;
			}
			data[r] = channel(red);
			data[g] = channel(green);
			data[b] = channel(blue);
		});
	}

	public static function tint(image:Image, color:Int, amount:Float):Void
	{
		var mix:Float = clamp(amount, 0, 1);
		if (mix == 0) return;
		var red:Int = (color >> 16) & 0xFF;
		var green:Int = (color >> 8) & 0xFF;
		var blue:Int = color & 0xFF;
		var keep:Float = 1 - mix;
		var row = function(value:Int, index:Int):Array<Float>
		{
			var part:Float = value / 255 * mix;
			return [0.299 * part + (index == 0 ? keep : 0), 0.587 * part + (index == 1 ? keep : 0), 0.114 * part + (index == 2 ? keep : 0), 0];
		};
		if (nativeMatrix(image, row(red, 0).concat(row(green, 1)).concat(row(blue, 2)))) return;
		eachPixel(image, function(data:UInt8Array, r:Int, g:Int, b:Int)
		{
			var gray:Float = (data[r] * 0.299 + data[g] * 0.587 + data[b] * 0.114) / 255;
			data[r] = channel(data[r] + (red * gray - data[r]) * mix);
			data[g] = channel(data[g] + (green * gray - data[g]) * mix);
			data[b] = channel(data[b] + (blue * gray - data[b]) * mix);
		});
	}

	static function nativeTransform(result:UInt8Array, data:UInt8Array, kind:Int, width:Int, height:Int):Bool
	{
		#if (lime_cffi && cpp && !macro)
		return ImageDataUtil.nativeEnabled && NativeRust.image(NativeRust.TRANSFORM, result, data, new Float64Array([kind, width, height])) >= 0;
		#else
		return false;
		#end
	}

	static function nativeMatrix(image:Image, matrix:Array<Float>):Bool
	{
		#if (lime_cffi && cpp && !macro)
		var buffer:ImageBuffer = image.buffer;
		if (!ImageDataUtil.nativeEnabled || !NativeRust.available || buffer.bitsPerPixel != 32) return false;
		var offset:Int = image.offsetY * buffer.stride + image.offsetX * 4;
		var params:Array<Float> = [buffer.stride, offset, buffer.format, buffer.premultiplied ? 1 : 0, image.width, image.height];
		if (NativeRust.image(NativeRust.MATRIX, buffer.data, null, new Float64Array(params.concat(matrix))) < 0) return false;
		image.dirty = true;
		image.version++;
		return true;
		#else
		return false;
		#end
	}

	static function eachPixel(image:Image, apply:UInt8Array->Int->Int->Int->Void):Void
	{
		normalize(image);
		var buffer:ImageBuffer = image.buffer;
		var wasPremultiplied:Bool = buffer.premultiplied;
		if (wasPremultiplied) image.premultiplied = false;
		var offsets:Array<Int> = channelOffsets(buffer.format);
		var data:UInt8Array = buffer.data;
		var length:Int = buffer.width * buffer.height * 4;
		var index:Int = 0;
		while (index < length)
		{
			apply(data, index + offsets[0], index + offsets[1], index + offsets[2]);
			index += 4;
		}
		if (wasPremultiplied) image.premultiplied = true;
		image.dirty = true;
		image.version++;
	}

	static function channelOffsets(format:PixelFormat):Array<Int>
	{
		return switch (format)
		{
			case BGRA32: [2, 1, 0];
			case ARGB32: [1, 2, 3];
			default: [0, 1, 2];
		}
	}

	static function normalize(image:Image):Void
	{
		var buffer:ImageBuffer = image.buffer;
		if (image.offsetX == 0 && image.offsetY == 0 && image.width == buffer.width && image.height == buffer.height) return;
		var cropped:Image = crop(new Image(buffer, 0, 0, buffer.width, buffer.height), image.offsetX, image.offsetY, image.width, image.height);
		replace(image, cropped.buffer.data, cropped.width, cropped.height);
	}

	static function replace(image:Image, data:UInt8Array, width:Int, height:Int):Void
	{
		var buffer:ImageBuffer = image.buffer;
		buffer.data = data;
		buffer.width = width;
		buffer.height = height;
		#if (js && html5)
		buffer.__srcImage = null;
		buffer.__srcImageData = null;
		buffer.__srcCanvas = null;
		buffer.__srcContext = null;
		#end
		image.offsetX = 0;
		image.offsetY = 0;
		image.width = width;
		image.height = height;
		image.dirty = true;
		image.version++;
	}

	static inline function clamp(value:Float, min:Float, max:Float):Float
	{
		return value < min ? min : (value > max ? max : value);
	}

	static inline function channel(value:Float):Int
	{
		var rounded:Int = Std.int(value + 0.5);
		return rounded < 0 ? 0 : (rounded > 255 ? 255 : rounded);
	}
}
