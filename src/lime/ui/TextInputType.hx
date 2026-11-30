package lime.ui;

enum abstract TextInputType(Int) from Int to Int
{
	var TEXT = 0;
	var NAME = 1;
	var EMAIL = 2;
	var USERNAME = 3;
	var PASSWORD = 4;
	var PASSWORD_VISIBLE = 5;
	var NUMBER = 6;
	var NUMBER_PASSWORD = 7;
	var NUMBER_PASSWORD_VISIBLE = 8;
}
