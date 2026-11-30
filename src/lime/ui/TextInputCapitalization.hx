package lime.ui;

enum abstract TextInputCapitalization(Int) from Int to Int
{
	var NONE = 0;
	var SENTENCES = 1;
	var WORDS = 2;
	var LETTERS = 3;
}
