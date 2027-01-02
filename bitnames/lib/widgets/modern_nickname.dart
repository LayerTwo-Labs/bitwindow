import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/providers/nickname_claims.dart';
import 'package:bitnames/routing/router.dart';
import 'package:bitnames/utils/nickname.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sail_ui/shell/parent_chain_moves.dart';

String _sats(int sats) => formatSatoshis(sats);

ParentChainMoves? get _moves => GetIt.I.isRegistered<ParentChainMoves>() ? GetIt.I.get<ParentChainMoves>() : null;

/// The L1 deposits of this wallet into BitNames that BitNames does not let spend yet.
List<WaitingPeg> ownWaitingPegs(BitnamesProvider names) => [
  for (final peg in _moves?.waitingPegs(names.rpc.chain.slot, depositMaturity) ?? const <WaitingPeg>[])
    if (names.walletAddresses.contains(parseDepositAddress(peg.address)?.address)) peg,
];

/// Opens Move into BitNames, or the parent chain tab in a sidechain app of its own.
Future<void> pegToBitnames(BuildContext context, BitnamesProvider names) async {
  if (_moves case final moves?) {
    return moves.peg(context, names.rpc.chain.slot);
  }
  return GetIt.I.get<ChainNavigator>().openTab(const ParentChainRoute());
}

/// Opens Move from L1 to the owner of [name] that [readOwner] gives at the tap, or null in a sidechain app of its own.
Future<void> Function()? payNickname(BuildContext context, String name, Future<String> Function() readOwner) =>
    switch (_moves) {
      final moves? => () async {
        final String owner;
        try {
          owner = await readOwner();
        } catch (e) {
          if (context.mounted) {
            showSailToast(context, 'Could not read the owner of $name: $e');
          }
          return;
        }
        if (context.mounted) {
          await moves.payNickname(context, name: name, ownerAddress: owner);
        }
      },
      null => null,
    };

int? _parseSats(String text) {
  final digits = text.replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^\d{1,16}$').hasMatch(digits) ? int.parse(digits) : null;
}

/// "Get a nickname": a name field and what the chain says about the name.
class NicknameFindPanel extends StatefulWidget {
  /// The page under the panel.
  final BuildContext page;
  final Future<void> Function() close;

  /// Opens the page of a name of the chain.
  final Future<void> Function(BuildContext page, String hash) openName;

  const NicknameFindPanel({super.key, required this.page, required this.close, required this.openName});

  @override
  State<NicknameFindPanel> createState() => _NicknameFindPanelState();
}

