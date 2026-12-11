extends RefCounted

## The checks of the pool of the threads that do the heavy arithmetic of the
## handshake.
##
## The login of a player costs about two seconds of arithmetic: the hash of
## the password with PBKDF2 and the scalar multiplications of X25519. The
## arithmetic runs in the threads of the pool while the main thread of the
## server keeps reading the packets of the clients.
##
## The checks of this file hold that promise in two ways. The first check
## runs a real job of the pool and holds that the work happened in another
## thread than the main thread. The second check gives the service a pool
## that only records the jobs, and holds that the service hands the hash of
## a password to the pool and writes the account of the character only when
## the result of the job comes back. The second check needs no race and no
## wait: the recording pool never runs a job, so the arithmetic of PBKDF2
## never happens in the check at all.

const CryptoWorkerPoolType: GDScript = preload("res://server/net/crypto_worker_pool.gd")
const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")
const CharacterSessionServiceType: GDScript = preload("res://server/systems/character_session_service.gd")
const PasswordHasherType: GDScript = preload("res://server/db/password_hasher.gd")
const InMemoryRepositoryType: GDScript = preload("res://tests/support/in_memory_character_repository.gd")
const MemoryAccountRepositoryType: GDScript = preload("res://server/db/memory_account_repository.gd")

## The number of the iterations of the checks.
##
## The checks use a small number of the iterations, so the suite stays fast.
## The number of the iterations does not change the place of the work.
const TEST_ITERATIONS: int = 1000

## The number of the polls the checks wait for the result of a job.
const MAX_POLLS: int = 2000

## The pause between two polls, in milliseconds.
const POLL_PAUSE_MS: int = 5


## A pool that records the jobs instead of running them.
##
## The double lets the checks see that the service hands the hash of the
## password to the pool and waits for its result, without paying for the
## arithmetic of a real hash.
class RecordingPool extends RefCounted:
	var jobs: Array[Dictionary] = []
	var _next_job_id: int = 1


	func submit(kind: String, data: Dictionary) -> int:
		var job_id: int = _next_job_id
		_next_job_id += 1
		jobs.append({"id": job_id, "kind": kind, "data": data})
		return job_id


	func poll_results() -> Array[Dictionary]:
		return []


	func worker_count() -> int:
		return 0


func run() -> bool:
	if not _check_job_runs_in_another_thread():
		return false
	if not _check_service_hands_the_hash_to_the_pool():
		return false
	return true


## The work of a job of the pool must run in another thread.
##
## The job of the check is the hash of a password, so the check holds that
## the hashing of a password does not happen in the main thread. The bytes
## of the hash are the bytes the main thread gets, so the work of the
## thread is the same work.
func _check_job_runs_in_another_thread() -> bool:
	var pool: RefCounted = CryptoWorkerPoolType.new(2)
	if int(pool.call("worker_count")) != 2:
		push_error("the pool must start the number of threads it was asked for")
		pool.call("shutdown")
		return false
	var main_thread_id: int = OS.get_thread_caller_id()
	var algo: String = PasswordHasherType.primary_algorithm()
	var salt_hex: String = "00".repeat(PasswordHasherType.salt_size_bytes(algo))
	var job_id: int = int(pool.call("submit", CryptoJobsType.KIND_HASH_PASSWORD, {
		"password": "a-password",
		"salt_hex": salt_hex,
		"iterations": TEST_ITERATIONS,
		"algo": algo,
	}))
	var result: Dictionary = _wait_for_result(pool, job_id)
	if result.is_empty():
		push_error("the pool did not finish the job")
		pool.call("shutdown")
		return false
	var worker_thread_id: int = int(result.get("thread_id", 0))
	if worker_thread_id == main_thread_id:
		push_error("the hash of a password ran in the main thread")
		pool.call("shutdown")
		return false
	var expected: Dictionary = PasswordHasherType.hash_password(
		"a-password",
		salt_hex,
		TEST_ITERATIONS,
		algo,
	)
	var hashed: String = str(result.get("result", {}).get("hash", ""))
	if hashed != str(expected.get("hash", "")):
		push_error("the hash of the thread differs from the hash of the main thread")
		pool.call("shutdown")
		return false
	pool.call("shutdown")
	return true


