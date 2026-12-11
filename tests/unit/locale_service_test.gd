extends RefCounted

## Unit checks of the language of the interface.
##
## The service tells the language the interface really shows, so the list of
## the languages on the screen of the login never names one language while the
## text of the screen is in another one.

const LocaleServiceType: GDScript = preload("res://client/scripts/locale_service.gd")
const LoginScreenType: GDScript = preload("res://client/scripts/login_screen.gd")


func run() -> bool:
	if not _check(
			LocaleServiceType.LANGUAGES.size() == 2,
			"the client offers two languages",
	):
		return false
	if not _check(
			str(LocaleServiceType.LANGUAGES[0]["code"]) == "en",
			"the first language of the list is English",
	):
		return false
	if not _check(
			str(LocaleServiceType.LANGUAGES[1]["code"]) == "ru",
			"the second language of the list is Russian",
	):
		return false

	var language: String = LocaleServiceType.effective_language()
	if not _check(
			LocaleServiceType.has_language(language),
			"the language of the interface must be one of the offered languages",
	):
		return false
	if not _check(
			LocaleServiceType.language_code(
				LocaleServiceType.current_language_index()
			) == language,
			"the position of the language must name the language of the screen",
	):
		return false

	var login_screen: Control = LoginScreenType.new()
	Engine.get_main_loop().root.add_child(login_screen)
	# The screen builds its own tree, so the check asks for it directly: the
	# tree of the test has no frame to lay the screen out in.
	login_screen.call("_build_layout")
	var option: OptionButton = login_screen.get_node_or_null(
		"LoginRoot/LoginPanel/PanelRoot/LanguageRow/LanguageOption"
	)
	if not _check(option != null, "the screen of the login needs a list of languages"):
		login_screen.free()
		return false
	if not _check(
			option.item_count == LocaleServiceType.LANGUAGES.size(),
			"the list of the languages must offer every language",
	):
		login_screen.free()
		return false
	if not _check(
			option.selected == LocaleServiceType.current_language_index(),
			"the list of the languages must show the language of the interface",
	):
		login_screen.free()
		return false

	var chosen: Array[String] = []
	login_screen.connect(
		"language_changed",
		func(locale: String) -> void: chosen.append(locale),
	)
	login_screen.call("select_language", 1)
	if not _check(
			chosen.size() == 1 and chosen[0] == "ru",
			"the list of the languages must offer the language of the item",
	):
		login_screen.free()
		return false

	login_screen.free()
	return true


func _check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
	return condition
