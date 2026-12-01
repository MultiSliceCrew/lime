package lime.ui;

enum abstract WindowProgressState(Int) from Int to Int
{
	var NONE = 0;
	var INDETERMINATE = 1;
	var NORMAL = 2;
	var PAUSED = 3;
	var ERROR = 4;
}
