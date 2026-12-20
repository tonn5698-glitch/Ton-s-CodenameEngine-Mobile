package funkin.backend.shaders;

import haxe.Exception;
import haxe.io.Path;

import hscript.IHScriptCustomBehaviour;

import openfl.display.BitmapData;
import openfl.display.ShaderInput;

import flixel.addons.display.FlxRuntimeShader;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxSignal.FlxTypedSignal;

@:access(openfl.display.ShaderInput)
@:access(openfl.display.ShaderParameter)
class FunkinShader extends FlxRuntimeShader implements IHScriptCustomBehaviour {
	private static var __instanceFields = Type.getInstanceFields(FunkinShader);
	private static var INCLUDE_REGEX:EReg = ~/#(?:include|import)\s+(?|"([^"]+)"|'([^']+)'|<([^>]+)>|([^\s]+))/g;

	public var onGLUpdate:FlxTypedSignal<Void->Void> = new FlxTypedSignal<Void->Void>();
	public var onProcessGLData:FlxTypedSignal<(String, String)->Void> = new FlxTypedSignal<(String, String)->Void>();

	public var shaderPrefix:String = "";
	public var fragmentPrefix:String = "";
	public var vertexPrefix:String = "";
	public var glVersion(get, set):String;
	public var glRawFragmentSource:String;
	public var glRawVertexSource:String;
	public var fileName:String = "FunkinShader";
	public var fragFileName:String = "FunkinShader";
	public var vertFileName:String = "FunkinShader";
	public var shaderFilePath:String;

	private var __fragmentFilePath:String;
	private var __vertexFilePath:String;
	private var __cancelNextProcessGLData:Bool = false;
	private var __glVersion:String;

	public function new(?fragmentSource:String, ?vertexSource:String, ?version:String) {
		super();
		glVersion = version ?? (fragmentSource != null || vertexSource != null ? Flags.DEFAULT_GLSL_VERSION : null);
		if (fragmentSource != null) setFragmentSource(fragmentSource);
		if (vertexSource != null) setVertexSource(vertexSource);
	}

	public static function fromFile(fragmentPath:String, ?vertexPath:String, ?version:String):FunkinShader {
		return new FunkinShader().loadShaderFile(fragmentPath, vertexPath, version);
	}

	public function loadShaderFile(fragmentPath:String, ?vertexPath:String, ?version:String):FunkinShader {
		final useDefaultVertex = vertexPath == null;
		if (useDefaultVertex) vertexPath = Path.withoutExtension(fragmentPath) + ".vert";

		__fragmentFilePath = resolveShaderPath(fragmentPath);
		__vertexFilePath = resolveShaderPath(vertexPath, useDefaultVertex);
		if (__fragmentFilePath == null)
			throw new Exception('Fragment shader file not found: $fragmentPath');
		if (!useDefaultVertex && __vertexFilePath == null)
			throw new Exception('Vertex shader file not found: $vertexPath');

		shaderFilePath = __fragmentFilePath;
		fileName = Path.withoutDirectory(Path.withoutExtension(__fragmentFilePath));
		fragFileName = fileName;
		vertFileName = __vertexFilePath == null ? fileName : Path.withoutDirectory(Path.withoutExtension(__vertexFilePath));
		glVersion = version ?? Flags.DEFAULT_GLSL_VERSION;
		setFragmentSource(expandIncludes(Assets.getText(__fragmentFilePath), []));
		if (__vertexFilePath != null) setVertexSource(expandIncludes(Assets.getText(__vertexFilePath), []));

		return this;
	}

	private static function resolveShaderPath(path:String, optional:Bool = false):String {
		if (path == null) return null;
		if (Assets.exists(path)) return path;
		final resolved = Paths.getPath(path);
		if (Assets.exists(resolved)) return resolved;
		if (optional) return null;
		return null;
	}

