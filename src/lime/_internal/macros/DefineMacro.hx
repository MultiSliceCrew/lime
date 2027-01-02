package lime._internal.macros;

#if macro
import haxe.macro.Compiler;
import haxe.macro.Context;

class DefineMacro
{
	public static function run():Void
	{
		if (Context.defined("cpp") && Context.defined("HXCPP_GC_INCREMENTAL"))
		{
			// libhxcpp's macros can run after this one
			var pos = Context.currentPos();

			Context.onAfterTyping(function(_)
			{
				if (!Context.defined("libhxcpp"))
				{
					Context.warning("HXCPP_GC_INCREMENTAL needs libhxcpp. This hxcpp ignores it and uses its usual collector.", pos);
				}
			});
		}

		if (!Context.defined("tools"))
		{
			Compiler.define("lime-funkin");

			if (Context.defined("js"))
			{
				Compiler.define("html5");
				Compiler.define("web");
				Compiler.define("lime-canvas");
				Compiler.define("lime-howlerjs");
				Compiler.define("lime-webgl");
			}
			else if (!Context.defined("eval"))
			{
				Compiler.define("native");

				var cffi = !Context.defined("nocffi");

				if (Context.defined("ios") || Context.defined("android"))
				{
					Compiler.define("mobile");

					// if (cffi)
					// {
					// 	Compiler.define("lime-opengles");
					// }
				}
				else
				{
					Compiler.define("desktop");

					// if (cffi)
					// {
					// 	Compiler.define("lime-opengl");
					// }
				}

				if (cffi)
				{
					Compiler.define("lime-cairo");
					Compiler.define("lime-harfbuzz");
					Compiler.define("lime-miniaudio");
					Compiler.define("lime-hidapi");
					Compiler.define("lime-cffi");
				}
				else
				{
					Compiler.define("disable-cffi");
				}
			}
		}

		var staticBuild = Context.defined("static_link") || Context.defined("ios") || Context.defined("tvos");
		if (Context.defined("cpp") && Context.defined("lime-curl") && staticBuild && !Context.defined("emscripten") && !Context.defined("winrt")
			&& !Context.defined("hxcpp_mbedtls_provider"))
		{
			// hxcpp can build sys.ssl on Lime's mbedTLS, so a static app links one copy
			var parts = StringTools.replace(sys.FileSystem.fullPath(Context.resolvePath("lime/_internal")), "\\", "/").split("/");
			parts.splice(-3, 3);
			Compiler.define("hxcpp_mbedtls_provider", parts.join("/") + "/templates/mbedtls/provider.xml");
		}
	}
}
#end
