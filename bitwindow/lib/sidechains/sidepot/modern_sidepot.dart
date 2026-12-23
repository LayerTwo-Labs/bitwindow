import 'dart:async';

import 'package:bitwindow/sidechains/sidepot/sidepot_fee.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_game_model.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_pending.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_wait.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

typedef _Close = Future<void> Function();

/// The Sidepot key game: the pot, the game account of this wallet, and its pending moves.
class SidepotGameView extends StatelessWidget {
  final SidepotGameModel model;

  const SidepotGameView(this.model, {super.key});

  Future<void> _show(BuildContext context, String id, Widget Function(_Close close) panel) =>
      ModernColumns.show(context, id: 'sidepot $id', phonePage: true, ofWallet: true, (context, close) => panel(close));

  Widget _waiting() {
    final wait = sidepotWait(model.readError);
    return ModernCard(
      title: wait.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Text(wait.body),
          if (wait.detail case final detail?) ModernCardError(detail),
        ],
      ),
    );
  }

  Widget _pot() {
    final game = model.now;
    final pot = model.intOf(game, 'pot_sats');
    final left = model.intOf(game, 'left');
    final step = model.intOf(game, 'next_step_ppm');
    return ModernCard(
      title: 'Pot',
      trailing: _Grey('Round ${model.intOf(game, 'round')}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernBigValue(
            '${sidepotEcx(pot)} ECX',
            detail: 'The last buyer wins ${sidepotEcx(pot * 3 ~/ 4)} ECX when the clock runs out.',
          ),
          ModernFactRow(
            icon: SailSVGAsset.clock,
            title: 'Clock',
            subtitle: 'eCash block ${formatWithThousandSpacers(model.height)}',
            trailing: ModernText('${blocksText(left)} left'),
          ),
          ModernFactRow(
            icon: SailSVGAsset.coins,
            title: 'Key Price',
            subtitle: '${model.intOf(game, 'keys')} keys bought this round',
            trailing: ModernText('${sidepotEcx(model.price)} ECX'),
          ),
          const SizedBox(height: 4),
          _Text(
            'The price rises ${(step / 10000).toStringAsFixed(step % 10000 == 0 ? 0 : 1)}% with the next block that '
            'holds a buy. Only eCash blocks that carry transactions count. '
            'Each buy puts at least 6 blocks back on the clock.',
          ),
          if (model.beforeFork)
            _Text(
              'The rules change at eCash block ${formatWithThousandSpacers(model.fork)}, in ${blocksText(model.fork - model.height)}.',
            ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final busy = model.busy;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ModernActionRow(
        children: [
          ModernAction(
            icon: SailSVGAsset.spade,
            label: 'Buy Keys',
            loading: busy == 'buy',
            onTap: busy != null ? null : () => _show(context, 'buy', (close) => _BuyPanel(model, close)),
          ),
          ModernAction(
            icon: SailSVGAsset.arrowUp,
            label: 'Cash Out',
            loading: busy == 'cashout',
            onTap: busy != null ? null : () => _show(context, 'cashout', (close) => _CashOutPanel(model, close)),
          ),
          ModernAction(
            icon: SailSVGAsset.arrowDown,
            label: 'Move to Game',
            loading: busy == 'move',
            onTap: busy != null ? null : () => _show(context, 'move', (close) => _MovePanel(model, close)),
          ),
        ],
      ),
    );
  }

  Widget _account(BuildContext context) {
    final open = model.openMoves.length;
    final address = model.address;
    return ModernCard(
      title: 'Your Game Account',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernBigValue(
            '${sidepotEcx(model.balance)} ECX',
            detail: '${model.intOf(model.mine, 'keys')} keys this round. Dividends are paid into this balance.',
          ),
          if (open > 0)
            _Text(
              'About ${sidepotEcx(model.balanceAfterMoves)} ECX once your '
              '${open == 1 ? 'pending move has' : '$open pending moves have'} counted.',
            ),
          if (model.finalBalance != model.balance)
            _Text(
              '${sidepotEcx(model.finalBalance)} ECX as of the last Sidepot block. The next one makes the newer '
              'figure final.',
            ),
          ModernRow(
            icon: SailSVGAsset.copy,
            title: 'Account',
            subtitle: address.isEmpty ? 'Waiting for the node...' : shortId(address, keep: 10),
            trailing: const SizedBox.shrink(),
            onTap: address.isEmpty ? null : () => copyValue(context, 'Account', address),
          ),
        ],
      ),
    );
  }

  Widget _pending(BuildContext context, List<PendingMove> moves) => ModernCard(
    title: 'Your Pending Moves',
    trailing: const _Grey('Sent from This BitWindow'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final move in moves) _PendingRow(model, move)],
    ),
  );

  @override
  Widget build(BuildContext context) => QtPage(
    child: ModernToolPage(
      title: 'Game',
      children: (context) {
        if (model.now == null) {
          return [_waiting()];
        }
        final pending = model.myPending;
        final missed = model.missedResult;
        return [
          if (missed != null)
            ModernCard(
              title: model.saidBad ? 'That Did Not Go Through' : 'Sent',
              child: model.saidBad ? ModernCardError(missed) : _Text(missed),
            ),
          _pot(),
          _actions(context),
          _account(context),
          if (pending.isNotEmpty) _pending(context, pending),
          const ModernCard(
            title: 'Getting ECX Into the Game',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Text('1. Deposit: puts eCash into the Sidepot balance of this wallet.'),
                _Text('2. Move to game: moves it from that balance into the game account.'),
                _Text('Cash out returns ECX from the game account to the Sidepot balance.'),
              ],
            ),
          ),
        ];
      },
    ),
  );
}