	private static function expandIncludes(source:String, included:Map<String, Bool>):String {
		return INCLUDE_REGEX.map(source, function(regex:EReg):String {
			var include = regex.matched(1);
			if (include == null) include = regex.matched(2);
			if (include == null) include = regex.matched(3);
			if (include == null) include = regex.matched(4);

			if (included.exists(include)) return '/* Recursive shader include: $include */';

			var path = Paths.getPath(include);
			if (!Assets.exists(path)) path = Paths.getPath('shaders/$include');
			if (!Assets.exists(path)) {
				Logs.warn('Failed to import shader $include');
				return '/* Missing shader include: $include */';
			}

			included.set(include, true);
			return expandIncludes(Assets.getText(path), included);
		});
	}

	private function setFragmentSource(source:String):Void {
		glRawFragmentSource = source;
		glFragmentSource = withPrefix(source, false);
	}

	private function setVertexSource(source:String):Void {
		if (source == null) return;
		glRawVertexSource = source;
		glVertexSource = withPrefix(source, true);
	}

	private function withPrefix(source:String, isVertex:Bool):String {
		if (source == null) return null;
		var versionDirective = "";
		final versionRegex = ~/^\s*#version[^\r\n]*(?:\r?\n)?/;
		if (versionRegex.match(source)) {
			versionDirective = versionRegex.matched(0);
			source = source.substr(versionRegex.matchedPos().len);
		} else if (glVersion != null && glVersion.length > 0) {
			versionDirective = '#version $glVersion\n';
		}
		var prefixes = "";
		if (shaderPrefix != null && shaderPrefix.length > 0) prefixes += shaderPrefix + "\n";
		final stagePrefix = isVertex ? vertexPrefix : fragmentPrefix;
		if (stagePrefix != null && stagePrefix.length > 0) prefixes += stagePrefix + "\n";
		return versionDirective + prefixes + source;
	}

	private function get_glVersion():String return __glVersion;

	private function set_glVersion(value:String):String {
		__glVersion = value;
		if (glRawFragmentSource != null) glFragmentSource = withPrefix(glRawFragmentSource, false);
		if (glRawVertexSource != null) glVertexSource = withPrefix(glRawVertexSource, true);
		return value;
	}

	#if REGION /* IHScriptCustomBehaviour */
	public function hget(name:String):Dynamic {
		if (__glSourceDirty) Reflect.fields(data);

		if (hasShaderField(name) || hasShaderField('get_${name}')) return Reflect.getProperty(this, name);
		if (!Reflect.hasField(data, name)) return null;

		final field:Dynamic = Reflect.field(data, name);
		if (field == null) return null;

		var cl:String = Type.getClassName(Type.getClass(field));

		// little problem we are facing boys...

		// cant do "field is ShaderInput" because ShaderInput has the @:generic metadata
		// aka instead of ShaderInput<Float> it gets built as ShaderInput_Float
		// this should be fine tho because we check the class, and the fields don't vary based on the type

		// thanks for looking in the code cne fans :D!! -lunar

		if (cl.startsWith("openfl.display.ShaderParameter"))
			return (field.__length > 1) ? field.value : field.value[0];
		else if (cl.startsWith("openfl.display.ShaderInput"))
			return field.input;
		return field;
	}

