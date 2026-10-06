import 'package:bitwindow/providers/bip360p_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.pb.dart' as b360;

/// Seal coins in a BIP 345 vault: a slow, cancellable withdrawal with Key #1,
/// an immediate sweep to Key #2.
class VaultTab extends StatefulWidget {
  const VaultTab({super.key});

  @override
  State<VaultTab> createState() => _VaultTabState();
}

enum _ExitSpeed { twoWeeks, custom }

class _VaultTabState extends State<VaultTab> {
  Bip360pProvider get _provider => GetIt.I.get<Bip360pProvider>();
  BalanceProvider get _balances => GetIt.I.get<BalanceProvider>();

  final _recoveryKey = TextEditingController();
  final _customDelay = TextEditingController(text: '$defaultSpendDelayBlocks');
  _ExitSpeed _exitSpeed = _ExitSpeed.twoWeeks;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _provider.addListener(_seedFromConfig);
    _seedFromConfig();
  }

  /// Fill the form from the enforcer's config the first time it arrives.
  void _seedFromConfig() {
    final config = _provider.vault?.config;
    if (_seeded || config == null || !config.hasRecoveryKey()) {
      return;
    }
    _seeded = true;
    _recoveryKey.text = config.recoveryKey;
    if (config.spendDelayBlocks != defaultSpendDelayBlocks) {
      _exitSpeed = _ExitSpeed.custom;
      _customDelay.text = '${config.spendDelayBlocks}';
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _provider.removeListener(_seedFromConfig);
    _recoveryKey.dispose();
    _customDelay.dispose();
    super.dispose();
  }

  int get _spendDelay =>
      _exitSpeed == _ExitSpeed.twoWeeks ? defaultSpendDelayBlocks : int.tryParse(_customDelay.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_provider, _balances]),
      builder: (context, _) {
        final vault = _provider.vault;
        final ready = _provider.rpc.connected;
        return SingleChildScrollView(
          child: SailSkeletonizer(
            description: 'Waiting for the BIP360+ enforcer..',
            enabled: !ready,
            child: SailColumn(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Balances(vault: vault, unvaultedBtc: _balances.balance, error: _provider.error),
                _KeyOne(pubkey: vault?.config.triggerPubkey.hex.value ?? ''),
                _KeyTwo(controller: _recoveryKey, address: vault?.config.recoveryAddress ?? ''),
                _ExitSpeedRow(
                  speed: _exitSpeed,
                  customDelay: _customDelay,
                  onChanged: (v) => setState(() => _exitSpeed = v),
                ),
                SailRow(
                  spacing: SailStyleValues.padding12,
                  children: [
                    SailButton(label: 'Save vault settings', onPressed: ready ? _save : null),
                    SailButton(
                      label: 'Deposit',
                      variant: ButtonVariant.secondary,
                      onPressed: ready && vault?.hasConfig() == true ? _deposit : null,
                    ),
                    if (vault?.hasConfig() == true)
                      Expanded(
                        child: SailRow(
                          spacing: SailStyleValues.padding08,
                          children: [
                            SailText.secondary13('Vault address:'),
                            Flexible(child: SailText.primary13(vault!.config.vaultAddress, monospace: true)),
                            CopyButton(text: vault.config.vaultAddress),
                          ],
                        ),
                      ),
                  ],
                ),
                _Outputs(
                  outputs: vault?.outputs ?? const [],
                  tipHeight: vault?.tipHeight ?? 0,
                  onWithdraw: _withdraw,
                  onComplete: _complete,
                  onRecover: _recover,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _save() async {
    if (_spendDelay <= 0 || _spendDelay > 65535) {
      showSnackBar(context, 'Exit speed must be between 1 and 65535 blocks');
      return;
    }
    try {
      await _provider.configureVault(_recoveryKey.text, _spendDelay);
      if (mounted) {
        showSnackBar(context, 'Vault configured');
      }
    } catch (e) {
      if (mounted) {
        showSnackBar(context, 'Could not configure vault: $e');
      }
    }
  }

  Future<void> _deposit() async {
    final values = await promptFields(
      context,
      title: 'Deposit to vault',
      subtitle: 'A normal transaction from your BitWindow wallet to the vault address.',
      fields: const [('amount', 'Amount (BTC)')],
      confirmText: 'Deposit',
    );
    if (values == null || !mounted) {
      return;
    }
    await _run(() => _provider.deposit(_btcToSats(values['amount']!)), 'Deposited in');
  }

  Future<void> _withdraw(b360.VaultOutput output) async {
    final values = await promptFields(
      context,
      title: 'Withdraw from vault',
      subtitle:
          'Starts the slow path: after ${output.hasUnlockHeight() ? output.unlockHeight : _spendDelay} blocks the coins '
          'can be completed to the destination. Key #2 can cancel until then. Leave the amount empty to withdraw everything.',
      fields: const [('destination', 'Destination address'), ('amount', 'Amount (BTC), empty for all')],
      confirmText: 'Withdraw',
    );
    if (values == null || !mounted) {
      return;
    }
    final amount = values['amount']!.trim().isEmpty ? Int64.ZERO : _btcToSats(values['amount']!);
    await _run(() => _provider.triggerUnvault(output, values['destination']!, amount), 'Withdrawal triggered in');
  }

  Future<void> _complete(b360.VaultOutput output) =>
      _run(() => _provider.completeUnvault(output), 'Withdrawal completed in');

  Future<void> _recover(b360.VaultOutput output) async {
    final confirmed = await showThemedDialog<bool>(
      context: context,
      builder: (dialogContext) => SailAlertCard(
        title: 'Recover ${formatBitcoin(satoshiToBTC(output.valueSats.toInt()))}?',
        subtitle: 'Sweeps this output to the Key #2 recovery address right away.',
        confirmText: 'Recover',
        onConfirm: () async => Navigator.of(dialogContext).pop(true),
        onCancel: () async => Navigator.of(dialogContext).pop(false),
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await _run(() => _provider.recover(output), 'Recovered in');
  }

  Future<void> _run(Future<String> Function() action, String success) async {
    try {
      final txid = await action();
      if (mounted) {
        showSnackBar(context, '$success $txid');
      }
    } catch (e) {
      if (mounted) {
        showSnackBar(context, 'Failed: $e');
      }
    }
  }
}

Int64 _btcToSats(String btc) => Int64((double.parse(btc.trim()) * 100000000).round());

class _Balances extends StatelessWidget {
  final b360.GetVaultInfoResponse? vault;
  final double unvaultedBtc;
  final String? error;

  const _Balances({required this.vault, required this.unvaultedBtc, required this.error});

  @override
  Widget build(BuildContext context) {
    String fmt(Int64? sats) => formatBitcoin(satoshiToBTC(sats?.toInt() ?? 0));
    return SailRow(
      spacing: SailStyleValues.padding16,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            children: [
              SailText.primary20('Seal your coins away.', bold: true),
              SailText.secondary13(
                'Coins in the vault leave only through a delayed withdrawal Key #1 starts, '
                'or an immediate sweep to Key #2.',
              ),
              if (error != null) SailText.secondary13(error!, color: SailTheme.of(context).colors.error),
            ],
          ),
        ),
        SailCard(
          width: 360,
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            children: [
              SailText.primary13('Your unvaulted balance: ${formatBitcoin(unvaultedBtc)}'),
              SailText.primary13('Your vaulted balance: ${fmt(vault?.vaultedSats)}'),
              if ((vault?.unvaultingSats ?? Int64.ZERO) > Int64.ZERO)
                SailText.secondary13('Withdrawing: ${fmt(vault?.unvaultingSats)}'),
            ],
          ),
        ),
      ],
    );
  }
}

class _KeyOne extends StatelessWidget {
  final String pubkey;

  const _KeyOne({required this.pubkey});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: 'Key #1',
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        children: [
          SailRadioButton<bool>(
            value: true,
            groupValue: true,
            label: 'Default - Current Wallet (recommended)',
            onChanged: (_) {},
          ),
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              SizedBox(
                width: 420,
                child: SailTextField(
                  controller: TextEditingController(text: pubkey),
                  hintText: 'Set when the vault is configured',
                  readOnly: true,
                  monospace: true,
                ),
              ),
              CopyButton(text: pubkey),
            ],
          ),
          SailText.secondary13(
            'Derived from your 12 words and held by the BIP360+ enforcer. It puts funds into the vault\n'
            'and starts a withdrawal; funds come out slowly, and Key #2 can cancel until then.',
          ),
        ],
      ),
    );
  }
}

