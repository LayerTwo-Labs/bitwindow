import 'package:bitwindow/sidechains/sidepot/modern_sidepot.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_fee.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_game_model.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_pending.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_wait.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Sidepot key game, read from this machine's own Sidepot node.
///
/// The node keeps the game account (its key comes from the wallet the node was
/// started with) and signs each move. A move is a piece of data in an eCash
/// transaction, which the BitWindow wallet sends and pays the network fee for.
class SidepotGamePage extends StatefulWidget {
  const SidepotGamePage({super.key});

  @override
  State<SidepotGamePage> createState() => _SidepotGamePageState();
}

class _SidepotGamePageState extends State<SidepotGamePage> {
  final SidepotGameModel model = SidepotGameModel();

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => SailTheme.of(context).isClassic ? _classic(context) : SidepotGameView(model),
  );

  Widget _classic(BuildContext context) {
    final game = model.now;
    final mine = model.mine;
    final price = model.price;
    final left = model.intOf(game, 'left');
    final step = model.intOf(game, 'next_step_ppm');
    final pot = model.intOf(game, 'pot_sats');
    final fork = model.fork;
    final height = model.height;
    final count = model.keyCount;
    final balance = model.balance;
    final beforeFork = model.beforeFork;
    final facts = model.facts;
    final pending = model.myPending;
    final open = model.openMoves;
    final after = model.balanceAfterMoves;
    final finalBalance = model.finalBalance;

    if (game == null) {
      final wait = sidepotWait(model.readError);
      return QtPage(
        child: SailCard(
          title: wait.title,
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            children: [
              SailText.secondary13(wait.body),
              if (wait.detail case final detail?) SailText.secondary12(detail),
            ],
          ),
        ),
      );
    }

    return QtPage(
      child: SingleChildScrollView(
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SailCard(
                    title: 'Pot',
                    subtitle: 'Round ${model.intOf(game, 'round')}',
                    child: SailColumn(
                      spacing: SailStyleValues.padding04,
                      children: [
                        SailText.primary24('${sidepotEcx(pot)} ECX', bold: true),
                        SailText.secondary13(
                          'The last buyer wins ${sidepotEcx(pot * 3 ~/ 4)} ECX when the clock runs out.',
                        ),
                        SailText.secondary13('${model.intOf(game, 'keys')} keys bought this round.'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding16),
                Expanded(
                  child: SailCard(
                    title: 'Clock',
                    subtitle: 'eCash block $height',
                    child: SailColumn(
                      spacing: SailStyleValues.padding04,
                      children: [
                        SailText.primary24('$left ${left == 1 ? 'block' : 'blocks'} left', bold: true),
                        SailText.secondary13(
                          'Only eCash blocks that carry transactions count. '
                          'Each buy puts at least 6 blocks back on the clock.',
                        ),
                        if (beforeFork)
                          SailText.secondary13('The rules change at eCash block $fork, in ${fork - height} blocks.'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding16),
                Expanded(
                  child: SailCard(
                    title: 'Key Price',
                    child: SailColumn(
                      spacing: SailStyleValues.padding04,
                      children: [
                        SailText.primary24('${sidepotEcx(price)} ECX', bold: true),
                        SailText.secondary13(
                          'Rises ${(step / 10000).toStringAsFixed(step % 10000 == 0 ? 0 : 1)}% with the next block that holds a buy.',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SailCard(
                    title: 'Buy Keys',
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        SailTextField(
                          controller: model.keysField,
                          label: 'Keys',
                          hintText: '1',
                          textFieldType: TextFieldType.number,
                        ),
                        SailText.secondary13(
                          count > 0
                              ? 'Costs ${sidepotEcx(price * count)} ECX from the game account at the present price, and a little more if the price rises first.'
                              : 'Each key costs the present key price.',
                        ),
                        SailTextField(
                          controller: model.feeField,
                          label: 'eCash Fee Rate (${Ticker.ecash.feeRate})',
                          hintText: model.suggestedFee == null ? 'Set by the wallet' : '${model.suggestedFee}',
                          textFieldType: TextFieldType.number,
                        ),
                        SailText.secondary13(
                          feeRateHelp(buy: true, suggested: model.suggestedFee, estimateError: model.suggestedFeeError),
                        ),
                        SailButton(
                          label: 'Buy',
                          loading: model.busy == 'buy',
                          disabled: model.busy != null || count < 1 || balance < price * count,
                          onPressed: model.buy,
                        ),
                        if (count > 0 && balance < price * count)
                          SailText.secondary13(
                            'The game account holds ${sidepotEcx(balance)} ECX. Put ECX in it first.',
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding16),
                Expanded(
                  child: SailCard(
                    title: 'Your Game Account',
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        SailText.primary24('${sidepotEcx(balance)} ECX', bold: true),
                        if (open.isNotEmpty)
                          SailText.secondary13(
                            'About ${sidepotEcx(after)} ECX once your ${open.length == 1 ? 'pending move has' : '${open.length} pending moves have'} counted.',
                          ),
                        if (finalBalance != balance)
                          SailText.secondary13(
                            '${sidepotEcx(finalBalance)} ECX as of the last Sidepot block. The next one makes the newer figure final.',
                          ),
                        SailText.secondary13(
                          '${model.intOf(mine, 'keys')} keys this round. Dividends are paid into this balance.',
                        ),
                        SailTextField(
                          controller: TextEditingController(text: '${model.finalAccount?['address'] ?? ''}'),
                          label: 'Account',
                          hintText: 'Waiting for the node...',
                          readOnly: true,
                          suffixWidget: CopyButton(text: '${model.finalAccount?['address'] ?? ''}'),
                        ),
                        SailTextField(
                          controller: model.cashoutField,
                          label: 'Cash Out (ECX)',
                          hintText: 'All of it',
                        ),
                        SailButton(
                          label: 'Cash Out to This Wallet',
                          variant: ButtonVariant.secondary,
                          loading: model.busy == 'cashout',
                          disabled: model.busy != null || balance <= 0,
                          onPressed: model.cashOut,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SailCard(
                    title: 'Move Sidepot Coins Into the Game',
                    subtitle: 'From the Sidepot balance of this wallet',
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        SailTextField(
                          controller: model.moveField,
                          label: 'Amount (ECX)',
                          hintText: '0.1',
                          enabled: !beforeFork,
                        ),
                        SailText.secondary13(
                          beforeFork
                              ? 'Opens at eCash block $fork, when the rules change.'
                              : 'Credited with the next Sidepot block.',
                        ),
                        SailButton(
                          label: 'Move to Game',
                          loading: model.busy == 'move',
                          disabled: model.busy != null || beforeFork,
                          onPressed: model.moveToGame,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding16),
                Expanded(
                  child: SailCard(
                    title: 'Getting ECX Into the Game',
                    child: SailColumn(
                      spacing: SailStyleValues.padding08,
                      children: [
                        SailText.secondary13(
                          '1. Deposit: the Deposit button above puts eCash into the Sidepot balance of this wallet.',
                        ),
                        SailText.secondary13('2. Move to game: moves it from that balance into the game account.'),
                        SailText.secondary13('Cash out returns ECX from the game account to the Sidepot balance.'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (pending.isNotEmpty)
              SailCard(
                title: 'Your Pending Moves',
                subtitle: 'Sent from this BitWindow',
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  children: [
                    for (final move in pending)
                      _PendingRow(
                        title: model.moveTitle(move, price),
                        stage: stageOf(move, facts),
                        stageText: model.stageText(move, stageOf(move, facts)),
                        transaction: '${move.kind == PendingKind.fund ? 'Sidepot' : 'eCash'} transaction ${move.txid}',
                        onDismiss: () async => model.dismiss(move),
                      ),
                  ],
                ),
              ),
            if (model.said != null)
              SailCard(
                title: model.saidBad ? 'That Did Not Go Through' : 'Sent',
                child: SailText.primary13(model.said!),
              ),
            const SizedBox(height: SailStyleValues.padding16),
          ],
        ),
      ),
    );
  }
}

class _PendingRow extends StatelessWidget {
  final String title;
  final PendingStage stage;
  final String stageText;
  final String transaction;
  final Future<void> Function() onDismiss;

  const _PendingRow({
    required this.title,
    required this.stage,
    required this.stageText,
    required this.transaction,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final settled = stage == PendingStage.rejected || stage == PendingStage.expired || stage == PendingStage.passed;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(title, bold: true),
              SailText.secondary13(stageText),
              SailText.secondary12(transaction),
            ],
          ),
        ),
        if (settled) SailButton(label: 'Dismiss', variant: ButtonVariant.secondary, onPressed: onDismiss),
      ],
    );
  }
}
