import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/pages/tabs/zside/zside_bill_page.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_page.dart';
import 'package:zside/pages/tabs/zside/zside_transfer_page.dart' show amountWithoutUnit;
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';

/// The Qt Melt/Cast page: the z-address, then Melt (transparent coins) and Cast (the next bills) side by side.
class ClassicMeltCastPage extends StatelessWidget {
  const ClassicMeltCastPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder.reactive(
      viewModelBuilder: () => ClassicMeltCastViewModel(),
      builder: (context, model, child) {
        final theme = SailTheme.of(context);
        final formatter = GetIt.I<FormatterProvider>();
        return QtPage(
          child: ListenableBuilder(
            listenable: formatter,
            builder: (context, child) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Frame(
                  child: SailRow(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailText.primary13('Your Z Address:'),
                      Expanded(child: SailText.primary13(model.zAddress, monospace: true)),
                      HelpButton(onPressed: () => model.zAddressHelp(context)),
                    ],
                  ),
                ),
                const SizedBox(height: SailStyleValues.padding12),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MeltCastFrame(
                              icon: SailSVGAsset.iconMelt,
                              title: 'Melt',
                              line: 'Click here to Melt ALL of your transparent Coins',
                              onTap: () => model.melt(context),
                            ),
                            const SizedBox(height: SailStyleValues.padding08),
                            SailText.primary13('Available to melt: ${formatter.formatSats(model.transparentSats)}'),
                            const SizedBox(height: SailStyleValues.padding08),
                            Expanded(
                              child: MeltCoinTable(
                                coins: model.transparentCoins,
                                onMelt: (utxo) => model.meltSingle(context, utxo),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
                        child: VerticalDivider(width: 1, thickness: 1, color: theme.colors.divider),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MeltCastFrame(
                              icon: SailSVGAsset.iconCast,
                              title: 'Cast',
                              line: 'Click here to Cast 95-100% of your z-value as 4 new Coins',
                              onTap: () => model.cast(context),
                            ),
                            const SizedBox(height: SailStyleValues.padding08),
                            SailText.primary13('Available to cast: ${formatter.formatSats(model.shieldedSats)}'),
                            const SizedBox(height: SailStyleValues.padding08),
                            SizedBox(
                              height: 190,
                              child: CastBillTable(
                                bills: model.castBills,
                                etaOf: model.billEta,
                                onCast: (powerOf) => model.castBill(context, powerOf),
                              ),
                            ),
                            const SizedBox(height: SailStyleValues.padding08),
                            _Frame(
                              child: SailColumn(
                                spacing: SailStyleValues.padding08,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const UtcClock(),
                                  SailRow(
                                    spacing: SailStyleValues.padding08,
                                    children: [
                                      SailText.primary13('Cast(s) scheduled:'),
                                      SailText.primary13('${model.scheduled.length}'),
                                      HelpButton(onPressed: () => model.scheduledHelp(context)),
                                      SailButton(
                                        label: 'Cancel',
                                        variant: ButtonVariant.secondary,
                                        disabled: model.scheduled.isEmpty,
                                        onPressed: () => model.cancelScheduled(context),
                                      ),
                                    ],
                                  ),
                                  SailRow(
                                    spacing: SailStyleValues.padding08,
                                    children: [
                                      SailButton(
                                        label: "What's Going On?",
                                        variant: ButtonVariant.secondary,
                                        onPressed: () => model.help(context),
                                      ),
                                      SailButton(
                                        label: 'Bills',
                                        variant: ButtonVariant.secondary,
                                        onPressed: () => showBillAmounts(context),
                                      ),
                                      SailRowMenuButton(
                                        items: () => [
                                          SailMenuItem(
                                            onSelected: () => model.doEverything(context),
                                            child: SailText.primary12('Do everything for me'),
                                          ),
                                          SailMenuItem(
                                            onSelected: () => model.consolidateTransparent(context),
                                            child: SailText.primary12('Consolidate Transparent'),
                                          ),
                                          SailMenuItem(
                                            onSelected: () => model.consolidateShielded(context),
                                            child: SailText.primary12('Consolidate Private'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Frame extends StatelessWidget {
  final Widget child;

  const _Frame({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(SailStyleValues.padding08),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colors.border),
        borderRadius: theme.chrome.radius,
      ),
      child: child,
    );
  }
}

/// The yellow a Melt or Cast frame turns under the mouse.
const meltCastHover = Color(0xFFF9BB00);

/// The big Melt or Cast frame: an icon, a title and one line; clicking it melts or casts everything.
class MeltCastFrame extends StatefulWidget {
  final SailSVGAsset icon;
  final String title;
  final String line;
  final VoidCallback onTap;

  const MeltCastFrame({super.key, required this.icon, required this.title, required this.line, required this.onTap});

  @override
  State<MeltCastFrame> createState() => _MeltCastFrameState();
}

class _MeltCastFrameState extends State<MeltCastFrame> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final color = hover ? Colors.black : theme.colors.text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          decoration: BoxDecoration(
            color: hover ? meltCastHover : null,
            border: Border.all(color: theme.colors.border),
            borderRadius: theme.chrome.radius,
          ),
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailRow(
                spacing: SailStyleValues.padding08,
                children: [
                  SailSVG.icon(widget.icon, color: color, height: 24),
                  SailText.primary20(widget.title, bold: true, color: color),
                ],
              ),
              SailText.primary13(widget.line, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reports whether [sats] is one of the 42 bill amounts.
bool isBillAmount(int sats) => sats > 0 && sats & (sats - 1) == 0 && sats.bitLength <= maxCastFactor;

/// The red behind a transparent amount that is no bill.
const nonBillRed = Color(0xFFC8141E);

/// The transparent coins, each with a Melt button; a bill amount shows green, any other amount on red.
class MeltCoinTable extends StatelessWidget {
  final List<UnshieldedUTXO> coins;
  final void Function(UnshieldedUTXO) onMelt;

  const MeltCoinTable({super.key, required this.coins, required this.onMelt});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    return SailTable(
      getRowId: (index) => coins[index].raw,
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: ''),
        SailTableHeaderCell(name: 'Amount'),
        SailTableHeaderCell(name: 'Address'),
        SailTableHeaderCell(name: '# Conf'),
      ],
      rowBuilder: (context, row, selected) {
        final coin = coins[row];
        final bill = isBillAmount(btcToSatoshi(coin.amount));
        return [
          SailTableCell(
            value: 'Melt',
            hugContent: true,
            child: SailButton(
              key: ValueKey('melt_${coin.raw}'),
              label: 'Melt',
              variant: ButtonVariant.secondary,
              insideTable: true,
              onPressed: () async => onMelt(coin),
            ),
          ),
          SailTableCell(
            value: amountWithoutUnit(formatter.formatBTC(coin.amount)),
            alignment: Alignment.centerRight,
            monospace: true,
            textColor: bill ? billGreen : Colors.white,
            backgroundColor: bill ? null : nonBillRed,
          ),
          SailTableCell(value: coin.address, monospace: true),
          SailTableCell(value: '${coin.confirmations}', alignment: Alignment.centerRight),
        ];
      },
      rowCount: coins.length,
      onDoubleTap: (rowId) => _details(context, coins.firstWhere((c) => c.raw == rowId)),
    );
  }

  void _details(BuildContext context, UnshieldedUTXO coin) {
    final formatter = GetIt.I<FormatterProvider>();
    widgetDialog(
      context: context,
      title: 'Melt Details',
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [
          DetailRow(label: 'Amount', value: formatter.formatBTC(coin.amount)),
          DetailRow(label: 'Address', value: coin.address),
          DetailRow(label: 'Confirmations', value: '${coin.confirmations}'),
          DetailRow(label: 'TxID:n', value: coin.txid),
        ],
      ),
    );
  }
}

/// The bills the z-balance would cast into, each with a Cast button.
class CastBillTable extends StatelessWidget {
  final List<int> bills;
  final String Function(int powerOf) etaOf;
  final void Function(int powerOf) onCast;

  const CastBillTable({super.key, required this.bills, required this.etaOf, required this.onCast});

  @override
  Widget build(BuildContext context) {
    return SailTable(
      getRowId: (index) => '${bills[index]}',
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: ''),
        SailTableHeaderCell(name: 'Bill Amount'),
        SailTableHeaderCell(name: 'Broadcast Day'),
        SailTableHeaderCell(name: 'ETA'),
      ],
      rowBuilder: (context, row, selected) {
        final powerOf = bills[row];
        return [
          SailTableCell(
            value: 'Cast',
            hugContent: true,
            child: SailButton(
              key: ValueKey('cast_$powerOf'),
              label: 'Cast',
              variant: ButtonVariant.secondary,
              insideTable: true,
              onPressed: () async => onCast(powerOf),
            ),
          ),
          SailTableCell(value: billBTC(powerOf), alignment: Alignment.centerRight, monospace: true),
          SailTableCell(value: billDayName(powerOf), alignment: Alignment.centerRight),
          SailTableCell(value: etaOf(powerOf), alignment: Alignment.centerRight),
        ];
      },
      rowCount: bills.length,
    );
  }
}

/// "Today", "Tomorrow" or "N Days" until the UTC day of [at].
String billEtaLabel(DateTime at, DateTime now) {
  final day = DateTime.utc(at.toUtc().year, at.toUtc().month, at.toUtc().day);
  final today = DateTime.utc(now.toUtc().year, now.toUtc().month, now.toUtc().day);
  final days = day.difference(today).inDays;
  return switch (days) {
    <= 0 => 'Today',
    1 => 'Tomorrow',
    _ => '$days Days',
  };
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _two(int n) => n.toString().padLeft(2, '0');

/// [at] in UTC as "Mon Dec 14 09:05:03".
String utcLabel(DateTime at) {
  final t = at.toUtc();
  return '${_weekdays[t.weekday - 1]} ${_months[t.month - 1]} ${t.day} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
}

/// "Current UTC time: …", ticking every second.
class UtcClock extends StatefulWidget {
  const UtcClock({super.key});

  @override
  State<UtcClock> createState() => _UtcClockState();
}

class _UtcClockState extends State<UtcClock> {
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SailText.primary13('Current UTC time: ${utcLabel(DateTime.now())}');
}

class ClassicMeltCastViewModel extends ZSideMeltCastViewModel {
  ZSideProvider get _zside => GetIt.I.get<ZSideProvider>();
  CastProvider get _casts => GetIt.I.get<CastProvider>();

  String get zAddress => _zside.zsideAddress;
  int get transparentSats => _zside.transparentSats;
  int get shieldedSats => _zside.shieldedSats;
  List<UnshieldedUTXO> get transparentCoins => _zside.unshieldedUTXOs;
  List<int> get castBills => billsForAmount(shieldedSats, btcToSatoshi(_zside.sideFee));
  List<(PendingCastBill, PendingDeshield)> get scheduled => _casts.scheduled;

  String billEta(int powerOf) => billEtaLabel(_casts.futureCasts[powerOf].executeTime, DateTime.now());

  Future<bool> _confirm(BuildContext context, String title, String text) async {
    final ok = await widgetDialog<bool>(
      context: context,
      title: title,
      child: SailText.primary13(text),
      action: SailDialogAction(
        label: 'OK',
        onPressed: () async => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    );
    return ok ?? false;
  }

  Future<void> castBill(BuildContext context, int powerOf) async {
    final from = [..._zside.shieldedUTXOs.where((u) => u.spendable)]..sort((a, b) => b.amount.compareTo(a.amount));
    if (from.isEmpty) {
      await errorDialog(
        context: context,
        action: 'Cast',
        title: 'No private coins',
        subtitle: 'You need confirmed private coins to cast.',
      );
      return;
    }
    if (scheduled.isNotEmpty &&
        !await _confirm(
          context,
          'Warning: scheduled operations still pending!',
          'You already have ${scheduled.length} operation(s) scheduled.\n'
              'Your z-balance does not yet reflect the changes these scheduled operations will make.\n\n'
              'If your z-balance is not sufficient, scheduled operations will fail.\n\n'
              'Are you sure you want to schedule another?',
        )) {
      return;
    }
    if (!context.mounted ||
        !await _confirm(
          context,
          'Confirm cast request',
          'You are going to deshield:\n${billBTC(powerOf)}\n\n'
              'From your Z Address:\n$zAddress\n\n'
              'To a new T Address.\n\n'
              '${_zside.sideFee} is deducted for deshield fee!\n\nAre you sure?',
        )) {
      return;
    }
    _casts.addPendingUTXO([PendingDeshield(pow: powerOf, fromUTXO: from.first)], utxo: from.first);
    if (!context.mounted) return;
    await successDialog(
      context: context,
      action: 'Cast',
      title: 'Your cast operation has been scheduled!',
      subtitle: 'Your cast has been scheduled for:\n${utcLabel(_casts.futureCasts[powerOf].executeTime)} UTC',
    );
  }

  Future<void> cancelScheduled(BuildContext context) async {
    if (await _confirm(
      context,
      'Confirm scheduled operation reset!',
      'You are going to cancel all scheduled Z operations!\n\nAre you sure?',
    )) {
      _casts.cancelAll();
    }
  }

  Future<void> scheduledHelp(BuildContext context) async {
    final lines = [
      for (final (i, (bill, pending)) in scheduled.indexed)
        '${i + 1} : ${billBTC(pending.pow)} on ${utcLabel(bill.executeTime)}',
    ];
    await widgetDialog(
      context: context,
      title: 'Scheduled z operation information',
      child: SailText.primary13(
        'Scheduled Z Operations will run at the UTC time specified.\n'
        'zSide must be running at the scheduled time for the operation to complete!\n\n'
        'Your currently scheduled operation times (UTC):\n\n'
        '${lines.isEmpty ? 'None scheduled.' : lines.join('\n')}',
      ),
    );
  }

  Future<void> zAddressHelp(BuildContext context) async {
    await widgetDialog(
      context: context,
      title: 'z-address information',
      child: SailText.primary13(
        'This z-address is saved by your wallet to be used for all cast / melt transactions.\n'
        'z-addresses are fully private. It is therefore safe to re-use them.',
      ),
    );
  }

  Future<void> help(BuildContext context) => meltAndCastHelp(context);
}