class _KeyTwo extends StatelessWidget {
  final TextEditingController controller;
  final String address;

  const _KeyTwo({required this.controller, required this.address});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: 'Key #2 -- Extraction Key',
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        children: [
          SizedBox(
            width: 420,
            child: SailTextField(
              controller: controller,
              hintText: 'xpub, descriptor or address',
              helperText: address.isEmpty ? null : 'Recovers to $address',
              monospace: true,
            ),
          ),
          SailText.secondary13(
            "This key can cancel an attacker's slow withdrawal from your vault.\n"
            'It can also take funds out of the vault, quickly!\n'
            'Keep this key extra safe!!',
          ),
        ],
      ),
    );
  }
}

class _ExitSpeedRow extends StatelessWidget {
  final _ExitSpeed speed;
  final TextEditingController customDelay;
  final ValueChanged<_ExitSpeed> onChanged;

  const _ExitSpeedRow({required this.speed, required this.customDelay, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      children: [
        SailRow(
          spacing: SailStyleValues.padding16,
          children: [
            SailText.primary13('Vault Exit Speed:', bold: true),
            SailRadioButton<_ExitSpeed>(
              value: _ExitSpeed.twoWeeks,
              groupValue: speed,
              label: '2 weeks (recommended)',
              onChanged: onChanged,
            ),
            SailRadioButton<_ExitSpeed>(
              value: _ExitSpeed.custom,
              groupValue: speed,
              label: 'Custom',
              onChanged: onChanged,
            ),
            SizedBox(
              width: 160,
              child: SailTextField(
                controller: customDelay,
                hintText: 'Blocks',
                suffix: 'blocks',
                enabled: speed == _ExitSpeed.custom,
                textFieldType: TextFieldType.number,
              ),
            ),
          ],
        ),
        SailRow(
          spacing: SailStyleValues.padding16,
          children: [
            SailText.primary13('Allowance:', bold: true),
            SailText.secondary13('Key1 can withdraw ____ BTC per ____ week, with no delay.'),
            SailTooltip(
              message: 'Not enforced by this enforcer version: every withdrawal waits the full exit delay.',
              child: SailSVG.fromAsset(SailSVGAsset.iconInfo),
            ),
          ],
        ),
      ],
    );
  }
}