class _NicknameFindPanelState extends State<NicknameFindPanel> {
  final _name = TextEditingController();
  final _postage = TextEditingController(text: '$defaultPostageSats');
  final names = GetIt.I.get<BitnamesProvider>();
  final claims = GetIt.I.get<NicknameClaims>();
  bool _claiming = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _postage.dispose();
    super.dispose();
  }

  Future<void> _claim(BuildContext context, String name, int? postage) async {
    setState(() {
      _claiming = true;
      _error = null;
    });
    try {
      final claim = await claims.claim(name, postage);
      if (context.mounted) {
        ModernPanelStack.of(context).push(
          (_) => NicknameClaimReceipt(claim: claim, page: widget.page, close: widget.close, openName: widget.openName),
        );
      }
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) {
        setState(() => _claiming = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([names, claims, _name, _postage, ?_moves]),
    builder: (context, _) {
      final name = _name.text.trim();
      final hash = nameHash(name);
      final record = name.isEmpty ? null : names.byHash(hash);
      final claim = name.isEmpty ? null : claims.claimOf(hash);
      final result = name.isEmpty || !names.initialized
          ? null
          : findResult(
              taken: record != null,
              owned: names.ownedHashes.contains(hash),
              claim: claim == null ? null : claims.stateOf(claim),
            );
      final postageText = _postage.text.trim();
      final postage = postageText.isEmpty ? null : _parseSats(postageText);
      final ticker = activeTicker;
      final body = <Widget>[];
      Widget? footer;
      switch (result) {
        case FindAvailable():
          final short = names.availableSats < claimSats;
          final waiting = ownWaitingPegs(names).isNotEmpty;
          body.addAll([
            ModernFactRow(icon: SailSVGAsset.circleCheck, positive: true, title: '$name is available'),
            if (short && waiting)
              ModernFactRow(
                icon: SailSVGAsset.hourglass,
                accent: true,
                title: 'Waiting for your peg',
                subtitle: 'Your ${ticker.symbol} is ready to spend after $depositMaturity ${ticker.name} blocks.',
              )
            else if (short)
              ModernFactRow(
                icon: SailSVGAsset.wallet,
                title: 'BitNames wallet is empty',
                subtitle:
                    'A nickname costs ${_sats(claimSats)}. Peg ${ticker.symbol} from ${ticker.name} to BitNames first.',
              ),
            ModernSumRow(
              'Postage fee',
              postage == null ? '' : _sats(postage),
              key: const ValueKey('nickname_postage'),
              onTap: () async => ModernPanelStack.of(context).push((_) => _PostagePanel(postage: _postage)),
            ),
          ]);
          footer = !short
              ? ModernButton(
                  'Get nickname',
                  loading: _claiming,
                  onPressed: postageText.isNotEmpty && postage == null ? null : () => _claim(context, name, postage),
                )
              : waiting
              ? const ModernButton('Get nickname', onPressed: null)
              : ModernButton('Peg ${ticker.symbol}', onPressed: () => pegToBitnames(widget.page, names));
        case FindTaken():
          final key = record?.details.xpubkey;
          body.addAll([
            ModernFactRow(
              icon: SailSVGAsset.atSign,
              title: '$name is taken',
              subtitle: 'You can send BTC and messages to this nickname.',
            ),
            if (record?.details.paymailFeeSats case final fee?) ModernValueRow('Postage fee', _sats(fee)),
            if (key != null) ModernValueRow('Encryption key', shortId(key)),
          ]);
          footer = ModernButton(
            'Send message',
            onPressed: () => GetIt.I.get<ChainNavigator>().openTab(const PaymailTabRoute()),
          );
        case FindYours():
          body.add(ModernRow(icon: SailSVGAsset.atSign, title: '$name is yours', onTap: null, dim: false));
          footer = ModernButton(
            'Open nickname',
            secondary: true,
            onPressed: () async {
              await widget.close();
              if (widget.page.mounted) {
                await widget.openName(widget.page, hash);
              }
            },
          );
        case FindConfirming(:final confirmations):
          body.add(
            ModernFactRow(
              icon: SailSVGAsset.hourglass,
              accent: true,
              title: '$name is confirming',
              subtitle: '$confirmations of 2 confirmations',
            ),
          );
        case null:
      }
      return ModernPanel(
        title: 'Get a nickname',
        close: widget.close,
        busy: _claiming,
        footer: footer,
        children: [
          ModernField(
            key: const ValueKey('nickname_name'),
            controller: _name,
            label: 'Name',
            autofocus: true,
            trailing: SailSVG.fromAsset(
              SailSVGAsset.search,
              width: 18,
              height: 18,
              color: SailTheme.of(context).colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (names.error case final error?) ModernCardError(error),
          ...body,
          if (_error case final error?) ModernFormError(error),
        ],
      );
    },
  );
}

class _PostagePanel extends StatelessWidget {
  final TextEditingController postage;

  const _PostagePanel({required this.postage});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: postage,
    builder: (context, _) {
      final text = postage.text.trim();
      final stack = ModernPanelStack.of(context);
      return ModernPanel(
        title: 'Postage fee',
        close: stack.pop,
        footer: ModernButton('Done', onPressed: text.isNotEmpty && _parseSats(text) == null ? null : stack.pop),
        children: [
          const ModernText('Postage is the amount other people must pay you for sending you a message.', maxLines: 4),
          const SizedBox(height: 16),
          ModernField(
            key: const ValueKey('nickname_postage_field'),
            controller: postage,
            label: 'Postage in sats',
            keyboardType: TextInputType.number,
            autofocus: true,
          ),
        ],
      );
    },
  );
}

String claimTitle(String name, ClaimState state) => switch (state) {
  ClaimConfirming() => 'Registering $name',
  ClaimLost() => '$name is taken',
  _ => '$name is yours',
};

/// The history of [claim] in [state].
List<ReceiptStep> claimSteps(NicknameClaim claim, ClaimState state) {
  final sent = ReceiptStep('Reservation tx sent', receiptTime(claim.reservedAt), ReceiptStepState.done);
  const confirmed = ReceiptStep('Confirmed', '', ReceiptStepState.done);
  return switch (state) {
    ClaimConfirming(:final confirmations) => [
      sent,
      ReceiptStep('Registering', '$confirmations of 2 confirmations', ReceiptStepState.current),
    ],
    ClaimLost() => [
      sent,
      const ReceiptStep('Claim lost', 'An older claim got this nickname.', ReceiptStepState.failed),
    ],
    ClaimNotFinal(:final daysLeft) => [
      sent,
      confirmed,
      ReceiptStep('Final', 'In ~${daysText(daysLeft)}', ReceiptStepState.current),
    ],
    ClaimFinal() => [
      sent,
      confirmed,
      ReceiptStep(
        'Final',
        'On ${DateFormat('d MMMM').format(claim.reservedAt.add(finalDelay).toLocal())}',
        ReceiptStepState.done,
      ),
    ],
  };
}

/// The receipt of a nickname claim of the wallet.
class NicknameClaimReceipt extends StatelessWidget {
  final NicknameClaim claim;
  final BuildContext page;
  final Future<void> Function() close;
  final Future<void> Function(BuildContext page, String hash) openName;

  const NicknameClaimReceipt({
    super.key,
    required this.claim,
    required this.page,
    required this.close,
    required this.openName,
  });

  @override
  Widget build(BuildContext context) {
    final claims = GetIt.I.get<NicknameClaims>();
    return ListenableBuilder(
      listenable: Listenable.merge([claims, claims.names]),
      builder: (context, _) {
        final claim =
            claims.claims.firstWhereOrNull((c) => c.reservationTxid == this.claim.reservationTxid) ?? this.claim;
        final state = claims.stateOf(claim);
        final stack = ModernPanelStack.maybeOf(context);
        Future<void> openNickname() async {
          await close();
          if (page.mounted) {
            await openName(page, nameHash(claim.name));
          }
        }

        return ModernReceipt(
          close: close,
          icon: SailSVGAsset.atSign,
          color: chainColor(BinaryType.BINARY_TYPE_BITNAMES) ?? SailTheme.of(context).colors.orange,
          title: claimTitle(claim.name, state),
          rows: [txidRow(context, claim.reservationTxid)],
          steps: claimSteps(claim, state),
          error: claims.error,
          buttons: [
            switch (state) {
              ClaimConfirming() => ModernButton(
                'View in explorer',
                onPressed: () => GetIt.I.get<ChainNavigator>().openTab(const ExplorerRoute()),
              ),
              ClaimLost() => ModernButton(
                'Try another',
                onPressed: () async => stack == null
                    ? close()
                    : stack.push((_) => NicknameFindPanel(page: page, close: close, openName: openName)),
              ),
              _ => ModernButton('Open nickname', onPressed: openNickname),
            },
          ],
          more: [
            if (state is ClaimConfirming || state is ClaimNotFinal) ...[
              const ModernGroupTitle('Other Actions'),
              ModernRow(
                icon: SailSVGAsset.clock,
                title: 'Why is this taking time?',
                onTap: stack == null ? null : () async => stack.push((_) => _WhyPanel(close: stack.pop)),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Why a claim takes days.
class _WhyPanel extends StatelessWidget {
  final Future<void> Function() close;

  const _WhyPanel({required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Why is this taking time?',
    close: close,
    children: [
      for (final text in const [
        'Registering a nickname takes two steps. First the name is reserved privately as a hash, then revealed and '
            'registered one block later.',
        'This keeps anyone from seeing the name early and taking it first, so the oldest claim wins.',
        'For about 3 days after registration, an older claim can still take the name, and it cannot be sent to '
            'someone else.',
        'Your wallet handles both steps automatically, so you do not need to do anything.',
      ]) ...[ModernText(text, maxLines: 6), const SizedBox(height: 16)],
    ],
  );
}
