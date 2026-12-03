class_name GraphicsQuality
extends RefCounted

enum Quality { LOW, MEDIUM, HIGH }

const QUALITY_KEY: String = "mmorpg3d/graphics/quality"

static var _detected_quality: int = -1


static func detect() -> int:
	if _detected_quality >= Quality.LOW:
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