class _Outputs extends StatelessWidget {
  final List<b360.VaultOutput> outputs;
  final int tipHeight;
  final Future<void> Function(b360.VaultOutput) onWithdraw;
  final Future<void> Function(b360.VaultOutput) onComplete;
  final Future<void> Function(b360.VaultOutput) onRecover;

  const _Outputs({
    required this.outputs,
    required this.tipHeight,
    required this.onWithdraw,
    required this.onComplete,
    required this.onRecover,
  });

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: 'Vault outputs',
      subtitle: 'Tip height $tipHeight',
      child: SizedBox(
        height: 260,
        child: SailTable(
          getRowId: (i) => '${outputs[i].txid.hex.value}:${outputs[i].vout}',
          rowCount: outputs.length,
          emptyPlaceholder: 'Nothing vaulted yet.',
          headerBuilder: (context) => const [
            SailTableHeaderCell(name: 'Output'),
            SailTableHeaderCell(name: 'Amount'),
            SailTableHeaderCell(name: 'State'),
            SailTableHeaderCell(name: 'Height'),
            SailTableHeaderCell(name: ''),
          ],
          rowBuilder: (context, i, selected) {
            final o = outputs[i];
            final id = '${o.txid.hex.value}:${o.vout}';
            return [
              SailTableCell(value: '${o.txid.hex.value.substring(0, 8)}…:${o.vout}', copyValue: id, monospace: true),
              SailTableCell(value: formatBitcoin(satoshiToBTC(o.valueSats.toInt()))),
              SailTableCell(value: _stateLabel(o)),
              SailTableCell(value: _heightLabel(o)),
              SailTableCell(value: '', child: _actions(o)),
            ];
          },
        ),
      ),
    );
  }

  String _stateLabel(b360.VaultOutput o) => switch (o.state) {
    b360.VaultOutput_State.STATE_VAULTED => o.confirmedHeight == 0 ? 'Vaulted (pending)' : 'Vaulted',
    b360.VaultOutput_State.STATE_UNVAULTING => 'Withdrawing to ${o.targetAddress}',
    b360.VaultOutput_State.STATE_UNVAULT_READY => 'Ready to complete',
    _ => 'Unknown',
  };

  String _heightLabel(b360.VaultOutput o) {
    if (o.confirmedHeight == 0) {
      return 'unconfirmed';
    }
    if (o.unlockHeight > 0) {
      return 'unlocks at ${o.unlockHeight}';
    }
    return '${o.confirmedHeight}';
  }

  Widget _actions(b360.VaultOutput o) {
    final confirmed = o.confirmedHeight > 0;
    return SailRow(
      spacing: SailStyleValues.padding04,
      children: switch (o.state) {
        b360.VaultOutput_State.STATE_VAULTED => [
          SailButton(label: 'withdraw', insideTable: true, disabled: !confirmed, onPressed: () => onWithdraw(o)),
          SailButton(
            label: 'recover',
            variant: ButtonVariant.outline,
            insideTable: true,
            disabled: !confirmed,
            onPressed: () => onRecover(o),
          ),
        ],
        b360.VaultOutput_State.STATE_UNVAULTING => [
          SailButton(
            label: 'cancel',
            variant: ButtonVariant.outline,
            insideTable: true,
            disabled: !confirmed,
            onPressed: () => onRecover(o),
          ),
        ],
        b360.VaultOutput_State.STATE_UNVAULT_READY => [
          SailButton(label: 'complete', insideTable: true, onPressed: () => onComplete(o)),
          SailButton(
            label: 'recover',
            variant: ButtonVariant.outline,
            insideTable: true,
            onPressed: () => onRecover(o),
          ),
        ],
        _ => const [],
      },
    );
  }
}

/// Ask for a few text values. Returns null when dismissed.
Future<Map<String, String>?> promptFields(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<(String, String)> fields,
  required String confirmText,
}) {
  final controllers = {for (final (key, _) in fields) key: TextEditingController()};
  return showThemedDialog<Map<String, String>>(
    context: context,
    builder: (dialogContext) => Center(
      child: SizedBox(
        width: 512,
        child: SailCard(
          title: title,
          subtitle: subtitle,
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (key, hint) in fields)
                SailTextField(controller: controllers[key]!, hintText: hint, label: hint),
              SailRow(
                spacing: SailStyleValues.padding08,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SailButton(
                    label: 'Cancel',
                    variant: ButtonVariant.outline,
                    onPressed: () async => Navigator.of(dialogContext).pop(),
                  ),
                  SailButton(
                    label: confirmText,
                    onPressed: () async => Navigator.of(
                      dialogContext,
                    ).pop({for (final e in controllers.entries) e.key: e.value.text}),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
