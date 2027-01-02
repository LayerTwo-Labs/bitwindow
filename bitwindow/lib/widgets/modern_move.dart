import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/modern/modern_bmm.dart';

/// Opens Move beside the page, or on the whole screen of a phone. [chain] selects the sidechain. A move goes out of
/// the sidechain unless [deposit].
Future<void> showMove(BuildContext context, {MoveChain? chain, bool deposit = false, bool fast = false}) =>
    ModernColumns.show(
      context,
      id: 'move:${chain?.slot}:$deposit:$fast',
      phonePage: true,
      (context, close) => MovePanel(chain: chain, deposit: deposit, fast: fast, close: close),
    );

/// Opens a deposit from L1 to the BitNames owner of [pay], beside the page.
Future<void> showNicknamePay(BuildContext context, NicknamePay pay) => ModernColumns.show(
  context,
  id: 'pay:${pay.name}',
  phonePage: true,
  (context, close) => MovePanel(
    chain: moveChainOf(BitNamesII().slot, BitNamesII().name),
    deposit: true,
    nickname: pay,
    close: close,
  ),
);

class MovePanel extends StatelessWidget {
  final MoveChain? chain;
  final bool deposit;
  final bool fast;
  final NicknamePay? nickname;
  final Future<void> Function() close;

  const MovePanel({
    super.key,
    this.chain,
    this.deposit = false,
    this.fast = false,
    this.nickname,
    required this.close,
  });

  @override
  Widget build(BuildContext context) => ViewModelBuilder<MoveModel>.reactive(
    viewModelBuilder: () => MoveModel(chain: chain, deposit: deposit, fast: fast, nickname: nickname),
    builder: (context, model, _) {
      if (model.nickname != null) {
        return model.moved == null
            ? _NicknamePayForm(model: model, close: close)
            : _NicknamePaid(model: model, close: close);
      }
      if (model.moved != null) {
        return _MoveDone(model: model, close: close);
      }
      final stage = model.fastWithdrawal.stage;
      final fast = model.fast || model.fastWithdrawal.withdrawalHash != null;
      if (fast && stage != FastWithdrawalStage.idle && stage != FastWithdrawalStage.requesting) {
        return _FastSteps(model: model, close: close);
      }
      return _MoveForm(model: model, close: close);
    },
  );
}

class _MoveForm extends StatelessWidget {
  final MoveModel model;
  final Future<void> Function() close;

