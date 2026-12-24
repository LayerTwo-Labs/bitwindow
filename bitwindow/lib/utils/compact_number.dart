/// [sats] as is up to four digits, else in scientific notation: 54321 is "5.43e4".
String compactSats(int sats) {
  if (sats.abs() < 10000) {
    return '$sats';
  }
  final [mantissa, exponent] = sats.toStringAsExponential(2).split('e+');
  return '${mantissa}e$exponent';
}

/// [value] with a comma between each group of three digits: 987499 is "987,499".
String withCommas(int value) {
  final digits = value.abs().toString();
  final grouped = digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return value < 0 ? '-$grouped' : grouped;
}
