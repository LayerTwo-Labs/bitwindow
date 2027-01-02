/// The order of the ristretto255 group.
final BigInt ristrettoOrder = (BigInt.one << 252) + BigInt.parse('27742317777372353535851937790883648493');

final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
final BigInt _d = (-BigInt.from(121665) * BigInt.from(121666).modInverse(_p)) % _p;
final BigInt _sqrtM1 = BigInt.two.modPow((_p - BigInt.one) >> 2, _p);
final BigInt _invSqrtAMinusD = _inverseSqrt((-BigInt.one - _d) % _p);

final _Point _base = () {
  final y = (BigInt.from(4) * BigInt.from(5).modInverse(_p)) % _p;
  final x = (((y * y - BigInt.one) % _p) * _inverseSqrt(((y * y - BigInt.one) * (_d * y * y + BigInt.one)) % _p)) % _p;
  return _Point(_abs(x), y, BigInt.one, (_abs(x) * y) % _p);
}();

/// The 32 bytes of the ristretto255 public key of [secret] (RFC 9496).
List<int> ristrettoPublicKey(BigInt secret) {
  var sum = _Point(BigInt.zero, BigInt.one, BigInt.one, BigInt.zero);
  for (var bit = secret.bitLength - 1; bit >= 0; bit--) {
    sum = sum + sum;
    if ((secret >> bit).isOdd) {
      sum = sum + _base;
    }
  }
  return sum.encode();
}

/// [n] in 32 little-endian bytes.
List<int> littleEndian32(BigInt n) => [for (var i = 0; i < 32; i++) ((n >> (8 * i)) & BigInt.from(0xff)).toInt()];

/// The even one of [n] and -[n].
BigInt _abs(BigInt n) => n.isOdd ? _p - n : n;

/// The even inverse square root of [n], which is a nonzero square.
BigInt _inverseSqrt(BigInt n) {
  final n3 = (n * n * n) % _p;
  final root = (n3 * ((n3 * n3 * n) % _p).modPow((_p - BigInt.from(5)) >> 3, _p)) % _p;
  final check = (n * root * root) % _p;
  return _abs(check == BigInt.one ? root : (root * _sqrtM1) % _p);
}

/// A point of edwards25519 in extended coordinates.
class _Point {
  final BigInt x;
  final BigInt y;
  final BigInt z;
  final BigInt t;

  const _Point(this.x, this.y, this.z, this.t);

  _Point operator +(_Point other) {
    final a = (y - x) * (other.y - other.x) % _p;
    final b = (y + x) * (other.y + other.x) % _p;
    final c = BigInt.two * _d * t * other.t % _p;
    final d = BigInt.two * z * other.z % _p;
    final e = b - a;
    final f = d - c;
    final g = d + c;
    final h = b + a;
    return _Point(e * f % _p, g * h % _p, f * g % _p, e * h % _p);
  }

  /// RFC 9496, section 4.3.2.
  List<int> encode() {
    final u1 = (z + y) * (z - y) % _p;
    final u2 = x * y % _p;
    final square = u1 * u2 * u2 % _p;
    final inverse = square == BigInt.zero ? BigInt.zero : _inverseSqrt(square);
    final den1 = inverse * u1 % _p;
    final den2 = inverse * u2 % _p;
    final zInverse = den1 * den2 * t % _p;
    final rotate = (t * zInverse % _p).isOdd;
    final px = rotate ? y * _sqrtM1 % _p : x;
    final py = rotate ? x * _sqrtM1 % _p : y;
    final den = rotate ? den1 * _invSqrtAMinusD % _p : den2;
    final signedY = (px * zInverse % _p).isOdd ? -py : py;
    return littleEndian32(_abs(den * (z - signedY) % _p));
  }
}