  const _MoveForm({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final l1 = activeTicker.name;
      final chain = model.chain;
      String sats(int? value) => value == null ? '—' : formatter.formatSats(value);
      SailMenuItem item(String label, VoidCallback run) =>
          SailMenuItem(onSelected: run, child: SailText.primary13(label));
      final chainBox = _MoveBox(
        key: const ValueKey('move_chain'),
        icon: chain?.type == null ? SailSVGAsset.layers : chainRailIcon(chain!.type!),
        color: chain?.type == null ? null : chainColor(chain!.type!),
        title: chain == null ? 'No sidechain' : moveChainLabel(chain),
        subtitle: sats(model.chainSats),
        menu: () => [for (final other in moveChains()) item(moveChainLabel(other), () => model.selectChain(other))],
      );
      final wallets = GetIt.I.get<WalletReaderProvider>().fundingWallets();
      final l1Box = _MoveBox(
        key: const ValueKey('move_l1'),
        icon: SailSVGAsset.layers,
        title: model.deposit && (wallets.length > 1 || model.paidByOther) ? '$l1 · ${model.wallet?.name ?? ''}' : l1,
        subtitle: sats(model.l1Sats),
        menu: model.deposit && wallets.length > 1
            ? () => fundingWalletItems(
                wallets,
                model.fundingBalances,
                selected: model.walletId,
                onSelected: model.selectWallet,
              )
            : null,
      );
      final fees = switch ((model.sidechainFeeSats, model.mainchainFeeSats)) {
        (final side?, final main?) => side + main,
        _ => null,
      };
      final note = model.deposit && chain != null && chain.type == null
          ? '${chain.name} runs its own software, which BitWindow does not control. Your coins may show up there at '
                'once, later, or never.'
          : model.deposit
          ? '${chain?.name ?? 'The sidechain'} adds the coins after about 2 blocks.'
          : model.fast
          ? 'You send your coins to the server first. Then the server pays you on $l1.'
          : 'You cannot cancel a slow withdrawal.';
      final error = model.moveError ?? model.readError;
      final blocker = model.blocker;
      final step = switch (model.stopped) {
        final stopped? => sidechainNodeStep(context, stopped),
        null => null,
      };
      return ModernPanel(
        title: 'Move',
        close: close,
        locked: model.working,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernText(note, size: 14, maxLines: 5, align: TextAlign.center),
            const SizedBox(height: 12),
            if ((model.overBalance ? blocker : null) ?? error ?? blocker case final text?) ModernFormError(text),
            if (step == null || model.fast)
              ModernButton('Move', loading: model.working, onPressed: model.canMove ? model.move : null),
            if (step != null) ...[
              if (model.fast) const SizedBox(height: 8),
              ModernButton(step.label, secondary: model.fast, onPressed: step.run),
            ],
          ],
        ),
        children: [
          // The server gives its fee after the request, so a fast move has no Max.
          ModernAmountField(
            controller: model.amount,
            onMax: model.fast || model.maxSats == null ? null : model.fillMax,
          ),
          Stack(
            alignment: Alignment.center,
            children: [
              Column(
                spacing: 8,
                children: model.deposit ? [l1Box, chainBox] : [chainBox, l1Box],
              ),
              Semantics(
                button: true,
                label: 'Change Direction',
                child: SailTappable(
                  key: const ValueKey('move_turn'),
                  onTap: () async => model.turn(),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: SailTheme.of(context).colors.backgroundSecondary,
                    ),
                    child: RotatedBox(
                      quarterTurns: 1,
                      child: SailSVG.fromAsset(
                        SailSVGAsset.arrowRightLeft,
                        width: 16,
                        height: 16,
                        color: SailTheme.of(context).colors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: modernGap),
          if (!model.deposit) ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Expanded(
                    child: _SpeedCard(
                      key: const ValueKey('move_fast'),
                      title: 'Fast',
                      time: 'In minutes',
                      detail: model.canBeFast ? 'The server sets the fee' : 'Not for ${chain?.name ?? 'this chain'}',
                      selected: model.fast,
                      onTap: model.canBeFast ? () async => model.fast = true : null,
                    ),
                  ),
                  Expanded(
                    child: _SpeedCard(
                      key: const ValueKey('move_slow'),
                      title: 'Slow',
                      time: model.slowTime,
                      detail: 'Fee ${model.sidechainFeeRate == null ? sats(fees) : sats(model.mainchainFeeSats)}',
                      selected: !model.fast,
                      onTap: () async => model.fast = false,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: modernGap),
          ],
          if (model.fast)
            Builder(
              builder: (context) => ModernSumRow(
                'Server',
                Uri.parse(model.fastWithdrawal.selectedServer).host,
                key: const ValueKey('move_server'),
                onTap: () => openRowMenu(context, [
                  for (final server in FastWithdrawalProvider.fastWithdrawalServers)
                    item(server['name']!, () => model.fastWithdrawal.setSelectedServer(server['url']!)),
                ]),
              ),
            )
          else ...[
            if (!model.deposit) ModernSumRow('Sidechain Fee', model.sidechainFeeRate ?? sats(model.sidechainFeeSats)),
            ModernFeeRow(
              'Mainchain Fee',
              key: const ValueKey('move_mainchain_fee'),
              controller: model.deposit ? model.depositFeeText : model.payoutFee,
            ),
            if (model.deposit) ...[
              if (model.depositFeeError case final error?) ModernCardError(error),
              Builder(
                builder: (context) => ModernSumRow(
                  'Fee Target',
                  depositFeeTargetLabel(model.depositFee.confTarget),
                  key: const ValueKey('move_fee_target'),
                  onTap: () => openRowMenu(context, [
                    for (final target in depositFeeTargets)
                      item(depositFeeTargetLabel(target), () => model.setFeeTarget(target)),
                  ]),
                ),
              ),
            ],
            _AddressRow(model: model),
          ],
        ],
      );
    },
  );
}

/// The address that gets the coins, short until the user opens it.
class _AddressRow extends StatefulWidget {
  final MoveModel model;

  const _AddressRow({required this.model});

  @override
  State<_AddressRow> createState() => _AddressRowState();
}

class _AddressRowState extends State<_AddressRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final address = model.address.text;
    if (!_open && address.isNotEmpty && model.addressFilledIn) {
      return ModernSumRow(
        'To Address',
        shortId(address, keep: 6),
        key: const ValueKey('move_address'),
        onTap: () async => setState(() => _open = true),
      );
    }
    return ModernFieldRow(
      key: const ValueKey('move_address_field'),
      icon: SailSVGAsset.arrowDown,
      label: 'To Address',
      hint: model.deposit ? 's${model.chain?.slot ?? 0}_…' : 'Enter an ${activeTicker.name} address',
      controller: model.address,
      detail: model.readingAddress ? 'Waiting for an address' : null,
      error: model.addressReadError,
      trailing: address.isEmpty && model.deposit && model.rpc != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                ModernLink('Paste', onTap: () => pasteInto(model.address)),
                ModernLink('New', onTap: model.readAddress),
              ],
            )
          : null,
    );
  }
}

