import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// [sats] in the display unit, with no unit.
String walletAmountText(int sats) {
  final formatter = GetIt.I<FormatterProvider>();
  return formatter.formatSats(sats).replaceAll(' ${formatter.currentUnit.symbol}', '');
}

/// The unit line under an amount in a table row.
String walletUnitText() => GetIt.I<FormatterProvider>().currentUnit.symbol;

/// [net] sats with its sign, as the history shows an amount.
String signedAmount(int net, String Function(int sats) format) =>
    '${net > 0
        ? '+'
        : net < 0
        ? '-'
        : ''}${format(net.abs())}';

String blocksText(int blocks) => '${formatWithThousandSpacers(blocks)} block${blocks == 1 ? '' : 's'}';

/// The heading of the rows of a chain that records no time.
const String noTimeGroup = 'No Date';

/// The group heading of a row from [time]: Today, Yesterday, or the month.
String activityGroup(DateTime? time, DateTime now) {
  if (time == null) {
    return 'Today';
  }
  final day = DateTime.utc(time.year, time.month, time.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  if (days <= 0) {
    return 'Today';
  }
  if (days == 1) {
    return 'Yesterday';
  }
  return DateFormat(time.year == now.year ? 'MMMM' : 'MMMM yyyy').format(time);
}

/// What a transaction that changed the balance by [net] pays to others, or what it brings in. A transaction that
/// only pays its [fee] shows the fee.
int paidSats(int net, int fee) => net >= 0 || -net <= fee ? net.abs() : -net - fee;

/// The fee that the wallet paid for [tx], in sats. The sender pays the fee of an incoming transaction.
int ownFeeSats(CoreTransaction tx) => tx.amount < 0 ? btcToSatoshi(tx.fee).abs() : 0;

/// The colour of [type], or null for the theme icon colour.
Color? chainColor(BinaryType type) => switch (type) {
  BinaryType.BINARY_TYPE_THUNDER => const Color(0xFF5C25AB),
  BinaryType.BINARY_TYPE_BITNAMES => const Color(0xFFBA9131),
  BinaryType.BINARY_TYPE_BITNAMES2 => const Color(0xFFBA9131),
  BinaryType.BINARY_TYPE_BITASSETS => const Color(0xFFA52201),
  BinaryType.BINARY_TYPE_TRUTHCOIN => const Color(0xFF6D7D8C),
  BinaryType.BINARY_TYPE_ZSIDE => const Color(0xFF3DBCAF),
  BinaryType.BINARY_TYPE_PHOTON => const Color(0xFF64C6F1),
  BinaryType.BINARY_TYPE_COINSHIFT => const Color(0xFFE11D48),
  BinaryType.BINARY_TYPE_SIDEPOT => const Color(0xFF16A34A),
  _ => null,
};

/// The colour of the chain in [slot], for the large circle of a receipt.
Color slotColor(BuildContext context, int? slot) {
  final chain = slot == null ? null : Sidechain.fromSlot(slot);
  return (chain == null ? null : chainColor(chain.type)) ?? SailTheme.of(context).colors.orange;
}

/// The time of a row in the group [activityGroup] of [now]: the clock of today and yesterday, else the day.
String activityTime(DateTime time, DateTime now) => const {'Today', 'Yesterday'}.contains(activityGroup(time, now))
    ? formatClock(time)
    : DateFormat(time.year == now.year ? 'd MMMM' : 'd MMMM yyyy').format(time);

/// What the sidechain transaction [tx] did.
String chainTransactionTitle(CoreTransaction tx) => tx.comment.isNotEmpty
    ? tx.comment
    : tx.category == 'deposit'
    ? 'Deposit from ${activeTicker.name}'
    : tx.category == 'withdrawal'
    ? 'Withdrawal to ${activeTicker.name}'
    : tx.amount < 0
    ? 'Sent'
    : 'Received';

/// The state that a row of [tx] shows in place of its time, or null.
String? chainTransactionState(CoreTransaction tx) => tx.confirmations == 0
    ? 'Unconfirmed'
    : tx.blocktime == 0
    ? blocksText(tx.confirmations)
    : null;

/// Null when the chain records no time.
DateTime? chainTransactionTime(CoreTransaction tx) =>
    tx.blocktime == 0 ? null : DateTime.fromMillisecondsSinceEpoch(tx.blocktime * 1000);