	public function hset(name:String, val:Dynamic):Dynamic {
		if (__glSourceDirty) Reflect.fields(data);

		if (hasShaderField(name) || hasShaderField('set_${name}')) {
			Reflect.setProperty(this, name, val);
			return val;
		}
		else if (!Reflect.hasField(data, name)) {
			// ??? huh
			Reflect.setField(data, name, val);
			return val;
		}

		var field = Reflect.field(data, name);
		if (field == null) return null;
		var cl = Type.getClassName(Type.getClass(field));
		var isNotNull = val != null;
		// cant do "field is ShaderInput" for some reason
		if (cl.startsWith("openfl.display.ShaderParameter")) {
			if (field.__length <= 1) {
				// that means we wait for a single number, instead of an array
				if (field.__isInt && isNotNull && !(val is Int)) {
					throw new ShaderTypeException(name, Type.getClass(val), 'Int');
					return null;
				} else
				if (field.__isBool && isNotNull && !(val is Bool)) {
					throw new ShaderTypeException(name, Type.getClass(val), 'Bool');
					return null;
				} else
				if (field.__isFloat && isNotNull && !(val is Float)) {
					throw new ShaderTypeException(name, Type.getClass(val), 'Float');
					return null;
				}
				return field.value = isNotNull ? [val] : null;
			} else {
				if (isNotNull && !(val is Array)) {
					throw new ShaderTypeException(name, Type.getClass(val), Array);
					return null;
				}
				return field.value = val;
			}
		} else if (cl.startsWith("openfl.display.ShaderInput")) {
			// shader input!!
			var bitmap:BitmapData;
			if (!isNotNull) bitmap = null;
			else if (val is BitmapData) bitmap = val;
			else if (val is FlxGraphic) bitmap = val.bitmap;
			else {
				throw new ShaderTypeException(name, Type.getClass(val), BitmapData);
				return null;
			}
			field.input = bitmap;
		}

		return val;
	}
	#end

	override function __updateGL():Void {
		onGLUpdate.dispatch();
		super.__updateGL();
	}

	@:noCompletion private override function __processGLData(source:String, storageType:String):Void {
		onProcessGLData.dispatch(source, storageType);
		if (__cancelNextProcessGLData) {
			__cancelNextProcessGLData = false;
			return;
		}
		super.__processGLData(source, storageType);
	}

	override function toString():String {
		return 'FunkinShader(${fileName})';
	}

	#if REGION /* Backward Compatibility */
	public var glslVer(get, set):String;
	inline function get_glslVer():String return glVersion;
	inline function set_glslVer(v:String):String return glVersion = v;

	function hasShaderField(name:String):Bool return __instanceFields.contains(name);

	function registerParameter(name:String, type:String, isUniform:Bool):Void {
		final declaration = '${isUniform ? "uniform" : "attribute"} $type $name;';
		final target = isUniform ? glFragmentSource : glVertexSource;
		if (target != null && target.indexOf(declaration) >= 0) return;
		if (isUniform) {
			glRawFragmentSource = (glRawFragmentSource ?? glFragmentSource ?? "") + '\n$declaration\n';
			setFragmentSource(glRawFragmentSource);
		} else {
			glRawVertexSource = (glRawVertexSource ?? glVertexSource ?? "") + '\n$declaration\n';
			setVertexSource(glRawVertexSource);
		}
	}

	#end
}

#if REGION /* Backward Compatibility */
class ShaderTemplates {
	public static final vertHeader:String = "attribute float openfl_Alpha;
attribute vec4 openfl_ColorMultiplier;
attribute vec4 openfl_ColorOffset;
attribute vec4 openfl_Position;
attribute vec2 openfl_TextureCoord;

varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;

uniform mat4 openfl_Matrix;
uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;

attribute float alpha;
attribute vec4 colorMultiplier;
attribute vec4 colorOffset;
uniform bool hasColorTransform;";

	public static final vertBody:String = "openfl_TextureCoordv = openfl_TextureCoord;

if (hasColorTransform)
{
	openfl_Alphav = openfl_Alpha * colorMultiplier.a;
	if (openfl_HasColorTransform)
	{
		openfl_ColorOffsetv = (openfl_ColorOffset / 255.0 * colorMultiplier) + (colorOffset / 255.0);
		openfl_ColorMultiplierv = openfl_ColorMultiplier * vec4(colorMultiplier.rgb, 1.0);
	}
	else
	{
		openfl_ColorOffsetv = colorOffset / 255.0;
		openfl_ColorMultiplierv = vec4(colorMultiplier.rgb, 1.0);
	}
}
else
{
	openfl_Alphav = openfl_Alpha * alpha;
	if (openfl_HasColorTransform)
	{
		openfl_ColorOffsetv = (openfl_ColorOffset + colorOffset) / 255.0;
		openfl_ColorMultiplierv = openfl_ColorMultiplier;
	}
	else
	{
		openfl_ColorOffsetv = colorOffset / 255.0;
		openfl_ColorMultiplierv = vec4(1.0);
	}
}";