/// One end of a move: a chain and its balance.
class _MoveBox extends StatelessWidget {
  final SailSVGAsset icon;
  final Color? color;
  final String title;
  final String subtitle;

  /// The other choices for this end. Null leaves out the chevron.
  final List<SailMenuEntity> Function()? menu;

  const _MoveBox({
    super.key,
    required this.icon,
    this.color,
    required this.title,
    required this.subtitle,
    required this.menu,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return SailTappable(
      onTap: menu == null ? null : () => openRowMenu(context, menu!()),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: colors.backgroundSecondary),
              child: SailSVG.fromAsset(icon, width: 18, height: 18, color: iconTint(context, color) ?? colors.text),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ModernText(title),
                  ModernText(subtitle, size: 14, color: colors.textSecondary),
                ],
              ),
            ),
            if (menu != null)
              SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 14, height: 14, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// One way to withdraw. The selected one has a grey fill and a check.
class _SpeedCard extends StatelessWidget {
  final String title;
  final String time;
  final String detail;
  final bool selected;

  /// Null dims the card.
  final Future<void> Function()? onTap;

  const _SpeedCard({
    super.key,
    required this.title,
    required this.time,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: SailTappable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              color: selected ? colors.background : null,
              border: Border.all(color: selected ? colors.background : colors.border),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Row(
                  children: [
                    Expanded(child: ModernText(title, bold: true)),
                    SizedBox.square(
                      dimension: 16,
                      child: selected ? SailSVG.fromAsset(SailSVGAsset.check, color: colors.text) : null,
                    ),
                  ],
                ),
                ModernText(time, size: 14, maxLines: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ModernText(detail, size: 14, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MoveDone extends StatelessWidget {
  final MoveModel model;
  final Future<void> Function() close;

  const _MoveDone({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final moved = model.moved!;
    final formatter = GetIt.I.get<FormatterProvider>();
    return ModernPanel(
      close: close,
      footer: ModernButton('Done', onPressed: close),
      children: [
        ModernDone(
          title: '${formatter.formatSats(moved.sats)} is on the way to ${moved.to}',
          rows: [
            ModernValueRow('Arrives', moved.arrives),
            ModernValueRow('TXID', shortId(moved.txid), onTap: () => copyValue(context, 'TXID', moved.txid)),
          ],
        ),
      ],
    );
  }
}

/// The steps of a fast withdrawal after the server gave its price.
class _FastSteps extends StatefulWidget {
  final MoveModel model;
  final Future<void> Function() close;

  const _FastSteps({required this.model, required this.close});

  @override
  State<_FastSteps> createState() => _FastStepsState();
}

class _FastStepsState extends State<_FastSteps> {
  /// The user pays from another wallet. It stays on when the node comes back, so the coins do not go out twice.
  bool _manual = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model.fastWithdrawal.typedTxid,
    builder: (context, _) => _panel(context),
  );

  Widget _panel(BuildContext context) {
    final provider = widget.model.fastWithdrawal;
    final formatter = GetIt.I.get<FormatterProvider>();
    final l1 = activeTicker.name;
    ModernValueRow txid(String label, String value) =>
        ModernValueRow(label, shortId(value), onTap: () => copyValue(context, 'TXID', value));
    if (provider.stage == FastWithdrawalStage.done) {
      Future<void> finish() async {
        await widget.close();
        provider.reset();
      }

      return ModernPanel(
        close: finish,
        footer: ModernButton('Done', onPressed: finish),
        children: [
          ModernDone(
            title: 'Your Coins Are on the Way to $l1',
            rows: [
              if (provider.l1Txid case final id?) txid('L1 TXID', id),
              if (provider.l2Txid case final id?) txid('L2 TXID', id),
            ],
          ),
        ],
      );
    }
    final leave = provider.paidTxid == null ? 'Cancel Withdrawal' : 'Start a New Withdrawal';
    final error = provider.errorMessage;
    if (provider.stage == FastWithdrawalStage.error) {
      final paid = provider.withdrawalHash != null;
      return ModernPanel(
        title: 'Move',
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ModernButton('Try Again', onPressed: () async => paid ? provider.retryPayment() : provider.reset()),
            if (paid) ModernButton(leave, secondary: true, onPressed: () async => provider.reset()),
          ],
        ),
        children: [
          const SizedBox(height: 16),
          ModernFormError(error ?? 'The server gave no answer.'),
          if (provider.paidTxid case final id?) txid('L2 TXID', id),
          if (provider.withdrawalHash case final hash?)
            ModernValueRow(
              'Withdrawal Hash',
              shortId(hash),
              onTap: () => copyValue(context, 'Withdrawal hash', hash),
            ),
        ],
      );
    }
    final total = provider.l2Amount!;
    final totalSats = btcToSatoshi(double.parse(total));
    final fee = provider.serverFeeSats!;
    final running = provider.stage != FastWithdrawalStage.awaitingPayment;
    final blocker = running ? null : widget.model.fastBlocker;
    final paysHere = provider.paysHere;
    final sent = provider.l2Txid != null;
    final manual = _manual = !sent && (_manual || !paysHere || error != null || provider.userPaid);
    return ModernPanel(
      title: 'Move',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (error != null) ModernFormError(error),
          if (running ? null : (paysHere ? blocker : provider.otherOwner) case final text?) ModernFormError(text),
          if (paysHere)
            ModernButton(
              sent ? 'Finish Withdrawal' : 'Send ${formatter.formatSats(totalSats)}',
              loading: running,
              onPressed: sent || (blocker == null && !provider.userPaid)
                  ? () => provider.sendL2AndComplete(null)
                  : null,
            ),
          if (manual)
            ModernButton(
              'I Sent the Coins',
              secondary: paysHere,
              loading: running && !paysHere,
              onPressed: running || !provider.userPaid
                  ? null
                  : () => provider.sendL2AndComplete(provider.typedTxid.text),
            ),
          ModernButton(leave, secondary: true, onPressed: running ? null : () async => provider.reset()),
        ],
      ),
      children: [
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: ModernText(formatter.formatSats(totalSats - fee), size: 40, bold: true),
        ),
        const SizedBox(height: 24),
        ModernSumRow('Server', Uri.parse(provider.selectedServer).host),
        ModernSumRow('Server Fee', formatter.formatSats(fee)),
        ModernSumRow('You Send', formatter.formatSats(totalSats)),
        if (paysHere)
          if (widget.model.sidechainFeeRate ?? _sats(widget.model.sidechainFeeSats) case final fee?)
            ModernSumRow('${provider.layer2Chain} Fee', fee),
        if (provider.withdrawalHash case final hash?)
          ModernSumRow(
            'Withdrawal Hash',
            shortId(hash),
            chevron: false,
            onTap: () => copyValue(context, 'Withdrawal hash', hash),
          ),
        if (manual) ...[
          const SizedBox(height: 12),
          ModernText('Send ${provider.layer2Chain} Coins To', size: 14),
          const SizedBox(height: 4),
          SailTappable(
            onTap: () => copyValue(context, 'Address', provider.l2Address!),
            child: ModernAddress(provider.l2Address!),
          ),
          ModernSumRow(
            'Amount',
            formatter.formatSats(totalSats),
            chevron: false,
            onTap: () => copyValue(context, 'Amount', total),
          ),
          ModernFieldRow(
            icon: SailSVGAsset.check,
            label: 'L2 TXID',
            hint: 'Paste the TXID of your payment',
            controller: provider.typedTxid,
          ),
        ] else ...[
          const SizedBox(height: 16),
          ModernText(
            sent
                ? 'Your ${provider.layer2Chain} wallet sent the coins. Finish the withdrawal to get your coins on $l1.'
                : 'Your ${provider.layer2Chain} wallet sends the coins to the server. Then the server pays you on $l1.',
            size: 14,
            maxLines: 4,
            align: TextAlign.center,
          ),
          if (sent) ...[
            const SizedBox(height: 12),
            ModernValueRow(
              'L2 TXID',
              shortId(provider.l2Txid!),
              onTap: () => copyValue(context, 'L2 TXID', provider.l2Txid!),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Center(
              child: ModernLink(
                'I Pay from Another Wallet',
                onTap: running ? null : () async => setState(() => _manual = true),
              ),
            ),
          ],
        ],
      ],
    );
  }

  String? _sats(int? sats) => sats == null ? null : GetIt.I.get<FormatterProvider>().formatSats(sats);
}

/// A deposit from L1 to the BitNames owner of a nickname.
class _NicknamePayForm extends StatelessWidget {
  final MoveModel model;
  final Future<void> Function() close;

