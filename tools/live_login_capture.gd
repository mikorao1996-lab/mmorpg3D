extends Node

## The scripted capture of the screens of the login.
##
## The tool drives the real screens of the client against a real server and
## saves a picture of the window of the client at every step: the screen of
## the login, the refusal of a wrong password, the screen of the characters,
## and the world with the character of the player.
##
## The tool is a check of the project and not a part of the game: the client
## starts it only with the argument `--scripted-login`, and the names of
## the account and of the character come from the environment.

const LOGIN_ENVIRONMENT: String = "MMORPG3D_LIVE_LOGIN"
const PASSWORD_ENVIRONMENT: String = "MMORPG3D_LIVE_PASSWORD"
const CHARACTER_ENVIRONMENT: String = "MMORPG3D_LIVE_CHARACTER"
const CAPTURE_DIRECTORY_ENVIRONMENT: String = "MMORPG3D_CAPTURE_DIR"

const DEFAULT_LOGIN: String = "live_player"
const DEFAULT_PASSWORD: String = "live-password-of-the-player"
const DEFAULT_CHARACTER: String = "Hero"

const STEP_WAIT_FOR_SERVER: int = 0
const STEP_ENSURE_ACCOUNT: int = 1
const STEP_WRONG_PASSWORD: int = 2
const STEP_LOGIN: int = 3
const STEP_CHARACTER: int = 4
const STEP_WORLD: int = 5
const STEP_RESUME: int = 6

const WAIT_SERVER_SECONDS: float = 30.0
const WAIT_ANSWER_SECONDS: float = 25.0
const WAIT_WORLD_SECONDS: float = 30.0

var _flow: Object = null
var _login_screen: Object = null
var _select_screen: Object = null
var _capture_directory: String = ""
var _login: String = DEFAULT_LOGIN
var _password: String = DEFAULT_PASSWORD
var _character_name: String = DEFAULT_CHARACTER
var _step: int = STEP_WAIT_FOR_SERVER
var _elapsed: float = 0.0
var _step_started_at: float = 0.0
## The name of the picture that waits for the next drawn frame.
var _pending_capture: String = ""
## Reports whether the registration of the account was already sent.
var _account_sent: bool = false
## Reports whether the login with the wrong password was already sent.
var _wrong_sent: bool = false
## Reports whether the login with the password of the account was already sent.
var _login_sent: bool = false
## Reports whether the player signed out of the character.
var _signed_out: bool = false
## Reports whether the return to the character was already asked for.
var _resumed: bool = false


## Connects the tool with the screens of the account.
func setup(flow: Object, login_screen: Object, select_screen: Object) -> void:
	_flow = flow
	_login_screen = login_screen
	_select_screen = select_screen
	_login = _read_environment(LOGIN_ENVIRONMENT, DEFAULT_LOGIN)
	_password = _read_environment(PASSWORD_ENVIRONMENT, DEFAULT_PASSWORD)
	_character_name = _read_environment(CHARACTER_ENVIRONMENT, DEFAULT_CHARACTER)
	_capture_directory = _read_environment(CAPTURE_DIRECTORY_ENVIRONMENT, "")


## Drives the screens and saves the pictures.
func _process(delta: float) -> void:
	_elapsed += delta
	if not _pending_capture.is_empty():
		# The picture waits for the next drawn frame, so the tool does not
		# move on before the screen of the step was saved.
		return
	if _step_started_at == 0.0:
		_step_started_at = _elapsed
	match _step:
		STEP_WAIT_FOR_SERVER:
			_wait_for_server()
		STEP_ENSURE_ACCOUNT:
			_ensure_account()
		STEP_WRONG_PASSWORD:
			_wrong_password()
		STEP_LOGIN:
			_log_in()
		STEP_CHARACTER:
			_pick_character()
		STEP_WORLD:
			_world()
		STEP_RESUME:
			_resume()


## Waits until the client reached the server.
##
## The screen of the login asks the server only when the protected channel
## of the connection is open, so the tool waits for that moment.
func _wait_for_server() -> void:
	if _login_screen == null:
		return
	if not bool(_login_screen.call("is_ready_for_request")):
		if _elapsed - _step_started_at < WAIT_SERVER_SECONDS:
			return
		print("LIVE_CAPTURE: the client did not reach the server")
		get_tree().quit(1)
		return
	_capture("01_login_screen")
	_step = STEP_ENSURE_ACCOUNT
	_step_started_at = _elapsed


