package org.haxe.lime;


import android.content.Context;
import android.os.Build;
import android.os.PerformanceHintManager;
import android.os.Process;
import android.util.Log;


public class PerformanceHint {


	private static final String TAG = "LimePerformanceHint";

	private static Object session;
	private static long target = 0;


	public static boolean isSupported () {

		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false;

		PerformanceHintManager manager = (PerformanceHintManager)getManager ();
		return manager != null && manager.getPreferredUpdateRateNanos () > 0;

	}


	public static boolean start (float targetMilliseconds) {

		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false;

		stop ();

		PerformanceHintManager manager = (PerformanceHintManager)getManager ();
		if (manager == null || targetMilliseconds <= 0) return false;

		try {

			target = (long)(targetMilliseconds * 1000000.0);
			session = manager.createHintSession (new int[] { Process.myTid () }, target);

		} catch (Throwable error) {

			Log.w (TAG, "Could not start: " + error.getMessage ());
			session = null;

		}

		return session != null;

	}


	public static void setTarget (float targetMilliseconds) {

		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || session == null || targetMilliseconds <= 0) return;

		long value = (long)(targetMilliseconds * 1000000.0);
		if (value == target) return;

		target = value;
		((PerformanceHintManager.Session)session).updateTargetWorkDuration (value);

	}


	public static void report (float workMilliseconds) {

		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || session == null || workMilliseconds <= 0) return;

		((PerformanceHintManager.Session)session).reportActualWorkDuration ((long)(workMilliseconds * 1000000.0));

	}


	public static void stop () {

		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || session == null) return;

		((PerformanceHintManager.Session)session).close ();
		session = null;

	}


	private static Object getManager () {

		Context context = GameActivity.instance;
		if (context == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null;

		return context.getSystemService (Context.PERFORMANCE_HINT_SERVICE);

	}


}
