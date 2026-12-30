package lime._internal.macros;

#if macro
import haxe.macro.Context;

import sys.FileSystem;
import sys.io.File;

class BGFXShaderMacro
{
	public static function embed():Void
	{
		if (Context.defined('native'))
		{
			final name:String = 'bgfx_shader.sh';

			if (Context.getResources().exists(name))
				return;

			for (folder in ['../project/lib/bgfx/src', 'lime/_internal/macros'])
			{
				final path:Null<String> = find('$folder/$name');

				if (path != null)
				{
					Context.addResource(name, File.getBytes(path));
					return;
				}
			}

			Context.warning('$name was not found, so BGFX shaders that include it will not compile', Context.currentPos());
		}
	}

	static function find(path:String):Null<String>
	{
		try
		{
			return Context.resolvePath(path);
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
}
#end
