package lime.text.harfbuzz;

#if (!lime_doc_gen || lime_harfbuzz)
import lime._internal.backend.native.NativeCFFI;

@:access(lime._internal.backend.native.NativeCFFI)
class HB
{
	/**
		Shapes the buffer's text with the font, applying `features` over it,
		where a feature with no tag is left out.
	**/
	public static function shape(font:HBFont, buffer:HBBuffer, features:Array<HBFeature> = null):Void
	{
		#if (lime_cffi && lime_harfbuzz && !macro)
		if (font != null && buffer != null) NativeCFFI.lime_hb_shape(font, buffer, features);
		#end
	}
}
#end
