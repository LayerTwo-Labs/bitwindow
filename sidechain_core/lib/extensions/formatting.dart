import 'package:intl/intl.dart';

final _dateFormats = <(String, String), DateFormat>{};

DateFormat _dateFormat(String pattern) {
  final locale = Intl.getCurrentLocale();
  return _dateFormats.putIfAbsent((pattern, locale), () => DateFormat(pattern, locale));
}

/// The local day of [time]: "Today", "Yesterday", "Oct 31", or "Oct 31 2025" in another year.
String formatDay(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final at = now ?? DateTime.now();
  final day = DateTime(local.year, local.month, local.day);
  if (day == DateTime(at.year, at.month, at.day)) {
    return 'Today';
  }
  if (day == DateTime(at.year, at.month, at.day - 1)) {
    return 'Yesterday';
  }
  return _dateFormat(local.year == at.year ? 'MMM d' : 'MMM d yyyy').format(local);
}

/// The local clock of [time], as 21:37.
String formatClock(DateTime time) => _dateFormat('HH:mm').format(time.toLocal());

/// The local day and clock of [time], such as "Today 21:37" or "Oct 31 21:37".
String formatTime(DateTime time, {DateTime? now}) => '${formatDay(time, now: now)} ${formatClock(time)}';

/// A USD amount: cents under \$1000, whole dollars from \$1000.
String formatUsd(double usd) {
  if (usd.abs() < 1000) {
    return '\$${usd.toStringAsFixed(2)}';
  }
  return '\$${formatWithThousandSpacers(usd.round())}';
}

String formatWithThousandSpacers(dynamic value) {
  String stringValue = value.toString();
  return stringValue.replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (Match m) => '${m[1]} ',
  );
}

/// Renders a download size in a unit that fits the magnitude. The orchestrator
/// reports progress in megabytes, so [valueMB] is in megabytes; this picks
/// KB / MB / GB based on size and rounds to a sensible number of decimals.
String formatDataSizeFromMB(num valueMB) {
  if (valueMB < 0) {
    return '';
  }
  if (valueMB < 1) {
    final kb = valueMB * 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }
  if (valueMB < 1024) {
    final fixed = valueMB < 10 ? valueMB.toStringAsFixed(1) : valueMB.toStringAsFixed(0);
    return '$fixed MB';
  }
  final gb = valueMB / 1024;
  return '${gb.toStringAsFixed(2)} GB';
}
