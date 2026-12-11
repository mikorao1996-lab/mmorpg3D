-- The cryptographic functions of PostgreSQL.
--
-- The extension gives the database the functions of the hashing of the
-- passwords and of the random numbers. The server hashes the passwords of
-- the players with Argon2id in the native module of the project, because
-- the pgcrypto of PostgreSQL 18 knows the old functions of the hashing and
-- not Argon2id, but the extension belongs to the database of the project
-- and is installed here, so every installation of the server has it.
CREATE EXTENSION IF NOT EXISTS pgcrypto;
