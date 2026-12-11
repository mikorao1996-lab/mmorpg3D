-- The logins of the players and the characters they own.
--
-- The table of the characters holds the progress of a character, and the
-- table of the accounts of the characters holds the password of a single
-- character. A login is the name a player types into the screen of the
-- client, and it owns a password and any number of characters.
--
-- The table of the logins never holds a password: the row keeps the hash of
-- the password, the salt that was used for it, and the name of the
-- algorithm, so the server can verify a password without knowing it.
--
-- The table of the characters of a login links a login with the characters
-- it owns, so the screen of the client can show the characters of a player
-- and the server can check that a client only opens the characters of its
-- own login.
CREATE TABLE IF NOT EXISTS account_logins (
	login TEXT PRIMARY KEY,
	password_hash TEXT NOT NULL,
	password_salt TEXT NOT NULL,
	password_algo TEXT NOT NULL
		CHECK (password_algo IN ('argon2id', 'pbkdf2_sha256')),
	created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
	rotated_at TIMESTAMPTZ,
	revoked_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS account_characters (
	login TEXT NOT NULL
		REFERENCES account_logins(login) ON DELETE CASCADE,
	character_id UUID NOT NULL
		REFERENCES characters(character_id) ON DELETE CASCADE,
	created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
	PRIMARY KEY (login, character_id)
);

CREATE INDEX IF NOT EXISTS account_characters_character_id_idx
	ON account_characters (character_id);
