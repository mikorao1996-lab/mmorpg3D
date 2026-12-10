class_name CryptoWorkerPool
extends RefCounted

## The pool of the threads that do the heavy arithmetic of the handshake.
##
## A login costs about two seconds of arithmetic: the hash of the password
## with PBKDF2 and the scalar multiplications of X25519. Both are pure
## arithmetic: they read nothing from the world of the server and they
## write nothing to it, so they run in the threads of this pool while the
## main thread of the server keeps reading the packets of the clients.
##
## The pool never touches the scene and never touches the repository: a
## job carries the numbers of the arithmetic and returns the numbers of
## the result. The main thread gives a job to the pool with `submit`
## and takes the finished jobs with `poll_results`.
##
## The number of the threads is the number the measurement of the machine
## of the project found, and the environment variable
## `MMORPG3D_CRYPTO_WORKERS` sets another number when a run needs it.
##
## The owner of the pool has to call `shutdown` before it lets the pool
## go. The threads of the pool hold the pool alive, so a pool without a
## shutdown would keep its threads running.

const CryptoJobsType: GDScript = preload("res://server/crypto/crypto_jobs.gd")

## The number of the threads of the pool.
##
## The number is the peak of the measurement of the work of a login on the
## machine of the project: six threads give 1.81 logins per second against
## 0.45 logins per second of one thread, and eight threads are slower
## again, because the threads of the pool fight for the memory of the
## engine.
const DEFAULT_WORKER_COUNT: int = 6

## The environment variable that sets the number of the threads.
const WORKER_COUNT_ENV: String = "MMORPG3D_CRYPTO_WORKERS"

## The priorities of the jobs of the pool.
##
## The job of the password is the last step of the handshake of a client,
## and the client waits for it inside the handshake timeout of the server.
## The job of the key exchange is the first step of the handshake of
## another client, and that client has not spent its window yet. The pool
## serves the password first, so the handshake of a client is not held up
## by the key exchanges of the clients that came later.
const PRIORITY_PASSWORD: int = 0
const PRIORITY_KEY_EXCHANGE: int = 1

## The jobs that wait for a thread of the pool.
var _jobs: Array[Dictionary] = []
## The jobs that are finished and wait for the main thread.
var _results: Array[Dictionary] = []
var _mutex: Mutex = Mutex.new()
var _semaphore: Semaphore = Semaphore.new()
var _threads: Array[Thread] = []
var _next_job_id: int = 1
var _running: bool = false


func _init(worker_count: int = 0) -> void:
	start(worker_count)


## Starts the threads of the pool.
##
## A worker count of zero takes the count of the environment variable
## `MMORPG3D_CRYPTO_WORKERS`, and the default of the project if the
## variable is not set.
func start(worker_count: int = 0) -> void:
	if _running:
		return
	_running = true
	var count: int = worker_count
	if count <= 0:
		count = _worker_count_from_environment()
	for worker_index: int in range(count):
		var thread: Thread = Thread.new()
		thread.start(Callable(self, "_worker_loop"))
		_threads.append(thread)


## Stops the threads of the pool and waits for them.
func shutdown() -> void:
	if not _running:
		return
	_running = false
	# Every thread waits for a job, so every thread needs a wake up to
	# leave the loop.
	for thread_index: int in range(_threads.size()):
		_semaphore.post()
	for thread: Thread in _threads:
		thread.wait_to_finish()
	_threads.clear()


## Gives a job to the pool.
##
## The result of the job carries the id of the job, so the main thread
## knows which session the result belongs to.
func submit(kind: String, data: Dictionary) -> int:
	var job_id: int = _next_job_id
	_next_job_id += 1
	_mutex.lock()
	_jobs.append({
		"id": job_id,
		"kind": kind,
		"data": data,
		"priority": _priority_of(kind),
	})
	_mutex.unlock()
	_semaphore.post()
	return job_id


## Takes the jobs that are finished.
##
## The main thread calls the method in its own loop, so every result of
## the pool is applied in the main thread of the server.
##
## The result of a job carries the id of the job, the kind of the job,
## the thread that did the work, and the numbers the job returned.
func poll_results() -> Array[Dictionary]:
	_mutex.lock()
	var results: Array[Dictionary] = _results.duplicate()
	_results.clear()
	_mutex.unlock()
	return results


## The number of the threads of the pool.
func worker_count() -> int:
	return _threads.size()


## The loop of a thread of the pool.
##
## The thread waits for a job, runs it and puts the result into the queue
## of the results. The job touches nothing but its own numbers.
func _worker_loop() -> void:
	while true:
		_semaphore.wait()
		if not _running:
			return
		var job: Dictionary = {}
		_mutex.lock()
		job = _take_next_job()
		_mutex.unlock()
		if job.is_empty():
			continue
		var outcome: Dictionary = CryptoJobsType.run(
			str(job.get("kind", "")),
			job.get("data", {}),
		)
		var result: Dictionary = {
			"id": int(job.get("id", -1)),
			"kind": str(job.get("kind", "")),
			"ok": bool(outcome.get("ok", false)),
			"thread_id": OS.get_thread_caller_id(),
			"result": outcome,
		}
		_mutex.lock()
		_results.append(result)
		_mutex.unlock()


## Takes the job of the queue with the smallest priority.
##
## The queue keeps the jobs in the order of their arrival, and the job with
## the smallest priority is the first one of the queue. The jobs of one
## priority keep their order, so the queue stays fair.
func _take_next_job() -> Dictionary:
	if _jobs.is_empty():
		return {}
	var best_index: int = 0
	var best_priority: int = int(_jobs[0].get("priority", 0))
	for job_index: int in range(1, _jobs.size()):
		var priority: int = int(_jobs[job_index].get("priority", 0))
		if priority < best_priority:
			best_index = job_index
			best_priority = priority
	var job: Dictionary = _jobs[best_index]
	_jobs.remove_at(best_index)
	return job


## The priority of the jobs of a kind.
func _priority_of(kind: String) -> int:
	if kind == CryptoJobsType.KIND_KEY_EXCHANGE:
		return PRIORITY_KEY_EXCHANGE
	return PRIORITY_PASSWORD


## The number of the threads of the environment variable.
func _worker_count_from_environment() -> int:
	var value: String = OS.get_environment(WORKER_COUNT_ENV).strip_edges()
	if value.is_valid_int():
		var count: int = int(value)
		if count > 0:
			return count
	return DEFAULT_WORKER_COUNT



