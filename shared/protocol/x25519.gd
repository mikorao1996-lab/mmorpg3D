class_name X25519
extends RefCounted

## X25519 (RFC 7748) in pure GDScript.
##
## Godot 4.7 ships no Diffie-Hellman helper, so the curve arithmetic of the
## protocol lives here. A field element is an array of 16 limbs of 16 bits,
## which keeps every product of a multiplication inside the 64 bit integer of
## GDScript, and every reduction is written against the prime
## p = 2^255 - 19.
##
## The implementation is not constant time: the ladder branches on the bits of
## the scalar. That is a known limitation of a GDScript implementation, and it
## is accepted for the scope of the project. The secret never leaves the
## process of the peer that owns it.

const LIMB_COUNT: int = 16
const LIMB_BITS: int = 16
const LIMB_MASK: int = 0xFFFF
const TOP_LIMB_MASK: int = 0x7FFF
const KEY_SIZE: int = 32

## The prime of the curve, p = 2^255 - 19, in limbs of 16 bits.
const PRIME: Array[int] = [
	0xFFED,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0xFFFF,
	0x7FFF,
]

## The exponent of the inversion, p - 2, as a big endian byte string.
const INVERSION_EXPONENT: Array[int] = [
	0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
	0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
	0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
	0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xEB,
]

## The u coordinate of the base point of the curve.
const BASE_POINT_U: int = 9

## The constant a24 of the curve, (486662 - 2) / 4.
const CURVE_A24: int = 121665


## Generates a key pair for the key exchange.
##
## The result carries the private key and the public key of the peer. The
## private key never leaves the process that generated it.
static func generate_key_pair() -> Dictionary:
	var private_key: PackedByteArray = Crypto.new().generate_random_bytes(KEY_SIZE)
	return {
		"private_key": private_key,
		"public_key": public_key_for(private_key),
	}


## Returns the public key of a private key.
static func public_key_for(private_key: PackedByteArray) -> PackedByteArray:
	if private_key.size() != KEY_SIZE:
		return PackedByteArray()
	var clamped: PackedByteArray = _clamp(private_key)
	return _to_bytes(_ladder(clamped, _u_coordinate(BASE_POINT_U)))


## Returns the shared secret of a private key and the public key of a peer.
##
## The result is empty when the peer sent a public key of a small order
## point: such a point produces the all zero secret, and a channel built on
## it would be readable for everyone.
static func shared_secret(
	private_key: PackedByteArray,
	peer_public_key: PackedByteArray,
) -> PackedByteArray:
	if private_key.size() != KEY_SIZE or peer_public_key.size() != KEY_SIZE:
		return PackedByteArray()
	var clamped: PackedByteArray = _clamp(private_key)
	var secret: PackedByteArray = _to_bytes(
		_ladder(clamped, _from_bytes(peer_public_key)),
	)
	if _is_all_zero(secret):
		return PackedByteArray()
	return secret


## Clamps the scalar the way the function of RFC 7748 asks for.
static func _clamp(private_key: PackedByteArray) -> PackedByteArray:
	var clamped: PackedByteArray = private_key.duplicate()
	clamped[0] = clamped[0] & 248
	clamped[KEY_SIZE - 1] = clamped[KEY_SIZE - 1] & 127
	clamped[KEY_SIZE - 1] = clamped[KEY_SIZE - 1] | 64
	return clamped


## Reads a field element from 32 little endian bytes.
##
## The most significant bit of the last byte is ignored, because the function
## of RFC 7748 accepts every 32 byte string as a u coordinate.
static func _from_bytes(bytes: PackedByteArray) -> PackedInt64Array:
	var limbs: PackedInt64Array = PackedInt64Array()
	limbs.resize(LIMB_COUNT)
	for limb_index: int in range(LIMB_COUNT):
		var value: int = 0
		for byte_index: int in range(2):
			value |= (bytes[limb_index * 2 + byte_index] & 0xFF) << (8 * byte_index)
		limbs[limb_index] = value
	limbs[LIMB_COUNT - 1] &= TOP_LIMB_MASK
	return limbs


## Writes a field element as 32 little endian bytes.
static func _to_bytes(limbs: PackedInt64Array) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(KEY_SIZE)
	for limb_index: int in range(LIMB_COUNT):
		bytes[limb_index * 2] = limbs[limb_index] & 0xFF
		bytes[limb_index * 2 + 1] = (limbs[limb_index] >> 8) & 0xFF
	bytes[KEY_SIZE - 1] &= 127
	return bytes


## Builds the u coordinate of a small number.
static func _u_coordinate(value: int) -> PackedInt64Array:
	var limbs: PackedInt64Array = PackedInt64Array()
	limbs.resize(LIMB_COUNT)
	limbs[0] = value
	return limbs


