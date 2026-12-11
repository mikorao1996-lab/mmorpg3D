class_name LocaleService
extends RefCounted

## The languages of the interface of the client.
##
## The service knows the languages the client offers and tells which of them
## the interface really shows, so the list of the languages never disagrees
## with the text on the screen.

const LANGUAGE_ENGLISH: String = "en"
const LANGUAGE_RUSSIAN: String = "ru"
## The language the interface falls back to.
const DEFAULT_LANGUAGE: String = LANGUAGE_ENGLISH

## The languages of the list, in the order the list shows them.
##
## The name of every language is written in the language itself, so a player
## reads the name of a language the same way in every language of the
## interface.
const LANGUAGES: Array[Dictionary] = [
	{"code": LANGUAGE_ENGLISH, "title": "English"},
	{"code": LANGUAGE_RUSSIAN, "title": "\u0420\u0443\u0441\u0441\u043a\u0438\u0439"},
]


## Returns the language the interface really shows.
##
## The system of the machine names the language at the start, and it may name
## a language the client has no translation for. The interface then falls
## back to the default language, so the helper reports the language of the
## screen and not the name of the system.
static func effective_language() -> String:
	var locale: String = TranslationServer.get_locale().replace("-", "_")
	var code: String = locale.split("_")[0].to_lower()
	if code.is_empty():
		return DEFAULT_LANGUAGE
	if not has_language(code):
		return DEFAULT_LANGUAGE
	if TranslationServer.get_translation_object(code) == null:
		return DEFAULT_LANGUAGE
	return code


## Reports whether the client offers the language with the given code.
static func has_language(code: String) -> bool:
	for language: Dictionary in LANGUAGES:
		if str(language["code"]) == code:
			return true
	return false


## Returns the position of the language in the list of the languages.
static func language_index(code: String) -> int:
	for index: int in range(LANGUAGES.size()):
		if str(LANGUAGES[index]["code"]) == code:
			return index
	return 0


## Returns the position of the language the interface shows.
static func current_language_index() -> int:
	return language_index(effective_language())


## Returns the code of the language at the given position of the list.
static func language_code(index: int) -> String:
	if index < 0 or index >= LANGUAGES.size():
		return DEFAULT_LANGUAGE
	return str(LANGUAGES[index]["code"])


## Returns the name of the language at the given position of the list.
static func language_title(index: int) -> String:
	if index < 0 or index >= LANGUAGES.size():
		return ""
	return str(LANGUAGES[index]["title"])
