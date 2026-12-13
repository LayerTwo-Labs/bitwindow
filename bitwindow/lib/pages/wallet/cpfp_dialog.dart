import 'dart:async';

import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// Spends an unconfirmed output of [txid] with a child that lifts it to a
/// target fee rate. The fee, the size and what comes back come from the
/// backend preview, so the user reads the numbers the child pays.
class CpfpDialog extends StatefulWidget {
  final String txid;

  const CpfpDialog({super.key, required this.txid});

  @override
  State<CpfpDialog> createState() => _CpfpDialogState();
}

class _CpfpDialogState extends State<CpfpDialog> {
  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();

  final TextEditingController _rateController = TextEditingController();
  DateTime _rateChangedAt = DateTime.now();

  wmpb.PreviewCpfpResponse? _preview;
  // A slower answer to an older rate must not overwrite the newer one.
  int _requestId = 0;
  bool _loading = true;
  bool _sending = false;
  // Set when a preview fails: the plan on screen answers an older rate.
  bool _stale = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPreview());
  }

  @override
  void dispose() {
    _rateController.dispose();
    super.dispose();
  }

  String _plainError(Object error) {
    if (isExpectedBootError(error)) {
      return 'Could not accelerate the transaction. Check Daemon Status, then try again.';
    }
    return extractConnectException(error);
  }

  int? get _rate => typedFeeRate(_rateController.text).rate;

  String? get _rateError => typedFeeRate(_rateController.text).error;

  Future<void> _loadPreview({bool typed = false}) async {
    final requestId = ++_requestId;
    if (_rateError != null) {
      // The plan on screen answers no rate the field holds.
      setState(() {
        _loading = false;
        _stale = true;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }
      final preview = await _wallet.previewCpfp(walletId: walletId, parentTxid: widget.txid, targetFeeRate: _rate);
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        if (_preview == null && _rateController.text.isEmpty) {
          _rateController.text = preview.targetFeeRate.toString();
        }
        _preview = preview;
        _stale = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      void showError() => setState(() {
        _error = _plainError(e);
        _stale = true;
        _loading = false;
      });
      final wait = feePreviewErrorWait(_rateChangedAt);
      if (!typed || wait <= Duration.zero) {
        showError();
        return;
      }
      Timer(wait, () {
        if (mounted && requestId == _requestId) {
          showError();
        }
      });
    }
  }

  void _onRateChanged(String _) {
    _rateChangedAt = DateTime.now();
    // The plan on screen belongs to the rate before this keystroke.
    setState(() {
      _requestId++;
      _loading = true;
      _stale = false;
      _error = null;
    });
    unawaited(_loadPreview(typed: true));
  }

  Future<void> _applyEstimate(int? confTarget) async {
    if (confTarget == null || _sending) {
      return;
    }
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _stale = false;
      _error = null;
    });
    final (:rate, :error) = await dialogFeeRate(
      confTarget,
      (target) => feeRateForTarget(target, walletId: _walletReader.activeWalletId),
    );
    // A rate typed while the estimate ran is newer than the estimate.
    if (!mounted || requestId != _requestId) {
      return;
    }
    if (rate == null) {
      setState(() {
        _error = error;
        _loading = false;
        _stale = true;
      });
      return;
    }
    _rateController.text = rate.ceil().toString();
    await _loadPreview();
  }

  Future<void> _accelerate(wmpb.PreviewCpfpResponse preview) async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }
      final result = await _wallet.createCpfp(
        walletId: walletId,
        parentTxid: widget.txid,
        parentVout: preview.parentVout,
        targetFeeRate: preview.targetFeeRate.toInt(),
      );
      if (!mounted) {
        GetIt.I<Logger>().i('accelerated ${widget.txid} with ${result.childTxid}');
        return;
      }
      showSailToast(context, 'Accelerated! Child txid: ${result.childTxid}', variant: SailToastVariant.success);
      Navigator.of(context).pop();
      // The network holds the child already. A refresh that fails changes
      // nothing about that.
      unawaited(_transactions.fetch());
    } catch (e) {
      if (!mounted) {
        GetIt.I<Logger>().e('failed to accelerate ${widget.txid}: $e');
        return;
      }
      setState(() {
        _error = _plainError(e);
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final rate = _rate;
    // An empty field asks for the backend's rate, so any target answers it.
    final ready =
        preview != null &&
        preview.reason.isEmpty &&
        _rateError == null &&
        (rate == null || preview.targetFeeRate.toInt() == rate);
    final failed = preview == null && !_loading && _error != null;

    return PopScope(
      canPop: !_sending,
      child: SignDialog(
        title: 'Accelerate (CPFP)',
        maxWidth: 520,
        busy: _sending,
        button: SailButton(
          label: _sending ? 'Accelerating...' : 'Accelerate',
          onPressed: ready ? () => _accelerate(preview) : null,
          disabled: !ready || _loading || _sending || _stale,
        ),
        child: failed
            ? SailInlineError(_error!)
            : preview == null
            ? const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: LoadingIndicator()),
              )
            : SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._transactionDetails(preview),
                  ..._target(preview),
                  if (_loading && !_sending)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox.square(dimension: 16, child: LoadingIndicator()),
                    ),
                  if (_error != null) SailInlineError(_error!),
                ],
              ),
      ),
    );
  }

  List<Widget> _transactionDetails(wmpb.PreviewCpfpResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    final count = preview.paidForCount;
    final vsize = preview.paidForVsizeVbytes.toInt();
    final rate = vsize == 0 ? 0.0 : preview.paidForFeeSats.toInt() / vsize;
    return [
      SailText.primary13('This transaction', bold: true),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [SailStackedDetail(label: 'Transaction ID', value: widget.txid)],
      ),
      SailDetailGroup(
        fill: SailDetailFill.canvas,
        children: [
          SailDetailLine(
            label: 'Waits on',
            value: '$count unconfirmed transaction${count == 1 ? '' : 's'} · $vsize vB',
          ),
          SailDetailLine(
            label: 'Fee now',
            value:
                '${formatter.formatSats(preview.paidForFeeSats.toInt())} · '
                '${rate.toStringAsFixed(1)} ${activeTicker.feeRate}',
          ),
        ],
      ),
    ];
  }

  List<Widget> _target(wmpb.PreviewCpfpResponse preview) {
    final formatter = GetIt.I<FormatterProvider>();
    return [
      SailText.primary13('Target fee rate', bold: true),
      SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          Expanded(
            child: SailTextField(
              controller: _rateController,
              textFieldType: TextFieldType.number,
              hintText: preview.suggestedFeeRate.toString(),
              enabled: !_sending,
              onChanged: _onRateChanged,
              errorText: _rateError,
              suffixWidget: SailText.secondary13(activeTicker.feeRate),
            ),
          ),
          SailDropdownButton<int>(
            value: null,
            hint: 'Estimate',
            items: [
              SailDropdownItem(value: 1, label: 'Fast · 1 block'),
              SailDropdownItem(value: 3, label: 'Medium · 3 blocks'),
              SailDropdownItem(value: 6, label: 'Slow · 6 blocks'),
            ],
            onChanged: (confTarget) => unawaited(_applyEstimate(confTarget)),
          ),
        ],
      ),
      if (_rateError == null && preview.reason.isEmpty)
        SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            SailDetailLine(
              label: 'Child fee',
              value:
                  '${formatter.formatSats(preview.childFeeSats.toInt())} · '
                  '${preview.childVsizeVbytes} vB',
            ),
            SailDetailLine(label: 'Comes back', value: formatter.formatSats(preview.amountBackSats.toInt())),
            SailDetailLine(
              label: 'Package rate',
              value: '${preview.packageFeeRateSatVb.toStringAsFixed(1)} ${activeTicker.feeRate}',
            ),
          ],
        )
      else if (_rateError == null)
        SailInlineError(_reason(preview.reason)),
    ];
  }

  String _reason(String reason) => '${reason[0].toUpperCase()}${reason.substring(1)}.';
}
