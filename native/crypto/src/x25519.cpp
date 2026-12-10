#include "x25519.h"

#include <cstring>

namespace mmorpg3d {
namespace crypto {

namespace {

/// The number of the limbs of a field element.
///
/// A limb holds 16 bits, and the sixteen of them hold the 256 bits of a
/// number of the field of the curve. The limbs are the same as the limbs of
/// the GDScript implementation of the protocol, so both implementations
/// produce the same bytes for the same input.
constexpr int FIELD_LIMBS = 16;

/// The largest number of the limbs of a buffer of the arithmetic.
///
/// A product of two field elements has 32 limbs, and the reduction of the
/// product can grow it a little further, so the buffer is bigger than the
/// field element itself.
constexpr int LIMB_CAPACITY = 44;

constexpr uint64_t LIMB_MASK = 0xFFFF;
constexpr uint64_t TOP_LIMB_MASK = 0x7FFF;

/// The prime of the curve, p = 2^255 - 19, in limbs of 16 bits.
const uint64_t PRIME[FIELD_LIMBS] = {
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
};

/// The constant a24 of the curve, (486662 - 2) / 4.
constexpr uint64_t CURVE_A24 = 121665;

/// The u coordinate of the base point of the curve.
constexpr uint64_t BASE_POINT_U = 9;

/// The number of the rounds of the reduction.
///
/// The reduction of a product of two field elements needs three rounds, and
/// the other rounds make the number of the rounds the same for every value,
/// so the time of the arithmetic does not depend on the secret of the
/// exchange.
constexpr int REDUCTION_ROUNDS = 8;


/// A number of the field of the curve, written as limbs of 16 bits.
struct Limbs {
	uint64_t value[LIMB_CAPACITY];
	int size;
};


/// Fills a buffer with zeroes.
inline void limbs_clear(Limbs &r_result, int p_size) {
	r_result.size = p_size;
	for (int index = 0; index < p_size; index++) {
		r_result.value[index] = 0;
	}
}

/// Builds the u coordinate of a small number.
inline void limbs_small(Limbs &r_result, uint64_t p_value) {
	limbs_clear(r_result, FIELD_LIMBS);
	r_result.value[0] = p_value;
}

/// Reads a field element from 32 little endian bytes.
///
/// The most significant bit of the last byte is ignored, because the
/// function of RFC 7748 accepts every 32 byte string as a coordinate.
inline void limbs_from_bytes(Limbs &r_result, const uint8_t *p_bytes) {
	limbs_clear(r_result, FIELD_LIMBS);
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		uint64_t value = 0;
		for (int byte_index = 0; byte_index < 2; byte_index++) {
			value |= static_cast<uint64_t>(p_bytes[limb_index * 2 + byte_index])
					<< (8 * byte_index);
		}
		r_result.value[limb_index] = value;
	}
	r_result.value[FIELD_LIMBS - 1] &= TOP_LIMB_MASK;
}

/// Writes a field element as 32 little endian bytes.
///
/// The value is a canonical number of the field, so the bytes are the same
/// for every implementation.
inline void limbs_to_bytes(uint8_t *p_bytes, const Limbs &p_value) {
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		p_bytes[limb_index * 2] = static_cast<uint8_t>(p_value.value[limb_index] & 0xFF);
		p_bytes[limb_index * 2 + 1] = static_cast<uint8_t>((p_value.value[limb_index] >> 8) & 0xFF);
	}
	p_bytes[31] &= 127;
}

/// Subtracts a limb from a limb with the borrow of the step before.
///
/// The borrow is taken from the top bit of the difference, so the time of
/// the subtraction does not depend on the values that are subtracted.
inline uint64_t limbs_subtract_limb(
	uint64_t p_left,
	uint64_t p_right,
	uint64_t p_borrow,
	uint64_t &r_borrow
) {
	const uint64_t difference = p_left - p_right - p_borrow;
	const uint64_t underflow = (difference >> 63) & 1;
	r_borrow = underflow;
	return difference + (underflow << 16);
}

/// Adds two numbers that are written as limbs.
inline void limbs_add_arrays(Limbs &r_result, const Limbs &p_left, const Limbs &p_right) {
	const int length = (p_left.size > p_right.size) ? p_left.size : p_right.size;
	limbs_clear(r_result, length);
	uint64_t carry = 0;
	for (int limb_index = 0; limb_index < length; limb_index++) {
		const uint64_t left = (limb_index < p_left.size) ? p_left.value[limb_index] : 0;
		const uint64_t right = (limb_index < p_right.size) ? p_right.value[limb_index] : 0;
		const uint64_t value = left + right + carry;
		r_result.value[limb_index] = value & LIMB_MASK;
		carry = value >> 16;
	}
	// The carry is written even when it is zero, and the size of the result
	// is built from the carry, so the time of the addition does not depend
	// on the values that are added.
	r_result.value[length] = carry;
	r_result.size = length + static_cast<int>(carry);
}

/// Propagates the carries of a number into its limbs.
inline void limbs_normalize(Limbs &r_result, const Limbs &p_value) {
	limbs_clear(r_result, p_value.size);
	uint64_t carry = 0;
	for (int limb_index = 0; limb_index < p_value.size; limb_index++) {
		const uint64_t value = p_value.value[limb_index] + carry;
		r_result.value[limb_index] = value & LIMB_MASK;
		carry = value >> 16;
	}
	// The carry is written even when it is zero, and the size of the result
	// is built from the carry, so the time of the function does not depend
	// on the value that is normalized.
	r_result.value[p_value.size] = carry;
	r_result.size = p_value.size + static_cast<int>(carry);
}

/// Multiplies a number with a small factor.
inline void limbs_multiply_small(Limbs &r_result, const Limbs &p_value, uint64_t p_factor) {
	limbs_clear(r_result, p_value.size);
	uint64_t carry = 0;
	for (int limb_index = 0; limb_index < p_value.size; limb_index++) {
		const uint64_t value = p_value.value[limb_index] * p_factor + carry;
		r_result.value[limb_index] = value & LIMB_MASK;
		carry = value >> 16;
	}
	// The carry of the last limb can be bigger than one, so the size of the
	// result grows by one limb when the carry is not zero. The mask of the
	// growth is built with arithmetic, so the time of the function does not
	// depend on the value that is multiplied.
	const uint64_t grows = (carry | (~carry + 1)) >> 63;
	r_result.value[p_value.size] = carry;
	r_result.size = p_value.size + static_cast<int>(grows & 1);
}

/// Folds the part of a number that is above 2^255 back into it.
///
/// The number is written as low + 2^255 * high, and 2^255 is 19 modulo the
/// prime, so the folded number is low + 19 * high.
inline void limbs_fold_once(Limbs &r_result, const Limbs &p_value) {
	Limbs low;
	limbs_clear(low, FIELD_LIMBS);
	const int copied = (p_value.size < FIELD_LIMBS) ? p_value.size : FIELD_LIMBS;
	for (int limb_index = 0; limb_index < copied; limb_index++) {
		low.value[limb_index] = p_value.value[limb_index];
	}

	uint64_t top_bit = 0;
	if (p_value.size > FIELD_LIMBS - 1) {
		top_bit = (p_value.value[FIELD_LIMBS - 1] >> 15) & 1;
	}
	low.value[FIELD_LIMBS - 1] &= TOP_LIMB_MASK;

	// The high part is twice the limbs above the 256th bit plus the bit 255.
	Limbs high;
	limbs_clear(high, 0);
	uint64_t carry = top_bit;
	for (int limb_index = FIELD_LIMBS; limb_index < p_value.size; limb_index++) {
		const uint64_t value = p_value.value[limb_index] * 2 + carry;
		high.value[high.size] = value & LIMB_MASK;
		high.size++;
		carry = value >> 16;
	}
	// The carry is written even when it is zero, and the size of the high
	// part is built from the carry, so the time of the folding does not
	// depend on the value that is folded.
	high.value[high.size] = carry;
	high.size += static_cast<int>(carry);

	Limbs scaled;
	limbs_multiply_small(scaled, high, 19);
	Limbs sum;
	limbs_add_arrays(sum, low, scaled);
	limbs_normalize(r_result, sum);
}

/// Subtracts the prime from a number when the number is not smaller than it.
///
/// The choice is made with a mask and not with a branch, so the time of the
/// reduction does not depend on the value that is reduced. The subtraction
/// of a number that is smaller than the prime borrows, so the number stays
/// as it is.
inline void limbs_subtract_prime_masked(Limbs &r_value) {
	uint64_t difference[FIELD_LIMBS];
	uint64_t borrow = 0;
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		uint64_t next_borrow = 0;
		difference[limb_index] = limbs_subtract_limb(
				r_value.value[limb_index],
				PRIME[limb_index],
				borrow,
				next_borrow
		);
		borrow = next_borrow;
	}
	// The mask is all ones when the number was not smaller than the prime,
	// so the difference is kept only when the subtraction did not borrow.
	const uint64_t mask = (uint64_t)0 - (borrow ^ 1);
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		r_value.value[limb_index] =
				(r_value.value[limb_index] & ~mask) | (difference[limb_index] & mask);
	}
}