## The service must hand the hash of a password to the pool.
##
## The service writes the account of a character only when the result of
## the job comes back, so the arithmetic of the password happens in the
## pool and not in the thread of the server.
func _check_service_hands_the_hash_to_the_pool() -> bool:
	var repository: RefCounted = InMemoryRepositoryType.new()
	var accounts: RefCounted = MemoryAccountRepositoryType.new()
	var service: RefCounted = CharacterSessionServiceType.new(
		repository,
		"starter",
		"warrior",
		Vector3.ZERO,
		100,
		accounts,
	)
	var pool: RefCounted = RecordingPool.new()
	service.call("set_crypto_pool", pool)

	# The first connection of a character comes with a password, so the
	# service has to hash it.
	var started: Dictionary = service.call(
		"authenticate_async",
		"",
		"",
		"Hero",
		"a-password",
	)
	if not bool(started.get("pending", false)):
		push_error("the service must hand the hash of a password to the pool")
		return false
	if pool.jobs.size() != 1:
		push_error("the service must give one job to the pool")
		return false
	var job: Dictionary = pool.jobs[0]
	if str(job.get("kind", "")) != CryptoJobsType.KIND_HASH_PASSWORD:
		push_error("the job of the pool must be the hash of the password")
		return false
	if str(job.get("data", {}).get("password", "")) != "a-password":
		push_error("the job of the pool must carry the password")
		return false
	if accounts.accounts.size() != 0:
		push_error("the account must not be written before the job of the pool")
		return false

	# The result of the job opens the character, and the account is written
	# in the thread of the server.
	var finished: Dictionary = service.call(
		"complete_job",
		int(started.get("job_id", -1)),
		{
			"ok": true,
			"hash": "pbkdf2_sha256$%d$00" % TEST_ITERATIONS,
			"salt": "00".repeat(PasswordHasherType.SALT_SIZE_BYTES),
			"algo": PasswordHasherType.ALGORITHM_PBKDF2,
		},
	)
	if not bool(finished.get("ok", false)):
		push_error("the service must accept the result of the pool")
		return false
	if accounts.accounts.size() != 1:
		push_error("the service must write the account in the thread of the server")
		return false
	var character_id: String = str(finished.get("character_id", ""))
	var character_token: String = str(finished.get("character_token", ""))

	# The account exists now, so the next login checks the password of the
	# account instead of writing it.
	var verifying: Dictionary = service.call(
		"authenticate_async",
		character_id,
		character_token,
		"Hero",
		"a-password",
	)
	if not bool(verifying.get("pending", false)):
		push_error("the service must hand the check of a password to the pool")
		return false
	if pool.jobs.size() != 2:
		push_error("the service must give a second job to the pool")
		return false
	if str(pool.jobs[1].get("kind", "")) != CryptoJobsType.KIND_VERIFY_PASSWORD:
		push_error("the job of the pool must be the check of the password")
		return false

	var refused: Dictionary = service.call(
		"complete_job",
		int(verifying.get("job_id", -1)),
		{"ok": true, "verified": false},
	)
	if bool(refused.get("ok", true)) or str(refused.get("reason", "")) != "password_mismatch":
		push_error("a wrong password must be refused")
		return false

	var accepted_started: Dictionary = service.call(
		"authenticate_async",
		character_id,
		character_token,
		"Hero",
		"a-password",
	)
	var accepted: Dictionary = service.call(
		"complete_job",
		int(accepted_started.get("job_id", -1)),
		{"ok": true, "verified": true},
	)
	if not bool(accepted.get("ok", false)):
		push_error("the right password must open the character")
		return false
	if str(accepted.get("character_token", "")) == character_token:
		push_error("the server must send a new secret for every login")
		return false
	return true


## Waits for the result of a job of the pool.
##
## The wait ends with the result of the job or with an empty dictionary, so
## a pool that never finishes its job fails the check instead of hanging it.
func _wait_for_result(pool: RefCounted, job_id: int) -> Dictionary:
	for _poll: int in range(MAX_POLLS):
		for result: Dictionary in pool.call("poll_results"):
			if int(result.get("id", -1)) == job_id:
				return result
		OS.delay_msec(POLL_PAUSE_MS)
	return {}
