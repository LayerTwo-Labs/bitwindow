import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/providers/zside_provider.dart';

const lowestCastValueSats = 1;
const maxCastFactor = 42;

/// The weekday a bill of 2^(powerOf-1) sats broadcasts on: 1 sat Saturday, 2 Friday, … 64 Sunday, then again.
int billWeekday(int powerOf) => const [
  DateTime.saturday,
  DateTime.friday,
  DateTime.thursday,
  DateTime.wednesday,
  DateTime.tuesday,
  DateTime.monday,
  DateTime.sunday,
][(powerOf - 1) % 7];

const billDayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The name of the weekday a bill of [powerOf] broadcasts on.
String billDayName(int powerOf) => billDayNames[billWeekday(powerOf) - 1];

/// Up to 4 bills that [sats] pays for with [feeSats] on each deshield, largest first, as powerOf values.
/// Each bill is above the fee.
List<int> billsForAmount(int sats, int feeSats) {
  final bills = <int>[];
  var left = sats;
  while (bills.length < 4 && left > feeSats) {
    final powerOf = min((left - feeSats).bitLength, maxCastFactor);
    final bill = 1 << (powerOf - 1);
    if (bill <= feeSats) {
      break;
    }
    bills.add(powerOf);
    left -= bill + feeSats;
  }
  return bills;
}

class PendingCastBill {
  static final _rng = Random.secure();

  int powerOf;

  VoidCallback executeAction;
  late DateTime executeTime;
  late Duration executeIn;

  num get castAmount => satoshiToBTC(lowestCastValueSats << (powerOf - 1));
  List<PendingDeshield> pendingShields = [];

  PendingCastBill({
    required this.powerOf,
    required this.executeAction,
  }) {
    DateTime now = DateTime.now().toUtc();
    executeTime = DateTime.utc(now.year, now.month, now.day + 1);

    final weekday = billWeekday(powerOf);

    while (executeTime.weekday != weekday) {
      executeTime = executeTime.add(const Duration(days: 1));
    }
    // Uniformly random moment within that UTC day.
    executeTime = executeTime.add(Duration(milliseconds: _rng.nextInt(Duration.millisecondsPerDay)));

    executeIn = now.durationUntil(executeTime);

    Timer(executeIn, executeAction);
  }

  void addPendingShield(PendingDeshield newPending) {
    Logger log = GetIt.I.get<Logger>();
    log.i('added pending cast amount=${newPending.amount} powerOf=$powerOf executedAt=$executeTime');

    pendingShields.add(newPending);
  }
}

class PendingDeshield {
  int pow;
  ShieldedUTXO fromUTXO;

  double get amount {
    var amountSats = 1;

    for (int i = 1; i < pow; i++) {
      amountSats = amountSats * 2;
    }

    return satoshiToBTC(amountSats);
  }

  PendingDeshield({
    required this.pow,
    required this.fromUTXO,
  });
}

class CastProvider extends ChangeNotifier {
  ZSideProvider get _zsideProvider => GetIt.I.get<ZSideProvider>();
  ZSideRPC get _rpc => GetIt.I.get<ZSideRPC>();
  Logger get log => GetIt.I.get<Logger>();
  double get castFee => _zsideProvider.sideFee * _rpc.numUTXOsPerCast;

  double autoMeltUTXOsOfSize = 0.0;

  List<PendingCastBill> futureCasts = List.filled(
    maxCastFactor + 1,
    PendingCastBill(
      powerOf: 1,
      executeAction: () => {},
    ),
  );

  CastProvider() {
    for (int i = 1; i <= maxCastFactor; i++) {
      final newBill = PendingCastBill(
        powerOf: i,
        executeAction: () => unawaited(executeCast(i)),
      );

      futureCasts[i] = newBill;
    }

    _zsideProvider.addListener(_checkAutoMelt);
  }