class _Text extends StatelessWidget {
  final String text;

  const _Text(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: ModernText(text, size: 14, maxLines: 10),
  );
}

class _Grey extends StatelessWidget {
  final String text;

  const _Grey(this.text);

  @override
  Widget build(BuildContext context) => ModernText(text, size: 14, color: SailTheme.of(context).colors.textSecondary);
}

/// A move, how far it is, and its transaction. A move that is over can go away.
class _PendingRow extends StatelessWidget {
  final SidepotGameModel model;
  final PendingMove move;

  const _PendingRow(this.model, this.move);

  @override
  Widget build(BuildContext context) {
    final stage = stageOf(move, model.facts);
    final over = stage == PendingStage.rejected || stage == PendingStage.expired || stage == PendingStage.passed;
    final chain = move.kind == PendingKind.fund ? 'Sidepot' : 'eCash';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          ModernIconCircle(
            icon: switch (move.kind) {
              PendingKind.buy => SailSVGAsset.spade,
              PendingKind.cashout => SailSVGAsset.arrowUp,
              PendingKind.fund => SailSVGAsset.arrowDown,
            },
            accent: !over,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                ModernText(model.moveTitle(move, model.price), maxLines: 3),
                ModernText(
                  model.stageText(move, stage),
                  size: 14,
                  maxLines: 6,
                  color: SailTheme.of(context).colors.textSecondary,
                ),
                ModernLink(
                  '$chain transaction ${shortId(move.txid, keep: 6)}',
                  onTap: () => copyValue(context, 'Transaction', move.txid),
                ),
              ],
            ),
          ),
          if (over)
            ModernLink('Dismiss', key: ValueKey('dismiss_${move.txid}'), onTap: () async => model.dismiss(move)),
        ],
      ),
    );
  }
}

/// The form of one move, then its result.
class _MoveForm extends StatefulWidget {
  final SidepotGameModel model;
  final String title;
  final _Close close;
  final String button;

  /// The name of the move in [SidepotGameModel.busy].
  final String what;
  final bool Function() ready;
  final Future<void> Function() run;

  /// Why the move cannot run, when it cannot.
  final String? Function()? problem;
  final List<Widget> Function() fields;

  const _MoveForm(
    this.model, {
    required this.title,
    required this.close,
    required this.button,
    required this.what,
    required this.ready,
    required this.run,
    this.problem,
    required this.fields,
  });

  @override
  State<_MoveForm> createState() => _MoveFormState();
}

class _MoveFormState extends State<_MoveForm> {
  @override
  void initState() {
    super.initState();
    widget.model.openPanel(widget.what);
  }

