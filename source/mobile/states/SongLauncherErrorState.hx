package mobile.states;

import flixel.FlxState;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxColor;

class SongLauncherErrorState extends FlxState {
	final message:String;

	public function new(message:String) {
		super();
		this.message = message;
	}

	override public function create():Void {
		super.create();
		var label = new FlxText(32, 0, FlxG.width - 64, "SONG LAUNCH FAILED\n\n" + message, 24);
		label.setFormat(null, 24, FlxColor.WHITE, FlxTextAlign.CENTER);
		label.screenCenter();
		add(label);
	}
}