/// Brings a number back into the range [0, p).
inline void limbs_reduce_any(Limbs &r_result, const Limbs &p_value) {
	Limbs value = p_value;
	for (int round = 0; round < REDUCTION_ROUNDS; round++) {
		Limbs folded;
		limbs_fold_once(folded, value);
		value = folded;
	}

	Limbs result;
	limbs_clear(result, FIELD_LIMBS);
	const int copied = (value.size < FIELD_LIMBS) ? value.size : FIELD_LIMBS;
	for (int limb_index = 0; limb_index < copied; limb_index++) {
		result.value[limb_index] = value.value[limb_index];
	}

	// The prime is subtracted while the number is bigger than the prime.
	// The number is smaller than 2^256 after the rounds of the folding, and
	// the prime is 2^255 - 19, so three subtractions are enough. The
	// subtraction is masked, so the number of the subtractions does not
	// depend on the value that is reduced.
	for (int round = 0; round < 3; round++) {
		limbs_subtract_prime_masked(result);
	}
	r_result = result;
}

/// Adds two canonical field elements.
inline void limbs_add(Limbs &r_result, const Limbs &p_left, const Limbs &p_right) {
	Limbs sum;
	limbs_add_arrays(sum, p_left, p_right);
	limbs_reduce_any(r_result, sum);
}

