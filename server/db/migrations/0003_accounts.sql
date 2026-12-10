-- The accounts of the players.
--
-- The table holds the credentials of a character next to the character
-- itself. The password is never stored: the row keeps the hash of the
-- password, the salt that was used for it, and the name of the algorithm, so
-- the server can verify a password without knowing it.
--
-- The row is bound to the character with a foreign key, so an account is
-- removed together with its character.
CREATE TABLE IF NOT EXISTS accounts (
	character_id UUID PRIMARY KEY
		REFERENCES characters(character_id) ON DELETE CASCADE,
	password_hash TEXT NOT NULL,
	password_salt TEXT NOT NULL,
	password_algo TEXT NOT NULL
		CHECK (password_algo IN ('argon2id', 'pbkdf2_sha256')),
	created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
	rotated_at TIMESTAMPTZ,
	revoked_at TIMESTAMPTZ
);

-- The flag of a character that owns a password.
--
-- A character that was created before the accounts existed has no password,
-- and the server asks it for one on the next login.
ALTER TABLE characters
	ADD COLUMN IF NOT EXISTS password_set BOOLEAN NOT NULL DEFAULT FALSE;
