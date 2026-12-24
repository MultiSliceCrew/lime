package org.haxe.lime;


import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.AssetManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.DisplayCutout;
import android.os.VibratorManager;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.webkit.MimeTypeMap;
import android.Manifest;
import org.haxe.extension.Extension;
import org.libsdl.app.SDLActivity;

import java.io.File;
import java.util.ArrayList;
import java.util.List;


public class GameActivity extends SDLActivity {


	private static AssetManager assetManager;
	private static List<Extension> extensions;
	private static DisplayMetrics metrics;
	private static DisplayCutout displayCutout;
	private static Vibrator vibrator;

	static GameActivity instance;

	public Handler handler;


	protected String[] getLibraries () {

		return new String[] {
			::foreach ndlls::"::name::",
			::end::"ApplicationMain"
		};

	}


	@Override protected String getMainSharedObject () {

		return "libApplicationMain.so";

	}


	@Override protected String getMainFunction () {

		return "hxcpp_main";

	}


	@Override protected void onActivityResult (int requestCode, int resultCode, Intent data) {

		for (Extension extension : extensions) {

			if (!extension.onActivityResult (requestCode, resultCode, data)) {

				return;

			}

		}

		super.onActivityResult (requestCode, resultCode, data);

	}


	@Override public void onBackPressed () {

		for (Extension extension : extensions) {

			if (!extension.onBackPressed ()) {

				return;

			}

		}

		super.onBackPressed ();

	}


	@SuppressWarnings("deprecation")
	protected void onCreate (Bundle state) {

		::if ANDROID_EXIT_REPORT::ExitReport.collect (this);

		::end::super.onCreate (state);

		instance = this;

		assetManager = getAssets ();

		if (checkSelfPermission(Manifest.permission.VIBRATE) == PackageManager.PERMISSION_GRANTED) {

			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {

				VibratorManager vibratorManager = (VibratorManager)mSingleton.getSystemService(Context.VIBRATOR_MANAGER_SERVICE);

				if (vibratorManager != null)
					vibrator = vibratorManager.getDefaultVibrator();

			} else {

				vibrator = (Vibrator)mSingleton.getSystemService(Context.VIBRATOR_SERVICE);

			}

		}

		handler = new Handler (Looper.getMainLooper ());

		Extension.assetManager = assetManager;
		Extension.callbackHandler = handler;
		Extension.mainActivity = this;
		Extension.mainContext = this;
		Extension.mainView = mLayout;
		Extension.packageName = getApplicationContext ().getPackageName ();

		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {

			getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;

		}

		if (extensions == null) {

			extensions = new ArrayList<Extension> ();
			::if (ANDROID_EXTENSIONS != null)::::foreach ANDROID_EXTENSIONS::
			extensions.add (new ::__current__:: ());::end::::end::

		}

		Performance.apply (this, ::if (SET_ANDROID_DEFAULT_REFRESH_RATE)::false::else::true::end::, ::if (SET_ANDROID_SUSTAINED_PERFORMANCE)::true::else::false::end::);

		for (Extension extension : extensions) {

			extension.onCreate (state);

		}

	}


	@Override protected void onDestroy () {

		if (instance == this) {

			instance = null;

		}

		for (Extension extension : extensions) {

			extension.onDestroy ();

		}

		super.onDestroy ();

	}


	@Override public void onLowMemory () {

		super.onLowMemory ();

		for (Extension extension : extensions) {

			extension.onLowMemory ();

		}

	}


	@Override protected void onNewIntent (final Intent intent) {

		for (Extension extension : extensions) {

			extension.onNewIntent (intent);

		}

		super.onNewIntent (intent);

	}


	@Override protected void onPause () {

		if (vibrator != null) {

			vibrator.cancel ();

		}

		super.onPause ();

		for (Extension extension : extensions) {

			extension.onPause ();

		}

	}