	public static final fragHeader:String = "varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;

uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;
uniform sampler2D bitmap;
uniform bool hasTransform;
uniform bool hasColorTransform;
uniform bool premultiplyAlpha;

vec4 apply_flixel_transform(vec4 color)
{
	if (!hasTransform) return color;
	else if (color.a <= 0.0 || openfl_Alphav == 0.0) return vec4(0.0);

	// this is just solely for ASTC compressed textures.
	// ...also in flixel_texture2D, it also converts to linear alpha anyway.
	if (!premultiplyAlpha) color.rgb /= color.a;

	color = clamp(openfl_ColorOffsetv + (color * openfl_ColorMultiplierv), 0.0, 1.0);
	return vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
}
#define applyFlixelEffects(color) apply_flixel_transform(color)

vec4 flixel_texture2D(sampler2D bitmap, vec2 coord)
{
	return apply_flixel_transform(texture2D(bitmap, coord));
}

uniform vec4 _camSize;

float map(float value, float min1, float max1, float min2, float max2) {
	return min2 + (value - min1) * (max2 - min2) / (max1 - min1);
}

vec2 getCamPos(vec2 pos) {
	vec4 size = _camSize / vec4(openfl_TextureSize, openfl_TextureSize);
	return vec2(map(pos.x, size.x, size.x + size.z, 0.0, 1.0), map(pos.y, size.y, size.y + size.w, 0.0, 1.0));
}
vec2 camToOg(vec2 pos) {
	vec4 size = _camSize / vec4(openfl_TextureSize, openfl_TextureSize);
	return vec2(map(pos.x, 0.0, 1.0, size.x, size.x + size.z), map(pos.y, 0.0, 1.0, size.y, size.y + size.w));
}
vec4 textureCam(sampler2D bitmap, vec2 pos) {
	return flixel_texture2D(bitmap, camToOg(pos));
}";

	public static final fragBody:String = "gl_FragColor = flixel_texture2D(bitmap, openfl_TextureCoordv);
if (gl_FragColor.a == 0.0) discard;";

	public static final vertBackCompatVarList:Array<EReg> = [
		~/attribute float alpha/,
		~/attribute vec4 colorMultiplier/,
		~/attribute vec4 colorOffset/,
		~/uniform bool hasColorTransform/
	];

	public static final vertHeaderBackCompat:String = "attribute float openfl_Alpha;
attribute vec4 openfl_ColorMultiplier;
attribute vec4 openfl_ColorOffset;
attribute vec4 openfl_Position;
attribute vec2 openfl_TextureCoord;

varying float openfl_Alphav;
varying vec4 openfl_ColorMultiplierv;
varying vec4 openfl_ColorOffsetv;
varying vec2 openfl_TextureCoordv;

uniform mat4 openfl_Matrix;
uniform bool openfl_HasColorTransform;
uniform vec2 openfl_TextureSize;";

	public static final vertBodyBackCompat:String = "openfl_Alphav = openfl_Alpha;
openfl_TextureCoordv = openfl_TextureCoord;

if(openfl_HasColorTransform) {
	openfl_ColorMultiplierv = openfl_ColorMultiplier;
	openfl_ColorOffsetv = openfl_ColorOffset / 255.0;
}

gl_Position = openfl_Matrix * openfl_Position;";
}
#end

class ShaderTypeException extends Exception {
	var has:Class<Dynamic>;
	var want:Class<Dynamic>;
	var name:String;

	public function new(name:String, has:Class<Dynamic>, want:Dynamic) {
		this.has = has;
		this.want = want;
		this.name = name;
		super('ShaderTypeException - Tried to set the shader uniform "${name}" as a ${Type.getClassName(has)}, but the shader uniform is a ${Std.string(want)}.');
	}
}