/// Subtracts two canonical field elements.
///
/// The difference of two canonical values is inside (-p, p), so the prime is
/// added back when the difference is negative.
inline void limbs_subtract(Limbs &r_result, const Limbs &p_left, const Limbs &p_right) {
	Limbs difference;
	limbs_clear(difference, FIELD_LIMBS);
	uint64_t borrow = 0;
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		uint64_t next_borrow = 0;
		difference.value[limb_index] = limbs_subtract_limb(
				p_left.value[limb_index],
				p_right.value[limb_index],
				borrow,
				next_borrow
		);
		borrow = next_borrow;
	}
	// The prime is added back when the difference is negative. The mask is
	// built with arithmetic, so the time of the subtraction does not depend
	// on the values that are subtracted.
	const uint64_t mask = (uint64_t)0 - borrow;
	uint64_t carry = 0;
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		const uint64_t value =
				difference.value[limb_index] + (PRIME[limb_index] & mask) + carry;
		difference.value[limb_index] = value & LIMB_MASK;
		carry = value >> 16;
	}
	r_result = difference;
}

/// Multiplies two canonical field elements.
inline void limbs_multiply(Limbs &r_result, const Limbs &p_left, const Limbs &p_right) {
	Limbs product;
	limbs_clear(product, FIELD_LIMBS * 2);
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		const uint64_t factor = p_left.value[limb_index];
		for (int other_index = 0; other_index < FIELD_LIMBS; other_index++) {
			product.value[limb_index + other_index] += factor * p_right.value[other_index];
		}
	}
	Limbs normalized;
	limbs_normalize(normalized, product);
	limbs_reduce_any(r_result, normalized);
}

/// Squares a field element.
inline void limbs_square(Limbs &r_result, const Limbs &p_value) {
	limbs_multiply(r_result, p_value, p_value);
}

/// Inverts a field element with the exponent p - 2.
///
/// The exponent is the same for every call, so the sequence of the
/// operations does not depend on the secret of the exchange.
inline void limbs_invert(Limbs &r_result, const Limbs &p_value) {
	// The exponent is p - 2 = 2^255 - 21, written as a big endian byte
	// string.
	const uint8_t exponent[32] = {
		0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
		0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
		0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
		0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xEB,
	};

	Limbs result;
	limbs_small(result, 1);
	bool started = false;
	// The exponent is a big endian byte string, so it is read from the most
	// significant byte to the least significant one.
	for (int byte_index = 0; byte_index < 32; byte_index++) {
		const uint8_t byte_value = exponent[byte_index];
		for (int bit_index = 7; bit_index >= 0; bit_index--) {
			const uint64_t bit = (byte_value >> bit_index) & 1;
			if (started) {
				limbs_multiply(result, result, result);
			}
			if (bit == 1) {
				if (started) {
					limbs_multiply(result, result, p_value);
				} else {
					result = p_value;
					started = true;
				}
			}
		}
	}
	r_result = result;
}

