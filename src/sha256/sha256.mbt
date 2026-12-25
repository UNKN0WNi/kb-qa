///|
/// Self-contained SHA-256 used for content hashes, manifest hashes and cassette keys.
/// Implemented with UInt32 arithmetic only so native / js / wasm-gc produce identical
/// hexadecimal digests.

///|
fn rotr(x : UInt32, n : Int) -> UInt32 {
  let n = n & 31
  if n == 0 {
    x
  } else {
    (x >> n) | (x << (32 - n))
  }
}

///|
let k : FixedArray[UInt32] = [
  0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U,
  0x923f82a4U, 0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U,
  0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U,
  0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
  0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U,
  0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U,
  0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
  0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U,
  0x19a4c116U, 0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU,
  0x5b9cca4fU, 0x682e6ff3U, 0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U,
  0x90befffaU, 0xa4506cebU, 0xbef9a3f7U, 0xc67178f2U,
]

///|
fn hex_nibble(n : Int) -> Char {
  if n < 10 {
    Int::unsafe_to_char(48 + n)
  } else {
    Int::unsafe_to_char(87 + n)
  }
}

///|
/// Returns the SHA-256 digest of `data` as 64 lowercase hexadecimal characters.
pub fn sha256_hex_bytes(data : Bytes) -> String {
  let len = data.length()
  // Padding: message + 0x80 + zeros + 8-byte big-endian bit length.
  let mut padded_len = len + 1
  while padded_len % 64 != 56 {
    padded_len += 1
  }
  padded_len += 8
  let buf : Array[Byte] = Array::make(padded_len, b'\x00')
  for i in 0..<len {
    buf[i] = data[i]
  }
  buf[len] = b'\x80'
  let byte_len_u = len.reinterpret_as_uint()
  let bit_lo = byte_len_u << 3
  let bit_hi = byte_len_u >> 29
  let tail = padded_len - 8
  buf[tail] = (bit_hi >> 24).to_byte()
  buf[tail + 1] = (bit_hi >> 16).to_byte()
  buf[tail + 2] = (bit_hi >> 8).to_byte()
  buf[tail + 3] = bit_hi.to_byte()
  buf[tail + 4] = (bit_lo >> 24).to_byte()
  buf[tail + 5] = (bit_lo >> 16).to_byte()
  buf[tail + 6] = (bit_lo >> 8).to_byte()
  buf[tail + 7] = bit_lo.to_byte()
  let mut h0 : UInt32 = 0x6a09e667U
  let mut h1 : UInt32 = 0xbb67ae85U
  let mut h2 : UInt32 = 0x3c6ef372U
  let mut h3 : UInt32 = 0xa54ff53aU
  let mut h4 : UInt32 = 0x510e527fU
  let mut h5 : UInt32 = 0x9b05688cU
  let mut h6 : UInt32 = 0x1f83d9abU
  let mut h7 : UInt32 = 0x5be0cd19U
  let w : Array[UInt32] = Array::make(64, 0U)
  let blocks = padded_len / 64
  for b in 0..<blocks {
    let off = b * 64
    for i in 0..<16 {
      let j = off + i * 4
      let b0 = buf[j].to_int().reinterpret_as_uint()
      let b1 = buf[j + 1].to_int().reinterpret_as_uint()
      let b2 = buf[j + 2].to_int().reinterpret_as_uint()
      let b3 = buf[j + 3].to_int().reinterpret_as_uint()
      w[i] = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
    }
    for i in 16..<64 {
      let x = w[i - 15]
      let y = w[i - 2]
      let s0 = rotr(x, 7) ^ rotr(x, 18) ^ (x >> 3)
      let s1 = rotr(y, 17) ^ rotr(y, 19) ^ (y >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }
    let mut a = h0
    let mut bb = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut hh = h7
    for i in 0..<64 {
      let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = hh + s1 + ch + k[i] + w[i]
      let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
      let maj = (a & bb) ^ (a & c) ^ (bb & c)
      let temp2 = s0 + maj
      hh = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = bb
      bb = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + bb
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + hh
  }
  let words = [h0, h1, h2, h3, h4, h5, h6, h7]
  let sb = StringBuilder()
  for word in words {
    for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
      let nibble = ((word >> shift) & 0xFU).reinterpret_as_int()
      sb.write_char(hex_nibble(nibble))
    }
  }
  sb.to_string()
}

///|
pub fn sha256_hex_string(s : String) -> String {
  sha256_hex_bytes(@utf8.encode(s))
}

///|
/// First 8 lowercase hex characters of SHA-256 over UTF-8 text.
pub fn sha8_string(s : String) -> String {
  let full = sha256_hex_string(s)
  full[:8].to_owned()
}

///|
pub fn module_summary() -> String {
  "sha256: pure MoonBit SHA-256 (cross-target deterministic)"
}

///|
test "sha256 known vectors" {
  assert_eq(
    sha256_hex_string(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    sha256_hex_string("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    sha256_hex_string("hello"),
    "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
  )
  assert_eq(
    sha256_hex_string("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
  assert_eq(sha8_string("abc"), "ba7816bf")
}

///|
test "sha256 handles blocks longer than 55 bytes and utf8" {
  let long = "a".repeat(1000)
  assert_eq(
    sha256_hex_string(long),
    "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
  )
  // UTF-8 encoding of 中文 is 6 bytes.
  assert_eq(
    sha256_hex_string("中文"),
    "72726d8818f693066ceb69afa364218b692e62ea92b385782363780f47529c21",
  )
}