## Reports whether every byte of the value is zero.
static func _is_all_zero(bytes: PackedByteArray) -> bool:
	var combined: int = 0
	for byte_value: int in bytes:
		combined |= byte_value
	return combined == 0


## Adds two canonical field elements.
static func _add(a: PackedInt64Array, b: PackedInt64Array) -> PackedInt64Array:
	return _reduce_any(_add_arrays(a, b))


## Subtracts two canonical field elements.
##
## The difference of two canonical values is inside (-p, p), so the prime is
## added back when the difference is negative.
static func _subtract(a: PackedInt64Array, b: PackedInt64Array) -> PackedInt64Array:
	var difference: PackedInt64Array = PackedInt64Array()
	difference.resize(LIMB_COUNT)
	var borrow: int = 0
	for limb_index: int in range(LIMB_COUNT):
		var value: int = a[limb_index] - b[limb_index] - borrow
		if value < 0:
			value += 1 << LIMB_BITS
			borrow = 1
		else:
			borrow = 0
		difference[limb_index] = value
	if borrow == 1:
		var carry: int = 0
		for limb_index: int in range(LIMB_COUNT):
			var value: int = difference[limb_index] + PRIME[limb_index] + carry
			difference[limb_index] = value & LIMB_MASK
			carry = value >> LIMB_BITS
	return difference


## Multiplies two canonical field elements.
##
## The product is a number of 512 bits, and the reduction folds the part above
## the prime back into it: 2^255 is 19 modulo p, so the high part is worth 19
## times its value.
static func _multiply(a: PackedInt64Array, b: PackedInt64Array) -> PackedInt64Array:
	var product: PackedInt64Array = PackedInt64Array()
	product.resize(LIMB_COUNT * 2)
	for limb_index: int in range(LIMB_COUNT):
		var factor: int = a[limb_index]
		if factor == 0:
			continue
		for other_index: int in range(LIMB_COUNT):
			product[limb_index + other_index] += factor * b[other_index]
	return _reduce_any(_normalize(product))


## Propagates the carries of a number into its limbs.
static func _normalize(limbs: PackedInt64Array) -> PackedInt64Array:
	var result: PackedInt64Array = PackedInt64Array()
	result.resize(limbs.size())
	var carry: int = 0
	for limb_index: int in range(limbs.size()):
		var value: int = limbs[limb_index] + carry
		result[limb_index] = value & LIMB_MASK
		carry = value >> LIMB_BITS
	if carry > 0:
		result.append(carry)
	return result


## Adds two numbers that are written as limbs.
static func _add_arrays(a: PackedInt64Array, b: PackedInt64Array) -> PackedInt64Array:
	var length: int = maxi(a.size(), b.size())
	var result: PackedInt64Array = PackedInt64Array()
	result.resize(length)
	var carry: int = 0
	for limb_index: int in range(length):
		var left: int = a[limb_index] if limb_index < a.size() else 0
		var right: int = b[limb_index] if limb_index < b.size() else 0
		var value: int = left + right + carry
		result[limb_index] = value & LIMB_MASK
		carry = value >> LIMB_BITS
	if carry > 0:
		result.append(carry)
	return result


## Multiplies a number with a small factor.
static func _multiply_small(limbs: PackedInt64Array, factor: int) -> PackedInt64Array:
	var result: PackedInt64Array = PackedInt64Array()
	result.resize(limbs.size())
	var carry: int = 0
	for limb_index: int in range(limbs.size()):
		var value: int = limbs[limb_index] * factor + carry
		result[limb_index] = value & LIMB_MASK
		carry = value >> LIMB_BITS
	if carry > 0:
		result.append(carry)
	return result


## Reports whether the number is still bigger than 2^255.
static func _needs_fold(limbs: PackedInt64Array) -> bool:
	if limbs.size() > LIMB_COUNT:
		return true
	if limbs.size() < LIMB_COUNT:
		return false
	return (limbs[LIMB_COUNT - 1] & 0x8000) != 0


## Folds the part of a number that is above 2^255 back into it.
##
## The number is written as low + 2^255 * high, and 2^255 is 19 modulo p, so
## the folded number is low + 19 * high.
static func _fold_once(limbs: PackedInt64Array) -> PackedInt64Array:
	var low: PackedInt64Array = PackedInt64Array()
	low.resize(LIMB_COUNT)
	for limb_index: int in range(mini(LIMB_COUNT, limbs.size())):
		low[limb_index] = limbs[limb_index]
	var top_bit: int = 0
	if limbs.size() > LIMB_COUNT - 1:
		top_bit = (limbs[LIMB_COUNT - 1] >> 15) & 1
		low[LIMB_COUNT - 1] &= TOP_LIMB_MASK

	# The high part is twice the limbs above the 256th bit plus the bit 255.
	var high: PackedInt64Array = PackedInt64Array()
	var carry: int = top_bit
	for limb_index: int in range(LIMB_COUNT, limbs.size()):
		var value: int = limbs[limb_index] * 2 + carry
		high.append(value & LIMB_MASK)
		carry = value >> LIMB_BITS
	if carry > 0:
		high.append(carry)

	return _normalize(_add_arrays(low, _multiply_small(high, 19)))