	::if (ANDROID_TARGET_SDK_VERSION >= 23)::
	@Override public void onRequestPermissionsResult (int requestCode, String permissions[], int[] grantResults) {

		for (Extension extension : extensions) {

			if (!extension.onRequestPermissionsResult (requestCode, permissions, grantResults)) {

				return;

			}

		}

		super.onRequestPermissionsResult (requestCode, permissions, grantResults);

	}
	::end::


	@Override protected void onRestart () {

		super.onRestart ();

		for (Extension extension : extensions) {

			extension.onRestart ();

		}

	}


	@Override protected void onResume () {

		super.onResume ();

		Performance.reapply (this);

		for (Extension extension : extensions) {

			extension.onResume ();

		}

	}


	@Override protected void onRestoreInstanceState (Bundle savedState) {

		super.onRestoreInstanceState (savedState);

		for (Extension extension : extensions) {

			extension.onRestoreInstanceState (savedState);

		}

	}


	@Override protected void onSaveInstanceState (Bundle outState) {

		super.onSaveInstanceState (outState);

		for (Extension extension : extensions) {

			extension.onSaveInstanceState (outState);

		}

	}


	@Override protected void onStart () {

		super.onStart ();

		for (Extension extension : extensions) {

			extension.onStart ();

		}

	}


	@Override protected void onStop () {

		super.onStop ();

		for (Extension extension : extensions) {

			extension.onStop ();

		}

	}


	::if (ANDROID_TARGET_SDK_VERSION >= 14)::
	@Override public void onTrimMemory (int level) {

		if (Build.VERSION.SDK_INT >= 14) {

			super.onTrimMemory (level);

			for (Extension extension : extensions) {

				extension.onTrimMemory (level);

			}

		}

	}
	::end::


	public static boolean hasVibrator () {

		return vibrator != null && vibrator.hasVibrator ();

	}


	public static boolean hasAmplitudeControl () {

		return hasVibrator () && vibrator.hasAmplitudeControl ();

	}


	public static void vibrate (int duration, int amplitude) {

		if (!hasVibrator () || duration <= 0) return;

		int value = amplitude <= 0 ? VibrationEffect.DEFAULT_AMPLITUDE : Math.min (255, amplitude);

		try {

			vibrator.vibrate (VibrationEffect.createOneShot (duration, value));

		} catch (Exception e) {}

	}


	public static void vibratePattern (int[] timings, int[] amplitudes, int repeat) {

		if (!hasVibrator () || timings == null || timings.length == 0) return;

		long[] longTimings = new long[timings.length];

		for (int i = 0; i < timings.length; i++) {

			longTimings[i] = Math.max (0, timings[i]);

		}

		try {

			if (amplitudes != null && amplitudes.length == timings.length && vibrator.hasAmplitudeControl ()) {

				int[] values = new int[amplitudes.length];

				for (int i = 0; i < amplitudes.length; i++) {

					values[i] = Math.max (0, Math.min (255, amplitudes[i]));

				}

				vibrator.vibrate (VibrationEffect.createWaveform (longTimings, values, repeat));

			} else {

				vibrator.vibrate (VibrationEffect.createWaveform (longTimings, repeat));

			}

		} catch (Exception e) {}

	}


	public static void vibrateEffect (int effect) {

		if (!hasVibrator ()) return;

		try {

			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {

				vibrator.vibrate (VibrationEffect.createPredefined (effect));

			} else {

				int duration = effect == VibrationEffect.EFFECT_HEAVY_CLICK ? 30 : (effect == VibrationEffect.EFFECT_TICK ? 8 : 15);
				vibrator.vibrate (VibrationEffect.createOneShot (duration, VibrationEffect.DEFAULT_AMPLITUDE));

			}

		} catch (Exception e) {}

	}


	public static void cancelVibration () {

		if (vibrator != null) {

			vibrator.cancel ();

		}

	}


	public static void postUICallback (final long handle) {

		Extension.callbackHandler.post (new Runnable () {

			@Override public void run () {

				Lime.onCallback (handle);

			}

		});

	}


}