## Makes sure that the account of the capture exists.
##
## A registration that the server refuses means that the account is there
## already, so the tool clears the message and goes on with the login. A
## registration that the server accepts logs the player in right away, and
## the tool continues with the screen of the characters.
func _ensure_account() -> void:
	if _login_screen == null:
		return
	if _elapsed - _step_started_at < 0.5:
		return
	if not _account_sent:
		_account_sent = true
		_login_screen.call("fill_credentials", _login, _password)
		_login_screen.call("submit_register")
		return
	if _select_screen == null or not bool(_select_screen.visible):
		if str(_login_screen.call("error_text")).is_empty():
			if _elapsed - _step_started_at < WAIT_ANSWER_SECONDS:
				return
			print("LIVE_CAPTURE: the server did not answer the registration")
			get_tree().quit(1)
			return
	if _select_screen != null and bool(_select_screen.visible):
		# The account was made, and the client is already logged in.
		_capture("03_character_select")
		_step = STEP_CHARACTER
		_step_started_at = _elapsed
		return
	# The account exists already, so the tool clears the message of the
	# refusal and shows the refusal of a wrong password.
	_login_screen.call("set_error", "")
	_step = STEP_WRONG_PASSWORD
	_step_started_at = _elapsed


## Shows the refusal of a wrong password.
func _wrong_password() -> void:
	if _login_screen == null:
		return
	if _elapsed - _step_started_at < 0.5:
		return
	if not _wrong_sent:
		_wrong_sent = true
		_login_screen.call("fill_credentials", _login, "the-wrong-password")
		_login_screen.call("submit_login")
	if str(_login_screen.call("error_text")).is_empty():
		if _elapsed - _step_started_at < WAIT_ANSWER_SECONDS:
			return
		print("LIVE_CAPTURE: the wrong password was not refused")
		get_tree().quit(1)
		return
	_capture("02_login_wrong_password")
	_step = STEP_LOGIN
	_step_started_at = _elapsed


## Logs the player in with the password of the account.
func _log_in() -> void:
	if _login_screen == null:
		return
	if _elapsed - _step_started_at < 0.5:
		return
	if not _login_sent:
		_login_sent = true
		_login_screen.call("fill_credentials", _login, _password)
		_login_screen.call("submit_login")
	if _select_screen == null or not bool(_select_screen.visible):
		if _elapsed - _step_started_at < WAIT_ANSWER_SECONDS:
			return
		print("LIVE_CAPTURE: the screen of the characters did not open")
		get_tree().quit(1)
		return
	_capture("03_character_select")
	_step = STEP_CHARACTER
	_step_started_at = _elapsed


## Waits for the screen of the characters and picks one of them.
func _pick_character() -> void:
	if _select_screen == null:
		return
	if int(_select_screen.call("character_count")) > 0:
		_select_screen.call("submit_first_character")
	else:
		_select_screen.call("submit_create", _character_name)
	_step = STEP_WORLD
	_step_started_at = _elapsed


## Waits for the world and saves the last picture.
func _world() -> void:
	if _select_screen == null or _login_screen == null:
		return
	if bool(_select_screen.visible) or bool(_login_screen.visible):
		if _elapsed - _step_started_at < WAIT_WORLD_SECONDS:
			return
		print("LIVE_CAPTURE: the player did not enter the world")
		get_tree().quit(1)
		return
	_capture("04_world")
	_step = STEP_RESUME
	_step_started_at = _elapsed


## Signs out and comes back to the character with the saved secret.
##
## The client keeps the identifier of the character and its secret on the
## disk, so the player comes back to the world without the password of the
## account.
func _resume() -> void:
	if _select_screen == null or _login_screen == null:
		return
	if _elapsed - _step_started_at < 1.0:
		return
	if not _signed_out:
		_signed_out = true
		_select_screen.call("submit_logout")
		return
	if bool(_login_screen.visible):
		if not _resumed:
			_resumed = true
			_login_screen.call("submit_resume")
		if _elapsed - _step_started_at < WAIT_WORLD_SECONDS:
			return
		print("LIVE_CAPTURE: the player did not come back to the character")
		get_tree().quit(1)
		return
	_capture("05_resume_world")
	print("LIVE_CAPTURE_OK")
	get_tree().quit(0)


## Saves a picture of the window of the client.
##
## The picture is taken after the next drawn frame, so the file holds the
## screen of the step and not an empty texture.
func _capture(file_name: String) -> void:
	if _capture_directory.is_empty():
		return
	if not DirAccess.dir_exists_absolute(_capture_directory):
		DirAccess.make_dir_recursive_absolute(_capture_directory)
	_pending_capture = file_name
	RenderingServer.frame_post_draw.connect(_save_pending_capture, CONNECT_ONE_SHOT)


## Saves the picture that waits for the drawn frame.
func _save_pending_capture() -> void:
	var file_name: String = _pending_capture
	_pending_capture = ""
	var texture: ViewportTexture = get_viewport().get_texture()
	if texture == null:
		print("LIVE_CAPTURE: the window of the client has no texture")
		return
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		print("LIVE_CAPTURE: the picture of the client is empty")
		return
	var path: String = _capture_directory.path_join(file_name + ".png")
	var error: Error = image.save_png(path)
	if error != OK:
		print("LIVE_CAPTURE: could not save the picture: %s" % error)
		return
	print("LIVE_CAPTURE_SAVED %s" % path)


## Reads a value of the environment of the machine.
func _read_environment(name: String, fallback: String) -> String:
	var value: String = OS.get_environment(name).strip_edges()
	if value.is_empty():
		return fallback
	return value