## Brings a number back into the range [0, p).
static func _reduce_any(limbs: PackedInt64Array) -> PackedInt64Array:
	var value: PackedInt64Array = limbs
	var folds: int = 0
	while _needs_fold(value) and folds < 8:
		value = _fold_once(value)
		folds += 1

	var result: PackedInt64Array = PackedInt64Array()
	result.resize(LIMB_COUNT)
	for limb_index: int in range(mini(LIMB_COUNT, value.size())):
		result[limb_index] = value[limb_index]

	while _is_at_least_prime(result):
		var borrow: int = 0
		for limb_index: int in range(LIMB_COUNT):
			var difference: int = result[limb_index] - PRIME[limb_index] - borrow
			if difference < 0:
				difference += 1 << LIMB_BITS
				borrow = 1
			else:
				borrow = 0
			result[limb_index] = difference
	return result


## Reports whether the value is not smaller than the prime.
static func _is_at_least_prime(limbs: PackedInt64Array) -> bool:
	for limb_index: int in range(LIMB_COUNT - 1, -1, -1):
		if limbs[limb_index] > PRIME[limb_index]:
			return true
		if limbs[limb_index] < PRIME[limb_index]:
			return false
	return true


## Inverts a field element with the exponent p - 2.
static func _invert(a: PackedInt64Array) -> PackedInt64Array:
	var result: PackedInt64Array = _u_coordinate(1)
	var started: bool = false
	# The exponent is a big endian byte string, so it is read from the
	# most significant byte to the least significant one.
	for byte_index: int in range(INVERSION_EXPONENT.size()):
		var byte_value: int = INVERSION_EXPONENT[byte_index]
		for bit_index: int in range(7, -1, -1):
			var bit: int = (byte_value >> bit_index) & 1
			if started:
				result = _multiply(result, result)
			if bit == 1:
				if started:
					result = _multiply(result, a)
				else:
					result = a
					started = true
	return result


## Runs the Montgomery ladder of RFC 7748 and returns the shared point.
##
## The ladder walks the bits of the scalar from the top, and it keeps the
## result in the field, so every step is a handful of multiplications.
static func _ladder(
	scalar: PackedByteArray,
	u: PackedInt64Array,
) -> PackedInt64Array:
	var x1: PackedInt64Array = u
	var x2: PackedInt64Array = _u_coordinate(1)
	var z2: PackedInt64Array = _u_coordinate(0)
	var x3: PackedInt64Array = u
	var z3: PackedInt64Array = _u_coordinate(1)
	var swap: int = 0

	for bit_index: int in range(254, -1, -1):
		var scalar_bit: int = (scalar[bit_index >> 3] >> (bit_index & 7)) & 1
		swap ^= scalar_bit
		if swap == 1:
			var swap_x: PackedInt64Array = x2
			x2 = x3
			x3 = swap_x
			var swap_z: PackedInt64Array = z2
			z2 = z3
			z3 = swap_z
		swap = scalar_bit

		var a: PackedInt64Array = _add(x2, z2)
		var aa: PackedInt64Array = _multiply(a, a)
		var b: PackedInt64Array = _subtract(x2, z2)
		var bb: PackedInt64Array = _multiply(b, b)
		var e: PackedInt64Array = _subtract(aa, bb)
		var c: PackedInt64Array = _add(x3, z3)
		var d: PackedInt64Array = _subtract(x3, z3)
		var da: PackedInt64Array = _multiply(d, a)
		var cb: PackedInt64Array = _multiply(c, b)
		var sum: PackedInt64Array = _add(da, cb)
		var difference: PackedInt64Array = _subtract(da, cb)
		x3 = _multiply(sum, sum)
		z3 = _multiply(x1, _multiply(difference, difference))
		x2 = _multiply(aa, bb)
		var a24e: PackedInt64Array = _reduce_any(_multiply_small(e, CURVE_A24))
		z2 = _multiply(e, _add(aa, a24e))

	if swap == 1:
		var swap_x: PackedInt64Array = x2
		x2 = x3
		x3 = swap_x
		var swap_z: PackedInt64Array = z2
		z2 = z3
		z3 = swap_z

	return _multiply(x2, _invert(z2))
