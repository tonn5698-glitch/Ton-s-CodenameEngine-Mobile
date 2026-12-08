package funkin.menus;

import flixel.FlxG;
import funkin.backend.FunkinText;

/**
 * Shown when no mods are installed. The base game assets are not bundled,
 * so the engine cannot start without a mod.
 */
class NoModsState extends MusicBeatState {
	public var msg:FunkinText;

	public override function create() {
		super.create();

		bgColor = 0xFF000000;

		msg = new FunkinText(0, 0, FlxG.width * 0.9,
			"No mods installed\nInstall some mod and enable it to play", 32);
		msg.alignment = CENTER;
		msg.screenCenter();
		add(msg);

		DiscordUtil.call("onMenuLoaded", ["No Mods"]);
	}
}