  @override
  void dispose() {
    widget.model.leavePanel(widget.what);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final said = model.saidOf == widget.what ? model.said : null;
      if (said != null && !model.saidBad) {
        return ModernPanel(
          title: widget.title,
          close: widget.close,
          footer: ModernButton('Done', onPressed: widget.close),
          children: [
            ModernDone(title: 'Sent', rows: [_Text(said)]),
          ],
        );
      }
      final running = model.busy == widget.what;
      final error = said ?? widget.problem?.call();
      return ModernPanel(
        title: widget.title,
        close: widget.close,
        locked: running,
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ModernFormError(error),
            ModernButton(
              widget.button,
              loading: running,
              onPressed: model.busy == null && widget.ready() ? widget.run : null,
            ),
          ],
        ),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: widget.fields(),
          ),
        ],
      );
    },
  );
}

/// The eCash fee rate of a buy or a cash-out.
class _FeeField extends StatelessWidget {
  final SidepotGameModel model;
  final bool buy;

  const _FeeField(this.model, {required this.buy});

  @override
  Widget build(BuildContext context) => ModernField(
    key: const ValueKey('sidepot_fee'),
    controller: model.feeField,
    label: 'eCash Fee Rate (${Ticker.ecash.feeRate})',
    hint: model.suggestedFee == null ? 'Set by the wallet' : '${model.suggestedFee}',
    detail: feeRateHelp(buy: buy, suggested: model.suggestedFee, estimateError: model.suggestedFeeError),
    keyboardType: TextInputType.number,
  );
}

class _BuyPanel extends StatelessWidget {
  final SidepotGameModel model;
  final _Close close;

  const _BuyPanel(this.model, this.close);

  bool get _short => model.keyCount > 0 && model.balance < model.price * model.keyCount;

  @override
  Widget build(BuildContext context) => _MoveForm(
    model,
    title: 'Buy Keys',
    close: close,
    button: 'Buy',
    what: 'buy',
    ready: () => model.keyCount > 0 && !_short,
    run: model.buy,
    problem: () => _short ? 'The game account holds ${sidepotEcx(model.balance)} ECX. Put ECX in it first.' : null,
    fields: () => [
      ModernField(
        key: const ValueKey('sidepot_keys'),
        controller: model.keysField,
        label: 'Keys',
        hint: '1',
        keyboardType: TextInputType.number,
        detail: model.keyCount > 0
            ? 'Costs ${sidepotEcx(model.price * model.keyCount)} ECX from the game account at the present price, and a '
                  'little more if the price rises first.'
            : 'Each key costs the present key price.',
      ),
      _FeeField(model, buy: true),
    ],
  );
}

class _CashOutPanel extends StatelessWidget {
  final SidepotGameModel model;
  final _Close close;

  const _CashOutPanel(this.model, this.close);

  @override
  Widget build(BuildContext context) => _MoveForm(
    model,
    title: 'Cash Out',
    close: close,
    button: 'Cash Out to This Wallet',
    what: 'cashout',
    ready: () => model.balance > 0,
    run: model.cashOut,
    fields: () => [
      ModernField(
        key: const ValueKey('sidepot_cashout'),
        controller: model.cashoutField,
        label: 'Cash Out (ECX)',
        hint: 'All of it',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      _FeeField(model, buy: false),
    ],
  );
}

class _MovePanel extends StatelessWidget {
  final SidepotGameModel model;
  final _Close close;

  const _MovePanel(this.model, this.close);

  @override
  Widget build(BuildContext context) => _MoveForm(
    model,
    title: 'Move to Game',
    close: close,
    button: 'Move to Game',
    what: 'move',
    ready: () => !model.beforeFork,
    run: model.moveToGame,
    fields: () => [
      const _Text('From the Sidepot balance of this wallet'),
      ModernField(
        key: const ValueKey('sidepot_move'),
        controller: model.moveField,
        label: 'Amount (ECX)',
        hint: '0.1',
        enabled: !model.beforeFork,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        detail: model.beforeFork
            ? 'Opens at eCash block ${formatWithThousandSpacers(model.fork)}, when the rules change.'
            : 'Credited with the next Sidepot block.',
      ),
    ],
  );
}
