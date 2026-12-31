package lime.system;

import lime.net.Connectivity;

/**
	Everything about the device in one place: what it is, its screen, memory, battery,
	network and languages. Handy for bug reports, choosing quality settings and analytics.

	```haxe
	var info = DeviceInfo.collect();
	trace(info.summary());
	if (info.formFactor == PHONE && info.ramMB < 3000) useLowQuality();
	```
**/
class DeviceInfo
{
	/**
		Platform name, like `Android`, `Windows` or `HTML5`.
	**/
	public var platform(default, null):String = "";

	/**
		Operating system version.
	**/
	public var osVersion(default, null):String = "";

	/**
		Maker of the device, when known.
	**/
	public var vendor(default, null):String = "";

	/**
		Model of the device, when known.
	**/
	public var model(default, null):String = "";

	/**
		Whether it is a phone, tablet, desktop computer or TV.
	**/
	public var formFactor(default, null):DeviceFormFactor = DESKTOP;

	/**
		Whether the game runs in a browser.
	**/
	public var web(default, null):Bool = false;

	/**
		Number of CPU cores.
	**/
	public var cpuCores(default, null):Int = 0;

	/**
		Name of the CPU, when known.
	**/
	public var cpuName(default, null):String = "";

	/**
		Memory of the device in megabytes, `0` when unknown.
	**/
	public var ramMB(default, null):Int = 0;

	/**
		Screen size in pixels.
	**/
	public var screenWidth(default, null):Int = 0;

	public var screenHeight(default, null):Int = 0;

	/**
		Pixels per inch of the screen, `0` when unknown.
	**/
	public var dpi(default, null):Float = 0;

	/**
		Screen diagonal in inches, `0` when unknown.
	**/
	public var screenInches(default, null):Float = 0;

	/**
		Refresh rate of the screen in hertz, `0` when unknown.
	**/
	public var refreshRate(default, null):Int = 0;

	/**
		Number of screens.
	**/
	public var displays(default, null):Int = 0;

	/**
		Battery percent, `-1` when there is no battery or it is unknown.
	**/
	public var batteryPercent(default, null):Int = -1;

	/**
		Whether the battery is charging.
	**/
	public var charging(default, null):Bool = false;

	/**
		Whether the device is online, when known.
	**/
	public var online(default, null):Bool = true;

	/**
		Kind of network connection.
	**/
	public var connection(default, null):String = "unknown";

	/**
		Whether the connection costs money per use, like mobile data.
	**/
	public var metered(default, null):Bool = false;

	/**
		Preferred languages of the player, most wanted first, like `pt-BR`.
	**/
	public var languages(default, null):Array<String> = [];

	/**
		Whether the first preferred language is written right to left.
	**/
	public var rightToLeft(default, null):Bool = false;

	@:noCompletion private static var RTL_LANGUAGES:Array<String> = ["ar", "he", "fa", "ur", "ps", "yi", "dv", "ku", "sd", "ug"];

	@:noCompletion private function new() {}

