class_name GraphicsQuality
extends RefCounted

enum Quality { LOW, MEDIUM, HIGH }

const QUALITY_KEY: String = "mmorpg3d/graphics/quality"

# The quality can be forced from the command line and from the environment, so
# a check can ask for the models of the project on a machine whose graphics
# adapter is unknown to the client.
const QUALITY_ARGUMENT: String = "--graphics-quality="
const QUALITY_ENVIRONMENT: String = "MMORPG3D_GRAPHICS_QUALITY"

static var _detected_quality: int = -1


static func detect() -> int:
	if _detected_quality >= Quality.LOW:
		return _detected_quality

	var forced: int = _parse_quality(_read_argument())
	if forced < 0:
		forced = _parse_quality(OS.get_environment(QUALITY_ENVIRONMENT).strip_edges())
	if forced >= 0:
		_detected_quality = forced
		return _detected_quality

	var saved: String = str(ProjectSettings.get_setting(QUALITY_KEY, "auto")).to_lower()
	match saved:
		"low":
			_detected_quality = Quality.LOW
		"medium":
			_detected_quality = Quality.MEDIUM
		"high":
			_detected_quality = Quality.HIGH
		_:
			_detected_quality = _detect_from_gpu()
	return _detected_quality


## Returns the quality of a name, or -1 when the name is not a quality.
static func _parse_quality(value: String) -> int:
	match value.to_lower():
		"low":
			return Quality.LOW
		"medium":
			return Quality.MEDIUM
		"high":
			return Quality.HIGH
	return -1


## Reads the value of the argument of the command line.
##
## The arguments of Godot after the separator belong to the project, so they
## are read from the user arguments and not from the engine arguments.
static func _read_argument() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(QUALITY_ARGUMENT):
			return argument.substr(QUALITY_ARGUMENT.length()).strip_edges()
	return ""


static func _detect_from_gpu() -> int:
	var device_name: String = RenderingServer.get_video_adapter_name().to_lower()
	var low_patterns: Array[String] = [
		"intel hd",
		"intel uhd",
		"intel iris",
		"vega 3",
		"vega 6",
		"vega 8",
		"radeon rx 4",
		"gtx 9",
		"gt 9",
		"llvmpipe",
		"softpipe",
		"vmware",
	]
	for pattern: String in low_patterns:
		if device_name.contains(pattern):
			return Quality.LOW

	var high_patterns: Array[String] = [
		"rtx 20",
		"rtx 30",
		"rtx 40",
		"rtx 50",
		"rx 6700",
		"rx 6800",
		"rx 6900",
		"rx 7000",
		"rx 7800",
		"rx 7900",
	]
	for pattern: String in high_patterns:
		if device_name.contains(pattern):
			return Quality.HIGH

	return Quality.MEDIUM


static func foliage_count(base: int, quality: int) -> int:
	match quality:
		Quality.LOW:
			return base / 4
		Quality.MEDIUM:
			return base / 2
	return base


static func shadow_enabled(quality: int) -> bool:
	return quality != Quality.LOW


static func ssao_enabled(quality: int) -> bool:
	return quality == Quality.HIGH


static func fog_density(quality: int) -> float:
	match quality:
		Quality.LOW:
			return 0.0
		Quality.MEDIUM:
			return 0.008
	return 0.012
