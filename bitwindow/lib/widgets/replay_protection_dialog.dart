import 'dart:async';

import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// What the user chose when a send would spend coins that exist on both chains.
enum ReplayChoice { cancel, sendPlain, sendProtected }

/// Asks before a send spends coins that exist on both chains, and offers
/// replay protection for that one transaction.
Future<ReplayChoice> askReplayProtection(
  BuildContext context, {
  required List<UnspentOutput> coins,
  bool coinsKnown = true,
}) async {
  final title = coinsKnown && coins.length == 1
      ? 'This Coin Exists on Both Chains'
      : 'These Coins Exist on Both Chains';
  final text = coinsKnown
      ? 'Spending them makes the same transaction on the other chain.'
      : 'The wallet did not report its coins yet, so this send can spend one that exists on both chains.';
  if (!context.sailTheme.isClassic) {
    final choice = await askInPanel<ReplayChoice>(
      context,
      (context, done) => _replayPanel(context, done, title, text, coinsKnown ? coins : const []),
    );
    return choice ?? ReplayChoice.cancel;
  }
  final choice = await showThemedDialog<ReplayChoice>(
    context: context,
    builder: (context) => SignDialog(
      title: title,
      subtitle: text,
      onClose: () async => Navigator.of(context).pop(ReplayChoice.cancel),
      menuItems: () => [
        sendMenuItem(context, _sendPlain, () => Navigator.of(context).pop(ReplayChoice.sendPlain)),
      ],
      button: SailButton(
        label: _protect,
        onPressed: () async => Navigator.of(context).pop(ReplayChoice.sendProtected),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (coinsKnown) ...[
            _CoinList(coins: coins),
            const SizedBox(height: SailStyleValues.padding16),
          ],
          SailText.primary13(_protection, overflow: TextOverflow.visible),
        ],
      ),
    ),
  );
  return choice ?? ReplayChoice.cancel;
}

const _protect = 'Enable Replay Protection';
const _sendPlain = 'Send Without Protection';
const _protection = 'Replay protection keeps this transaction on this chain only. The other chain rejects it.';

String _coinCount(List<UnspentOutput> coins) => coins.length == 1 ? '1 coin' : '${coins.length} coins';

int _total(List<UnspentOutput> coins) => coins.fold(0, (sum, coin) => sum + coin.valueSats.toInt());

Widget _replayPanel(
  BuildContext context,
  ModernAnswer<ReplayChoice> done,
  String title,
  String text,
  List<UnspentOutput> coins,
) {
  final formatter = GetIt.I.get<FormatterProvider>();
  return ModernPanel(
    key: const ValueKey('replay_panel'),
    title: title,
    close: done,
    menuItems: () => [
      sendMenuItem(context, _sendPlain, () => unawaited(done(ReplayChoice.sendPlain))),
    ],
    footer: ModernButton(_protect, onPressed: () => done(ReplayChoice.sendProtected)),
    itemCount: coins.length,
    itemBuilder: (context, index) => ModernValueRow(
      formatter.formatSats(coins[index].valueSats.toInt()),
      _shortAddress(displayAddress(coins[index].address)),
    ),
    children: [
      ModernText(text, maxLines: 6),
      const SizedBox(height: 12),
      const ModernText(_protection, maxLines: 6),
      if (coins.isNotEmpty) ...[
        const SizedBox(height: 12),
        ModernSumRow(_coinCount(coins), formatter.formatSats(_total(coins))),
      ],
    ],
  );
}

/// The coins of the send, with their count and total on top. Scrolls once the
/// list passes five rows, so a big send keeps the dialog short.
class _CoinList extends StatelessWidget {
  final List<UnspentOutput> coins;

  const _CoinList({required this.coins});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Row(
          left: _coinCount(coins),
          right: formatter.formatSats(_total(coins)),
          muted: true,
        ),
        const SizedBox(height: SailStyleValues.padding08),
        SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 110),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: coins
                      .map(
                        (c) => _Row(
                          left: formatter.formatSats(c.valueSats.toInt()),
                          right: _shortAddress(displayAddress(c.address)),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final String left;
  final String right;
  final bool muted;

  const _Row({required this.left, required this.right, this.muted = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SailStyleValues.padding04),
      child: Row(
        children: [
          if (muted) SailText.secondary12(left, bold: true) else SailText.primary13(left, monospace: true),
          const Spacer(),
          if (muted)
            SailText.secondary12(right, bold: true, monospace: true)
          else
            SailText.secondary13(right, monospace: true),
        ],
      ),
    );
  }
}

String _shortAddress(String address) {
  if (address.length <= 14) {
    return address;
  }
  return '${address.substring(0, 6)}…${address.substring(address.length - 4)}';
}
