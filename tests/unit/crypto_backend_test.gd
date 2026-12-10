extends RefCounted

## The checks of the backend of the cryptography.
##
## The mode of the backend comes from the arguments of the command line and
## from the environment variable MMORPG3D_CRYPTO_MODE. The checks cover
## every way of setting the mode, because the mode of the arguments has to
## win over the mode of the environment, and a wrong value has to fall back
## to `auto` and never keeps the server from starting.

const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")

## The argument of the command line that sets the mode.
const MODE_ARGUMENT: String = "--crypto-mode="


func run() -> bool:
	if not _check_argument_of_the_engine():
		return false
	if not _check_user_argument():
		return false
	if not _check_user_argument_wins():
		return false
	if not _check_environment():
		return false
	if not _check_argument_wins_over_environment():
		return false
	if not _check_unknown_value():
		return false
	if not _check_empty():
		return false
	if not _check_own_arguments():
		return false
	return true


## The mode has to come from the arguments of the engine.
func _check_argument_of_the_engine() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray(["--headless", "--path", "/tmp", MODE_ARGUMENT + "gdscript"]),
		PackedStringArray(),
		"",
	)
	if mode != CryptoBackendType.MODE_GDSCRIPT:
		push_error("The mode of the backend did not come from the arguments of the engine")
		return false
	return true


## The mode has to come from the user arguments.
func _check_user_argument() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray(),
		PackedStringArray([MODE_ARGUMENT + "native"]),
		"",
	)
	if mode != CryptoBackendType.MODE_NATIVE:
		push_error("The mode of the backend did not come from the user arguments")
		return false
	return true


## The user arguments win when both of them carry the mode.
func _check_user_argument_wins() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray([MODE_ARGUMENT + "native"]),
		PackedStringArray([MODE_ARGUMENT + "gdscript"]),
		"",
	)
	if mode != CryptoBackendType.MODE_GDSCRIPT:
		push_error("The user arguments did not win over the arguments of the engine")
		return false
	return true


## The mode has to come from the environment variable.
func _check_environment() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray(),
		PackedStringArray(),
		"native",
	)
	if mode != CryptoBackendType.MODE_NATIVE:
		push_error("The mode of the backend did not come from the environment variable")
		return false
	return true


## The arguments win over the environment variable.
func _check_argument_wins_over_environment() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray([MODE_ARGUMENT + "gdscript"]),
		PackedStringArray(),
		"native",
	)
	if mode != CryptoBackendType.MODE_GDSCRIPT:
		push_error("The arguments did not win over the environment variable")
		return false
	return true


## An unknown mode falls back to `auto`.
func _check_unknown_value() -> bool:
	var from_argument: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray([MODE_ARGUMENT + "unknown"]),
		PackedStringArray(),
		"",
	)
	if from_argument != CryptoBackendType.MODE_AUTO:
		push_error("An unknown mode of the arguments did not fall back to auto")
		return false
	var from_environment: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray(),
		PackedStringArray(),
		"unknown",
	)
	if from_environment != CryptoBackendType.MODE_AUTO:
		push_error("An unknown mode of the environment did not fall back to auto")
		return false
	return true


## Without a mode anywhere the backend takes `auto`.
func _check_empty() -> bool:
	var mode: String = CryptoBackendType.resolve_mode_from(
		PackedStringArray(),
		PackedStringArray(),
		"",
	)
	if mode != CryptoBackendType.MODE_AUTO:
		push_error("The backend did not take the mode auto without a mode anywhere")
		return false
	return true


## The mode of the process has to be one of the modes of the project.
func _check_own_arguments() -> bool:
	var mode: String = CryptoBackendType.resolve_mode()
	if mode != CryptoBackendType.MODE_AUTO \
			and mode != CryptoBackendType.MODE_NATIVE \
			and mode != CryptoBackendType.MODE_GDSCRIPT:
		push_error("The mode of the process is not a mode of the project")
		return false
	return true