  const _NicknamePayForm({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final l1 = activeTicker.name;
      final pay = model.nickname!;
      String sats(int? value) => value == null ? '—' : formatter.formatSats(value);
      SailMenuItem item(String label, VoidCallback run) =>
          SailMenuItem(onSelected: run, child: SailText.primary13(label));
      final wallets = GetIt.I.get<WalletReaderProvider>().fundingWallets();
      final error = model.moveError ?? model.readError;
      return ModernPanel(
        title: 'Peg',
        close: close,
        locked: model.working,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if ((model.overBalance ? model.blocker : null) ?? error ?? model.blocker case final text?)
              ModernFormError(text),
            ModernButton('Send $l1', loading: model.working, onPressed: model.canMove ? model.move : null),
          ],
        ),
        children: [
          ModernAmountField(controller: model.amount, onMax: model.maxSats == null ? null : model.fillMax),
          Column(
            spacing: 8,
            children: [
              _MoveBox(
                key: const ValueKey('move_l1'),
                icon: SailSVGAsset.layers,
                title: wallets.length > 1 || model.paidByOther ? '$l1 · ${model.wallet?.name ?? ''}' : l1,
                subtitle: sats(model.l1Sats),
                menu: wallets.length > 1
                    ? () => fundingWalletItems(
                        wallets,
                        model.fundingBalances,
                        selected: model.walletId,
                        onSelected: model.selectWallet,
                      )
                    : null,
              ),
              _MoveBox(
                key: const ValueKey('move_nickname'),
                icon: SailSVGAsset.atSign,
                color: chainColor(BinaryType.BINARY_TYPE_BITNAMES),
                title: model.chain == null ? 'No sidechain' : moveChainLabel(model.chain!),
                subtitle: '@${pay.name}',
                menu: null,
              ),
            ],
          ),
          const SizedBox(height: modernGap),
          ModernFeeRow('Mainchain Fee', key: const ValueKey('move_mainchain_fee'), controller: model.depositFeeText),
          if (model.depositFeeError case final error?) ModernCardError(error),
          Builder(
            builder: (context) => ModernSumRow(
              'Fee Target',
              depositFeeTargetLabel(model.depositFee.confTarget),
              key: const ValueKey('move_fee_target'),
              onTap: () => openRowMenu(context, [
                for (final target in depositFeeTargets)
                  item(depositFeeTargetLabel(target), () => model.setFeeTarget(target)),
              ]),
            ),
          ),
          ModernSumRow('Owner Address', shortId(pay.ownerAddress, keep: 6), chevron: false),
        ],
      );
    },
  );
}

class _NicknamePaid extends StatelessWidget {
  final MoveModel model;
  final Future<void> Function() close;

  const _NicknamePaid({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final moved = model.moved!;
    return ModernPanel(
      close: close,
      footer: ModernButton('Done', onPressed: close),
      children: [
        ModernDone(
          title: 'Sent ${GetIt.I.get<FormatterProvider>().formatSats(moved.sats)} to ${moved.to}',
          rows: [
            ModernValueRow('Arrives', moved.arrives),
            ModernValueRow('TXID', shortId(moved.txid), onTap: () => copyValue(context, 'TXID', moved.txid)),
          ],
        ),
      ],
    );
  }
}
