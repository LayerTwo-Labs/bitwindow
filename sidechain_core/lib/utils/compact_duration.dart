const _units = [('y', 365 * 86400), ('w', 7 * 86400), ('d', 86400), ('h', 3600), ('m', 60), ('s', 1)];

/// [d] in its two largest units, such as `45s`, `14m14s`, `3h05m` or `5w`.
String compactDuration(Duration d) {
  final seconds = d.inSeconds;
  if (seconds <= 0) {
    return '0s';
  }
  var i = _units.indexWhere((u) => seconds >= u.$2);
  final (name, size) = _units[i];
  final head = '${seconds ~/ size}$name';
  if (++i == _units.length) {
    return head;
  }
  final (subName, subSize) = _units[i];
  final sub = seconds % size ~/ subSize;
  if (sub == 0) {
    return head;
  }
  final width = '${size ~/ subSize - 1}'.length;
  return '$head${'$sub'.padLeft(width, '0')}$subName';
}
