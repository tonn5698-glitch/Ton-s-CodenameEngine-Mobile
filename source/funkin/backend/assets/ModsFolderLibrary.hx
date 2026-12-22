package funkin.backend.assets;

import openfl.utils.AssetLibrary;
import lime.media.AudioBuffer;
import lime.graphics.Image;
import lime.text.Font;
import lime.utils.Bytes;

// Require both MOD_SUPPORT and the 'sys' target to be active for file system access
#if (MOD_SUPPORT && sys)
import sys.FileStat;
import sys.FileSystem;
#end

using StringTools;

class ModsFolderLibrary extends AssetLibrary implements IModsAssetLibrary {
    public var basePath:String;
    public var modName:String;
    public var libName:String;
    //public var useImageCache:Bool = true;
    public var prefix = 'assets/';

    public function new(basePath:String, libName:String, ?modName:String) {
        this.basePath = basePath;
        this.libName = libName;
        this.prefix = 'assets/$libName/';
        this.modName = modName == null ? libName : modName;
        super();
    }

    function toString():String {
        return '(ModsFolderLibrary: $modName)';
    }

    #if (MOD_SUPPORT && sys)
    private var editedTimes:Map<String, Float> = [];
    public var _parsedAsset:String = null;

    public function getEditedTime(asset:String):Null<Float> {
        return editedTimes[asset];
    }

    /** Resolves and stats an asset in one filesystem operation instead of exists() + stat(). */
    private function getAssetFile(id:String):String {
        if (!__parseAsset(id)) return null;
        var path = getAssetPath();
        try {
            editedTimes[id] = FileSystem.stat(path).mtime.getTime();
            return path;
        } catch (e:Dynamic) {
            return null;
        }
    }

    public override function getAudioBuffer(id:String):AudioBuffer {
        var path = getAssetFile(id);
        if (path == null) return null;
        // LimeAssets.cache.audio.set('$libName:$id', e);
        return AudioBuffer.fromFile(path);
    }

    public override function getBytes(id:String):Bytes {
        var path = getAssetFile(id);
        if (path == null) return null;
        return Bytes.fromFile(path);
    }

    public override function getFont(id:String):Font {
        var path = getAssetFile(id);
        if (path == null) return null;
        return ModsFolder.registerFont(Font.fromFile(path));
    }

    public override function getImage(id:String):Image {
        var path = getAssetFile(id);
        if (path == null) return null;
        return Image.fromFile(path);
    }

    public override function getPath(id:String):String {
        if (!__parseAsset(id)) return null;
        return getAssetPath();
    }

    public inline function getFolders(folder:String):Array<String>
        return __getFiles(folder, true);

    public inline function getFiles(folder:String):Array<String>
        return __getFiles(folder, false);

    public function __getFiles(folder:String, folders:Bool = false) {
        if (!folder.endsWith("/")) folder += "/";
        if (!__parseAsset(folder)) return [];
        var path = getAssetPath();
        try {
            var result:Array<String> = [];
            for(e in FileSystem.readDirectory(path))
                if (FileSystem.isDirectory('$path$e') == folders)
                    result.push(e);
            return result;
        } catch(e) {
            // woops!!
        }
        return [];
    }

    public override function exists(asset:String, type:String):Bool {
        if(!__parseAsset(asset)) return false;
        return FileSystem.exists(getAssetPath());
    }

    private function getAssetPath() {
        return '$basePath/$_parsedAsset';
    }

    private function __isCacheValid(cache:Map<String, Dynamic>, asset:String, isLocalCache:Bool = false) {
        if (!editedTimes.exists(asset))
            return false;
        var editedTime = editedTimes[asset];
        if (editedTime == null || editedTime < FileSystem.stat(getPath(asset)).mtime.getTime()) {
            return false;
        }

        if (!isLocalCache) asset = '$libName:$asset';

        return cache.exists(asset) && cache[asset] != null;
    }

    private function __parseAsset(asset:String):Bool {
        if (!asset.startsWith(prefix)) return false;
        _parsedAsset = asset.substr(prefix.length);
        if(ModsFolder.useLibFile) {
            var file = new haxe.io.Path(_parsedAsset);
            if(file.file.startsWith("LIB_")) {
                var library = file.file.substr(4);
                if(library != modName) return false;

                _parsedAsset = file.dir + "." + file.ext;
            }
        }
        return true;
    }

    public override function list(type:String):Array<String> {
        var result = [];
        __listAppend(result, '');
        return result;
    }

    function __listAppend(arr:Array<String>, folder:String) {
        for(file in FileSystem.readDirectory('$basePath/$folder')) {
            var fullPath = '$basePath/$folder/$file';
            if (FileSystem.isDirectory(fullPath))
                __listAppend(arr, '$folder$file/');
            else
                arr.push('$prefix$folder$file');
        }
    }
    
    #else
    
    // HTML5 / Non-Sys Fallbacks
    // Because HTML5 cannot read local directories dynamically, these safely return empty/null
    // allowing the game to compile and run without breaking interfaces.
    
    public var _parsedAsset:String = null;
    
    public function getEditedTime(asset:String):Null<Float> return null;
    
    public override function getAudioBuffer(id:String):AudioBuffer return null;
    public override function getBytes(id:String):Bytes return null;
    public override function getFont(id:String):Font return null;
    public override function getImage(id:String):Image return null;
    
    public override function getPath(id:String):String return null;
    
    public inline function getFolders(folder:String):Array<String> return [];
    public inline function getFiles(folder:String):Array<String> return [];
    
    public override function exists(asset:String, type:String):Bool return false;
    public override function list(type:String):Array<String> return [];
    
    #end

    // Backwards compat

    @:noCompletion public var folderPath(get, set):String;
    @:noCompletion private inline function get_folderPath():String {
        return basePath;
    }
    @:noCompletion private inline function set_folderPath(value:String):String {
        return basePath = value;
    }
}