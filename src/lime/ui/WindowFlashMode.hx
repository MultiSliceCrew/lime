package lime.ui;

enum abstract WindowFlashMode(Int) from Int to Int
{
	var CANCEL = 0;
	var BRIEFLY = 1;
	var UNTIL_FOCUSED = 2;
}
