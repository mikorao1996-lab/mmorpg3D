extends SceneTree

## The benchmark of the work of a login over the threads.
##
## The work of a login is the arithmetic of the handshake of the server: the
## derivation of the keys of the channel and the hash of the password. The
## benchmark runs that work in a number of threads and prints the number of
## the logins per second, so the number of the threads of the worker pool
## can be chosen from a measurement instead of a guess.
##
## The arithmetic runs in the backend that the server uses, so the same
## benchmark measures the GDScript of the project and the native module of
## the project. The backend comes from the argument `--crypto-mode=` or from
## the environment variable `MMORPG3D_CRYPTO_MODE`.
##
## The run needs the password hasher and the curve of the protocol, and it
## writes nothing: it only measures.

const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const CryptoBackendType: GDScript = preload("res://server/crypto/crypto_backend.gd")
const X25519Type: GDScript = preload("res://shared/protocol/x25519.gd")

## The number of the threads of the measurements.
const THREAD_COUNTS: Array[int] = [1, 2, 4, 6, 8, 12]

## The password of the benchmark.
const PASSWORD: String = "the-password-of-the-character"


## One login of the benchmark, so the threads can do the work of a handshake.
class LoginWorker extends RefCounted:
	var stored_hash: String = ""
	var stored_salt: String = ""
	var stored_algo: String = ""
	var ok: bool = false


	func run() -> void:
		# The key exchange of the server: the public key of the ephemeral key
		# pair and the two shared secrets.
		var ephemeral_private: PackedByteArray = Crypto.new().generate_random_bytes(32)
		var challenge: PackedByteArray = Crypto.new().generate_random_bytes(32)
		var static_private: PackedByteArray = Crypto.new().generate_random_bytes(32)
		var client_public: PackedByteArray = X25519Type.public_key_for(
			Crypto.new().generate_random_bytes(32),
		)
		var keys: Dictionary = CryptoBackendType.derive_server_keys_with_ephemeral(
			ephemeral_private,
			static_private,
			client_public,
			challenge,
		)
		ok = not keys.is_empty()
		var verified: bool = PasswordHasherType.verify_password(
			PASSWORD,
			stored_hash,
			stored_salt,
			stored_algo,
		)
		ok = ok and verified


func _initialize() -> void:
	var backend: Dictionary = CryptoBackendType.prepare()
	print("[BENCH] crypto backend: %s (asked for: %s)" % [
		str(backend.get("mode", "gdscript")),
		str(backend.get("requested_mode", "auto")),
	])
	print("[BENCH] processors: %s" % str(OS.get_processor_count()))
	var stored: Dictionary = PasswordHasherType.hash_password(PASSWORD, "", 600000)
	for thread_count: int in THREAD_COUNTS:
		var threads: Array[Thread] = []
		var workers: Array = []
		var started: int = Time.get_ticks_msec()
		for worker_index: int in range(thread_count):
			var worker: RefCounted = LoginWorker.new()
			worker.stored_hash = str(stored.get("hash", ""))
			worker.stored_salt = str(stored.get("salt", ""))
			worker.stored_algo = str(stored.get("algo", ""))
			workers.append(worker)
			var thread: Thread = Thread.new()
			thread.start(Callable(worker, "run"))
			threads.append(thread)
		var failures: int = 0
		for thread_index: int in range(thread_count):
			threads[thread_index].wait_to_finish()
			if not bool(workers[thread_index].ok):
				failures += 1
		var elapsed_ms: int = Time.get_ticks_msec() - started
		var seconds: float = float(elapsed_ms) / 1000.0
		var per_login_ms: float = float(elapsed_ms) / float(thread_count)
		print("[BENCH] %d threads: %d logins in %d ms, %.2f logins/s, %.1f ms per login, failures %d" % [
			thread_count,
			thread_count,
			elapsed_ms,
			float(thread_count) / maxf(seconds, 0.001),
			per_login_ms,
			failures,
		])
	print("[BENCH] done")
	quit(0)
