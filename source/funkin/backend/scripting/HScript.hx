package funkin.backend.scripting;

import hscript.*;
import hscript.Expr.Error;
import hscript.Parser;
import openfl.Assets;

class HScript extends Script {
	public var interp:Interp;
	public var parser:Parser;
	public var expr:Expr;
	public var code:String = null;
	//public var folderlessPath:String;
	var __importedPaths:Map<String, Bool>;

	public static function initParser() {
		var parser = new Parser();
		parser.allowJSON = parser.allowMetadata = parser.allowTypes = true;
		parser.preprocessorValues = Script.getDefaultPreprocessors();
		return parser;
	}

	/** Pool of idle parsers, reused across script instances to avoid repeated Parser construction. **/
	private static var __parserPool:Array<Parser> = [];
	private static inline var MAX_POOLED_PARSERS:Int = 4;
	#if target.threaded
	private static var __cacheMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end

	private static inline function lockCache():Void {
		#if target.threaded
		__cacheMutex.acquire();
		#end
	}

	private static inline function unlockCache():Void {
		#if target.threaded
		__cacheMutex.release();
		#end
	}

	/**
	 * Bounded source cache. Script instances still own their Interp; only immutable source
	 * strings are shared. The cache is cleared when MainState rebuilds the active mod tree.
	 */
	private static var __sourceCache:Map<String, String> = [];
	private static var __sourceCacheOrder:Array<String> = [];
	private static var __sourceCacheBytes:Int = 0;
	private static var __sourceCacheGeneration:Int = 0;
	private static inline var MAX_SOURCE_CACHE_BYTES:Int = 1024 * 1024;
	private static inline var MAX_SOURCE_CACHE_ENTRIES:Int = 96;

	private static function getSource(path:String):String {
		var cached:String = null;
		var generation:Int = 0;
		lockCache();
		try {
			if (__sourceCache.exists(path))
				cached = __sourceCache.get(path);
			generation = __sourceCacheGeneration;
		} catch (e:Dynamic) {
			unlockCache();
			throw e;
		}
		unlockCache();
		if (cached != null)
			return cached;

		// Do file/asset I/O outside the lock so independent script loads don't block each other.
		var source = Assets.getText(path);
		if (source == null || source.length * 2 > MAX_SOURCE_CACHE_BYTES)
			return source;

		lockCache();
		try {
			if (generation == __sourceCacheGeneration && !__sourceCache.exists(path)) {
				__sourceCache.set(path, source);
				__sourceCacheOrder.push(path);
				__sourceCacheBytes += source.length * 2; // approximate UTF-16 storage size
				while (__sourceCacheOrder.length > MAX_SOURCE_CACHE_ENTRIES || __sourceCacheBytes > MAX_SOURCE_CACHE_BYTES) {
					var oldest = __sourceCacheOrder.shift();
					var oldSource = __sourceCache.get(oldest);
					if (oldSource != null) __sourceCacheBytes -= oldSource.length * 2;
					__sourceCache.remove(oldest);
				}
			}
		} catch (e:Dynamic) {
			unlockCache();
			throw e;
		}
		unlockCache();
		return source;
	}

	public static function clearSourceCache():Void {
		lockCache();
		try {
			__sourceCache.clear();
			__sourceCacheOrder.resize(0);
			__sourceCacheBytes = 0;
			__sourceCacheGeneration++;
		} catch (e:Dynamic) {
			unlockCache();
			throw e;
		}
		unlockCache();
	}

	private static function getParser():Parser {
		var parser:Parser = null;
		lockCache();
		try {
			parser = __parserPool.pop();
		} catch (e:Dynamic) {
			unlockCache();
			throw e;
		}
		unlockCache();
		if (parser == null)
			return initParser();
		parser.line = 1; // reusing a parser only requires resetting `line`; all other vars get reset on parse
		return parser;
	}

	private static function returnParser(parser:Parser) {
		if (parser == null) return;
		lockCache();
		try {
			if (__parserPool.length < MAX_POOLED_PARSERS)
				__parserPool.push(parser);
		} catch (e:Dynamic) {
			unlockCache();
			throw e;
		}
		unlockCache();
	}

	public override function onCreate(path:String) {
		super.onCreate(path);

		interp = new Interp();

		try {
			if (__injectedCode != null)
				code = __injectedCode;
			else
				code = getSource(rawPath);
		} catch(e) Logs.error('Error while reading $path: ${Std.string(e)}');

		parser = getParser();
		//folderlessPath = Path.directory(path);
		__importedPaths = [path => true];

		interp.errorHandler = _errorHandler;
		interp.warnHandler = _warnHandler;
		interp.importFailedCallback = importFailedCallback;
		interp.staticVariables = Script.staticVariables;
		interp.allowStaticVariables = interp.allowPublicVariables = true;

		interp.variables.set("trace", Reflect.makeVarArgs((args) -> {
			var v:String = Std.string(args.shift());
			for (a in args) v += ", " + Std.string(a);
			this.trace(v);
		}));

		#if GLOBAL_SCRIPT
		funkin.backend.scripting.GlobalScript.call("onScriptCreated", [this, "hscript"]);
		#end
		loadFromString(code);
	}

	public override function loadFromString(code:String) {
		try {
			if (code != null && code.length > 0)
				expr = parser.parseString(code, fileName);
		} catch(e:Error) {
			_errorHandler(e);
		} catch(e) {
			_errorHandler(new Error(ECustom(e.toString()), 0, 0, fileName, 0));
		}

		return this;
	}