	/**
		Reads everything about the device now.
	**/
	public static function collect():DeviceInfo
	{
		var info = new DeviceInfo();

		info.platform = safe(() -> System.platformName);
		info.osVersion = safe(() -> System.platformVersion);
		info.vendor = safe(() -> System.deviceVendor);
		info.model = safe(() -> System.deviceModel);
		info.web = WebPlatform.isWeb;

		try
		{
			var cpu = System.getCPUInfo();
			if (cpu != null)
			{
				info.cpuCores = cpu.cores;
				info.cpuName = cpu.name != null ? cpu.name : "";
			}
		}
		catch (e:Dynamic) {}

		if (info.cpuCores <= 0) info.cpuCores = Hardware.cpuCount;
		info.ramMB = Hardware.systemRAM;

		try
		{
			info.displays = System.numDisplays;
			var display = System.getDisplay(0);
			if (display != null)
			{
				if (display.bounds != null)
				{
					info.screenWidth = Std.int(display.bounds.width);
					info.screenHeight = Std.int(display.bounds.height);
				}
				if (display.currentMode != null)
				{
					info.screenWidth = display.currentMode.width;
					info.screenHeight = display.currentMode.height;
					info.refreshRate = Math.round(display.currentMode.refreshRate);
				}
				info.dpi = display.dpi;
			}
		}
		catch (e:Dynamic) {}

		if (info.dpi > 0 && info.screenWidth > 0)
		{
			var diagonal = Math.sqrt(info.screenWidth * info.screenWidth + info.screenHeight * info.screenHeight) / info.dpi;
			info.screenInches = Math.round(diagonal * 10) / 10;
		}

		info.formFactor = detectFormFactor(info);

		info.batteryPercent = Battery.hasBattery ? Battery.percent : -1;
		info.charging = Battery.charging;

		try
		{
			info.online = Connectivity.online;
			info.connection = Connectivity.type.toString();
			info.metered = Connectivity.metered;
		}
		catch (e:Dynamic) {}

		info.languages = readLanguages();
		if (info.languages.length > 0)
		{
			var primary = info.languages[0].toLowerCase().split("-")[0].split("_")[0];
			info.rightToLeft = RTL_LANGUAGES.indexOf(primary) >= 0;
		}

		return info;
	}

	/**
		One line per fact, for logs and bug reports.
	**/
	public function summary():String
	{
		var rate = refreshRate > 0 ? ' $refreshRate Hz' : "";
		var inches = screenInches > 0 ? ' $screenInches in' : "";
		var lines = [
			'Platform: $platform $osVersion${web ? " (web)" : ""}',
			'Device: ${vendor != "" ? vendor + " " : ""}$model ($formFactor)',
			'CPU: $cpuCores cores${cpuName != "" ? " " + cpuName : ""}',
			'Memory: ${ramMB > 0 ? ramMB + " MB" : "unknown"}',
			'Screen: ${screenWidth}x$screenHeight$rate$inches, $displays display(s)',
			'Battery: ${batteryPercent >= 0 ? batteryPercent + "%" + (charging ? " charging" : "") : "none"}',
			'Network: ${online ? connection : "offline"}${metered ? " (metered)" : ""}',
			'Languages: ${languages.join(", ")}'
		];
		return lines.join("\n");
	}

	@:noCompletion private static function detectFormFactor(info:DeviceInfo):DeviceFormFactor
	{
		if (System.isTV) return TV;
		if (System.isTablet) return TABLET;

		#if mobile
		if (info.screenInches >= 7) return TABLET;
		return PHONE;
		#elseif (js && html5)
		if (!WebPlatform.isMobile) return DESKTOP;
		var shortest = Math.min(info.screenWidth, info.screenHeight);
		return shortest >= 600 ? TABLET : PHONE;
		#else
		return DESKTOP;
		#end
	}

	@:noCompletion private static function readLanguages():Array<String>
	{
		var result:Array<String> = [];

		#if (js && html5)
		var navigator:Dynamic = js.Browser.navigator;
		if (navigator != null && navigator.languages != null)
		{
			for (language in (navigator.languages : Array<String>))
				result.push(language);
		}
		#end

		if (result.length == 0)
		{
			try
			{
				for (locale in System.getPreferredLocales())
				{
					if (locale == null || locale.language == null) continue;
					var tag = locale.country != null && locale.country != "" ? '${locale.language}-${locale.country}' : locale.language;
					if (result.indexOf(tag) < 0) result.push(tag);
				}
			}
			catch (e:Dynamic) {}
		}

		return result;
	}

	@:noCompletion private static function safe(read:Void->String):String
	{
		try
		{
			var value = read();
			return value != null ? value : "";
		}
		catch (e:Dynamic)
		{
			return "";
		}
	}
}

/**
	The kind of device.
**/
enum abstract DeviceFormFactor(String) to String
{
	var PHONE = "phone";
	var TABLET = "tablet";
	var DESKTOP = "desktop";
	var TV = "tv";
}
