extends RefCounted

## Resolves the address and the port of the server.
##
## The values come from the command line first, then from the environment, and
## the fallback of the caller comes last. The command line uses the arguments
## of Godot after the separator, so a script can pass them without a rebuild:
##
##     godot --headless --path . --scene res://server/main/server_main.tscn -- --server-port=7799
##
## The environment names the same values for a deployment that starts the
## client without arguments.

const ADDRESS_ARGUMENT: String = "--server-address="
const PORT_ARGUMENT: String = "--server-port="
const ADDRESS_ENVIRONMENT: String = "MMORPG3D_SERVER_ADDRESS"
const PORT_ENVIRONMENT: String = "MMORPG3D_SERVER_PORT"


## Returns the address of the server.
##
## The argument wins over the environment, and the environment wins over the
## fallback, so a script can point a client to another machine without a
## rebuild.
static func resolve_address(fallback_address: String) -> String:
	var argument_value: String = _read_argument(ADDRESS_ARGUMENT)
	if not argument_value.is_empty():
		return argument_value
	var environment_value: String = OS.get_environment(ADDRESS_ENVIRONMENT).strip_edges()
	if not environment_value.is_empty():
		return environment_value
	return fallback_address


## Returns the port of the server.
##
## A value outside of the range of the ports is ignored, so a wrong value in
## the environment does not take the server down.
static func resolve_port(fallback_port: int) -> int:
	var argument_port: int = _parse_port(_read_argument(PORT_ARGUMENT))
	if argument_port > 0:
		return argument_port
	var environment_port: int = _parse_port(OS.get_environment(PORT_ENVIRONMENT).strip_edges())
	if environment_port > 0:
		return environment_port
	return fallback_port


## Reads the value of an argument of the command line.
##
## The arguments of Godot after the separator belong to the project, so they
## are read from the user arguments and not from the engine arguments.
static func _read_argument(prefix: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.substr(prefix.length()).strip_edges()
	return ""


## Returns the port of a text, or zero when the text is not a usable port.
static func _parse_port(value: String) -> int:
	if not value.is_valid_int():
		return 0
	var port: int = value.to_int()
	if port < 1 or port > 65535:
		return 0
	return port