/// Swaps two field elements when the mask is set.
///
/// The mask is used instead of a branch, so the time of the function does not
/// depend on the secret of the exchange.
inline void limbs_cswap(Limbs &r_left, Limbs &r_right, uint64_t p_mask) {
	for (int limb_index = 0; limb_index < FIELD_LIMBS; limb_index++) {
		const uint64_t difference = p_mask & (r_left.value[limb_index] ^ r_right.value[limb_index]);
		r_left.value[limb_index] ^= difference;
		r_right.value[limb_index] ^= difference;
	}
}

/// Runs the Montgomery ladder of RFC 7748 and returns the shared point.
inline void limbs_ladder(Limbs &r_result, const uint8_t *p_scalar, const Limbs &p_u) {
	Limbs x1 = p_u;
	Limbs x2;
	Limbs z2;
	Limbs x3 = p_u;
	Limbs z3;
	Limbs a;
	Limbs aa;
	Limbs b;
	Limbs bb;
	Limbs e;
	Limbs c;
	Limbs d;
	Limbs da;
	Limbs cb;
	Limbs sum;
	Limbs difference;
	Limbs temporary;

	limbs_small(x2, 1);
	limbs_clear(z2, FIELD_LIMBS);
	limbs_small(z3, 1);

	uint64_t swap = 0;
	for (int bit_index = 254; bit_index >= 0; bit_index--) {
		const uint64_t scalar_bit = (p_scalar[bit_index >> 3] >> (bit_index & 7)) & 1;
		swap ^= scalar_bit;
		// The mask is built with arithmetic and not with a branch, so the
		// time of the ladder does not depend on the bits of the secret.
		const uint64_t mask = (uint64_t)0 - swap;
		limbs_cswap(x2, x3, mask);
		limbs_cswap(z2, z3, mask);
		swap = scalar_bit;

		limbs_add(a, x2, z2);
		limbs_square(aa, a);
		limbs_subtract(b, x2, z2);
		limbs_square(bb, b);
		limbs_subtract(e, aa, bb);
		limbs_add(c, x3, z3);
		limbs_subtract(d, x3, z3);
		limbs_multiply(da, d, a);
		limbs_multiply(cb, c, b);
		limbs_add(sum, da, cb);
		limbs_subtract(difference, da, cb);
		limbs_square(x3, sum);
		limbs_square(temporary, difference);
		limbs_multiply(z3, x1, temporary);
		limbs_multiply(x2, aa, bb);
		Limbs a24e;
		limbs_multiply_small(a24e, e, CURVE_A24);
		limbs_reduce_any(a24e, a24e);
		limbs_add(temporary, aa, a24e);
		limbs_multiply(z2, e, temporary);
	}

	const uint64_t mask = (uint64_t)0 - swap;
	limbs_cswap(x2, x3, mask);
	limbs_cswap(z2, z3, mask);

	limbs_invert(temporary, z2);
	limbs_multiply(r_result, x2, temporary);
}

/// Clamps the scalar the way the function of RFC 7748 asks for it.
inline void clamp_scalar(uint8_t *p_scalar) {
	p_scalar[0] &= 248;
	p_scalar[31] &= 127;
	p_scalar[31] |= 64;
}

} // namespace

bool x25519_public_key(const uint8_t *p_private_key, uint8_t *p_public_key) {
	if (p_private_key == nullptr || p_public_key == nullptr) {
		return false;
	}

	uint8_t scalar[X25519_KEY_SIZE];
	memcpy(scalar, p_private_key, X25519_KEY_SIZE);
	clamp_scalar(scalar);

	Limbs base;
	limbs_small(base, BASE_POINT_U);

	Limbs result;
	limbs_ladder(result, scalar, base);
	limbs_to_bytes(p_public_key, result);
	return true;
}

bool x25519_shared_secret(
		const uint8_t *p_private_key,
		const uint8_t *p_peer_public_key,
		uint8_t *p_shared_secret
) {
	if (p_private_key == nullptr || p_peer_public_key == nullptr || p_shared_secret == nullptr) {
		return false;
	}

	uint8_t scalar[X25519_KEY_SIZE];
	memcpy(scalar, p_private_key, X25519_KEY_SIZE);
	clamp_scalar(scalar);

	Limbs peer;
	limbs_from_bytes(peer, p_peer_public_key);

	Limbs result;
	limbs_ladder(result, scalar, peer);
	limbs_to_bytes(p_shared_secret, result);

	// A shared secret of a point of a small order is the all zero secret,
	// and such a secret protects nothing.
	uint8_t combined = 0;
	for (size_t index = 0; index < X25519_KEY_SIZE; index++) {
		combined |= p_shared_secret[index];
	}
	return combined != 0;
}

} // namespace crypto
} // namespace mmorpg3d