  void _checkAutoMelt() {
    final privateUTXOs = _zsideProvider.privateTransactions;

    for (final utxo in privateUTXOs) {
      if (utxo.amount == 0) {
        continue;
      }

      if (utxo.confirmations >= 1 && utxo.amount == autoMeltUTXOsOfSize) {
        // the user is in auto mode, and their melted utxos finally
        // got confirmed, we should cast it!

        final bills = findBillsForAmount(utxo);
        if (bills == null) {
          // too small or iconsequential to be casted
          autoMeltUTXOsOfSize = 0.0;
          continue;
        }

        addPendingUTXO(bills, utxo: utxo);
        // reset, so newer utxos are not casted
        autoMeltUTXOsOfSize = 0.0;
      }
    }
  }

  /// Deshields every pending cast of [powerOf], then schedules the next one. The first failure stops the cast.
  @visibleForTesting
  Future<void> executeCast(int powerOf) async {
    final bill = futureCasts[powerOf];
    log.t('executing powerOf=$powerOf with amount=${bill.castAmount}');

    for (final pending in [...bill.pendingShields]) {
      if (!bill.pendingShields.remove(pending)) {
        break;
      }
      try {
        final txid = await _rpc.deshield(pending.fromUTXO, pending.amount);
        log.i('casted utxo=${pending.fromUTXO.amount} pow=$powerOf txid=$txid');
      } catch (error) {
        log.e('could not cast pow=$powerOf: $error');
        bill.pendingShields.clear();
        GetIt.I.get<NotificationProvider>().add(
          title: 'Cast stopped',
          content: 'Could not deshield ${pending.amount} BTC: $error',
          dialogType: DialogType.error,
        );
        break;
      }
    }

    futureCasts[powerOf] = PendingCastBill(
      powerOf: powerOf,
      executeAction: () => unawaited(executeCast(powerOf)),
    )..pendingShields.addAll(bill.pendingShields);
    notifyListeners();
    await _zsideProvider.fetch();
  }

  /// Every scheduled deshield, soonest first.
  List<(PendingCastBill, PendingDeshield)> get scheduled => [
    for (final bill in futureCasts.skip(1).toList()..sort((a, b) => a.executeTime.compareTo(b.executeTime)))
      for (final pending in bill.pendingShields) (bill, pending),
  ];

  /// Drops every scheduled deshield.
  void cancelAll() {
    for (final bill in futureCasts) {
      bill.pendingShields.clear();
    }
    notifyListeners();
  }

  void castWhenMeltCompleted(double meltAmount) {
    autoMeltUTXOsOfSize = meltAmount;
  }

  List<PendingDeshield>? findBillsForAmount(ShieldedUTXO utxo) {
    final amount = utxo.amount - castFee;
    if (amount <= 0) {
      return null;
    }

    List<PendingDeshield> pendingShields = [];
    var nextAmountSats = btcToSatoshi(amount);

    for (int i = 0; i < 4; i++) {
      // we want to find 4 bills!
      final (billAmount, powerOf) = findMaxBill(nextAmountSats, 1, 1);

      nextAmountSats = nextAmountSats - billAmount;

      final pending = PendingDeshield(
        fromUTXO: utxo,
        pow: powerOf,
      );

      log.d(
        'found fitting bill amount=$billAmount powerOf=$powerOf',
      );

      pendingShields.add(pending);
    }
    return pendingShields;
  }

  // finds the next highest factor of two that does not exceed maxAmountSats
  (int, int) findMaxBill(int maxAmountSats, int currentAmountSats, int currentMultiple) {
    final newAmountSats = currentAmountSats * 2;

    if (newAmountSats >= maxAmountSats) {
      return (currentAmountSats, currentMultiple);
    }

    return findMaxBill(maxAmountSats, newAmountSats, currentMultiple + 1);
  }

  void addPendingUTXO(
    List<PendingDeshield> newPendingBills, {
    required ShieldedUTXO utxo,
  }) {
    for (final newPending in newPendingBills) {
      // extract current bills
      final bill = futureCasts[newPending.pow];

      // create new pending deshield
      final deshield = PendingDeshield(
        fromUTXO: utxo,
        pow: newPending.pow,
      );
      bill.addPendingShield(deshield);

      // add existing+new bundle to future casts
      futureCasts[newPending.pow] = bill;
    }

    notifyListeners();
  }
}

extension DateTimeExtensions on DateTime {
  Duration durationUntil(DateTime futureTime) {
    return futureTime.difference(this);
  }
}