	private function importFailedCallback(cl:Array<String>, ?asName:String):Bool {
		if(_importFailedCallback(cl, "source/") || _importFailedCallback(cl, "")) {
			return true;
		}
		return false;
	}
	private function _importFailedCallback(cl:Array<String>, prefix:String):Bool {
		var assetsPath = 'assets/$prefix${cl.join("/")}';
		for(hxExt in ["hx", "hscript", "hsc", "hxs"]) {
			var p = '$assetsPath.$hxExt';
			if (__importedPaths.exists(p))
				return true; // no need to reimport again
			if (Assets.exists(p)) {
				var code = getSource(p);
				var expr:Expr = null;
				try {
					if (code != null && code.length > 0) {
						parser.line = 1; // fun fact: this is all you need to reuse a parser without issues. all the other vars get reset on parse.
						expr = parser.parseString(code, cl.join("/") + "." + hxExt);
					}
				} catch(e:Error) {
					_errorHandler(e);
				} catch(e) {
					_errorHandler(new Error(ECustom(e.toString()), 0, 0, fileName, 0));
				}
				if (expr != null) {
					@:privateAccess
					interp.exprReturn(expr);
					__importedPaths.set(p, true);
				}
				return true;
			}
		}
		return false;
	}

	private function _errorHandler(error:Error) {
		var fileName = error.origin;
		var oldfn = '$fileName:${error.line}: ';
		if(remappedNames.exists(fileName))
			fileName = remappedNames.get(fileName);
		var fn = '$fileName:${error.line}: ';
		var err = error.toString();
		while(err.startsWith(oldfn) || err.startsWith(fn)) {
			if (err.startsWith(oldfn)) err = err.substr(oldfn.length);
			if (err.startsWith(fn)) err = err.substr(fn.length);
		}

		Logs.traceColored([
			Logs.logText(fn, GREEN),
			Logs.logText(err, RED)
		], ERROR);

		#if mobile
		funkin.backend.utils.NativeAPI.showMessageBox("HSCRIPT ERROR", fn + err, MSG_ERROR);
		#end
	}

	private function _warnHandler(error:Error) {
		var fileName = error.origin;
		var oldfn = '$fileName:${error.line}: ';
		if(remappedNames.exists(fileName))
			fileName = remappedNames.get(fileName);
		var fn = '$fileName:${error.line}: ';
		var err = error.toString();
		while(err.startsWith(oldfn) || err.startsWith(fn)) {
			if (err.startsWith(oldfn)) err = err.substr(oldfn.length);
			if (err.startsWith(fn)) err = err.substr(fn.length);
		}

		Logs.traceColored([
			Logs.logText(fn, GREEN),
			Logs.logText(err, YELLOW)
		], WARNING);
	}

	public override function setParent(parent:Dynamic) {
		interp.scriptObject = parent;
	}

	public override function onLoad() {
		@:privateAccess
		interp.execute(parser.mk(EBlock([]), 0, 0));
		if (expr != null) {
			interp.execute(expr);
			call("new", []);
		}

		#if GLOBAL_SCRIPT
		funkin.backend.scripting.GlobalScript.call("onScriptSetup", [this, "hscript"]);
		#end
	}

	public override function reload() {
		// save variables

		interp.allowStaticVariables = interp.allowPublicVariables = false;
		var savedVariables:Map<String, Dynamic> = [];
		var defaultVars = Script.getDefaultVariables(this);
		for(k=>e in interp.variables) {
			if (!Reflect.isFunction(e) && !defaultVars.exists(k)) {
				savedVariables[k] = e;
			}
		}
		var oldParent = interp.scriptObject;
		returnParser(parser);
		// Hot reload must bypass cached main and imported sources to pick up edited mod files.
		clearSourceCache();
		onCreate(path);

		for(k=>e in defaultVars)
			set(k, e);

		load();
		setParent(oldParent);

		for(k=>e in savedVariables)
			interp.variables.set(k, e);

		interp.allowStaticVariables = interp.allowPublicVariables = true;
	}

	private override function onCall(funcName:String, parameters:Array<Dynamic>):Dynamic {
		if (interp == null) return null;

		var func = interp.variables.get(funcName);
		if (func != null && Reflect.isFunction(func))
			return Reflect.callMethod(null, func, parameters == null ? Script._EMPTY_ARGS : parameters);

		return null;
	}

	public override function get(val:String):Dynamic {
		return interp.variables.get(val);
	}

	public override function set(val:String, value:Dynamic) {
		interp.variables.set(val, value);
		// A runtime-injected variable may shadow a previously-cached VNotFound/type-resolve result, so drop stale cache entries.
		interp.invalidateCache();
	}

	public override function trace(v:Dynamic) {
		var posInfo = interp.posInfos();
		Logs.traceColored([
			Logs.logText('${fileName}:${posInfo.lineNumber}: ', GREEN),
			Logs.logText(Std.isOfType(v, String) ? v : Std.string(v))
		], TRACE);
	}

	public override function setPublicMap(map:Map<String, Dynamic>) {
		this.interp.publicVariables = map;
	}

	override public function destroy() {
		returnParser(parser);
		parser = null;
		interp = null;
		super.destroy();
	}
}
