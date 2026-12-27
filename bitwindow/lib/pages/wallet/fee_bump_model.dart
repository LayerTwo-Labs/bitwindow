import 'dart:async';

import 'package:bitwindow/pages/wallet/bump_fee_choices.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

typedef FeeEstimate = ({double? rate, String? error});

/// A new fee rate for an unconfirmed transaction, and the plan of the backend for it.
abstract class FeeBumpModel extends BaseViewModel {
  static const estimateTargets = [1, 3, 6];

  final String txid;

  FeeBumpModel(this.txid);

  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();

  final TextEditingController rateController = TextEditingController();
  DateTime _rateChangedAt = DateTime.now();

  // Counts the previews asked for. A slower answer to an older question must
  // not overwrite the newer one the user reads.
  int _requestId = 0;
  bool loading = true;
  bool sending = false;

  /// A preview failed: the plan on screen answers an older question.
  bool stale = false;
  String? failure;

  /// The estimate of each target in blocks that has an answer.
  final Map<int, FeeEstimate> estimates = {};
  int? _target;

  int? get rate => typedFeeRate(rateController.text).rate;

  String? get rateError => typedFeeRate(rateController.text).error;

  /// The target in blocks whose estimate gives the rate of the field.
  int? get target =>
      _target ?? estimateTargets.where((target) => rate != null && estimates[target]?.rate?.ceil() == rate).firstOrNull;

  @override
  void dispose() {
    rateController.dispose();
    super.dispose();
  }

  /// Reads the plan for the rate of the field. The result stores it.
  Future<void Function()> readPreview(String walletId);

  String errorText(Object error);

  String _activeWallet() => _walletReader.activeWalletId ?? (throw Exception('No active wallet'));

  /// A failure of a preview for a typed rate shows when the rate stayed the
  /// same for [feePreviewErrorDelay].
  Future<void> loadPreview({bool typed = false}) async {
    final requestId = ++_requestId;
    if (rateError != null) {
      // The plan on screen answers no rate the field holds.
      loading = false;
      stale = true;
      failure = null;
      notifyListeners();
      return;
    }
    loading = true;
    failure = null;
    notifyListeners();
    try {
      final store = await readPreview(_activeWallet());
      if (disposed || requestId != _requestId) {
        return;
      }
      store();
      stale = false;
      loading = false;
      notifyListeners();
    } catch (e) {
      if (disposed || requestId != _requestId) {
        return;
      }
      void showError() {
        failure = errorText(e);
        // The plan on screen belongs to a question this one failed to answer.
        stale = true;
        loading = false;
        notifyListeners();
      }

      final wait = feePreviewErrorWait(_rateChangedAt);
      if (!typed || wait <= Duration.zero) {
        showError();
        return;
      }
      Timer(wait, () {
        if (!disposed && requestId == _requestId) {
          showError();
        }
      });
    }
  }

  void rateChanged() {
    _rateChangedAt = DateTime.now();
    // The plan on screen belongs to the rate before this keystroke, and so does
    // any answer still in flight. Both go stale here, or a fast press
    // broadcasts a fee the user never read.
    _requestId++;
    _target = null;
    loading = true;
    stale = false;
    failure = null;
    notifyListeners();
    unawaited(loadPreview(typed: true));
  }

  Future<FeeEstimate> _estimate(int target) =>
      dialogFeeRate(target, (target) => feeRateForTarget(target, walletId: _walletReader.activeWalletId));

  Future<void> loadEstimates() => Future.wait([
    for (final target in estimateTargets)
      _estimate(target).then((estimate) {
        estimates[target] = estimate;
        notifyListeners();
      }),
  ]);

  Future<void> applyEstimate(int? confTarget) async {
    if (confTarget == null || sending) {
      return;
    }
    final requestId = ++_requestId;
    loading = true;
    stale = false;
    failure = null;
    notifyListeners();
    final estimate = await _estimate(confTarget);
    // A rate typed while the estimate ran is newer than the estimate.
    if (disposed || requestId != _requestId) {
      return;
    }
    estimates[confTarget] = estimate;
    final rate = estimate.rate;
    if (rate == null) {
      failure = estimate.error;
      loading = false;
      stale = true;
      notifyListeners();
      return;
    }
    _target = confTarget;
    rateController.text = rate.ceil().toString();
    await loadPreview();
  }

  /// Runs [send] one time. Null with [failure] when it fails, or when the page closed.
  Future<T?> _send<T>(String verb, Future<T> Function(String walletId) send, String Function(T) newTxid) async {
    sending = true;
    failure = null;
    notifyListeners();
    try {
      final result = await send(_activeWallet());
      if (disposed) {
        GetIt.I<Logger>().i('sent ${newTxid(result)} to $verb $txid');
        return null;
      }
      // The network holds the new transaction already. A refresh that fails
      // changes nothing about that, so it never reports the send as failed.
      unawaited(_transactions.fetch());
      return result;
    } catch (e) {
      if (disposed) {
        GetIt.I<Logger>().e('failed to $verb $txid: $e');
        return null;
      }
      failure = errorText(e);
      sending = false;
      notifyListeners();
      return null;
    }
  }
}

/// The transaction that took the place of another one, and whether the note went with it.
typedef Replacement = ({String txid, bool noteSaved});

/// Replaces an unconfirmed transaction with one that pays a higher fee, or
/// cancels it. The numbers come from the preview of the backend.
class BumpFeeModel extends FeeBumpModel {
  BumpFeeModel(super.txid);

  ConsolidationProvider get _consolidation => GetIt.I.get<ConsolidationProvider>();

  wmpb.PreviewBumpFeeResponse? preview;
  int? _feeFromVout;

  /// The user selects the output that pays the fee.
  bool pickOutput = false;

  wmpb.BumpFeePlan? get plan => switch (preview) {
    final preview? when preview.hasPlan() => preview.plan,
    _ => null,
  };

  BumpFeeChoices? get choices => switch (preview) {
    final preview? => BumpFeeChoices.of(preview, pickOutput: pickOutput),
    null => null,
  };

  int? get feeFromVout => _feeFromVout ?? plan?.feeFromVout;

  // Core adds a coin when the change cannot pay, so it replaces the
  // transaction even with no plan to show.
  bool get canReplace => (plan != null || (choices?.replaceWithoutPlan ?? false)) && !loading && !sending && !stale;

  bool get canCancel => !loading && !sending && !stale;

  @override
  String errorText(Object error) => isExpectedBootError(error)
      ? 'Could not read the mempool. Check Daemon Status, then try again.'
      : extractConnectException(error);

  @override
  Future<void Function()> readPreview(String walletId) async {
    final answer = await _wallet.previewBumpFee(
      walletId: walletId,
      txid: txid,
      newFeeRate: rate,
      feeFromVout: _feeFromVout,
    );
    return () {
      // A backend with no estimate suggests 0, and its reason says why.
      if (preview == null && rateController.text.isEmpty && answer.suggestedFeeRate > 0) {
        rateController.text = answer.suggestedFeeRate.toString();
      }
      preview = answer;
    };
  }

  void startPickOutput() {
    pickOutput = true;
    notifyListeners();
  }

  Future<void> selectOutput(int vout) async {
    _feeFromVout = vout;
    await loadPreview();
  }

  Future<Replacement> _follow(String walletId, String newTxid, String note) async {
    unawaited(_consolidation.followReplacement(walletId: walletId, oldTxid: txid, newTxid: newTxid));
    return (txid: newTxid, noteSaved: await _keepNote(walletId, newTxid, note));
  }

  /// Gives [note] to the replacement. False when the note did not save, because
  /// the network holds the replacement already.
  Future<bool> _keepNote(String walletId, String newTxid, String note) async {
    if (note.isEmpty) {
      return true;
    }
    try {
      await _transactions.saveNote(newTxid, note, walletId: walletId);
      return true;
    } catch (e) {
      GetIt.I<Logger>().e('failed to save the note of $newTxid: $e');
      return false;
    }
  }

  Future<Replacement?> replace() => _send('replace', (walletId) async {
    // The history drops the replaced row, so its note is read before the bump.
    final note = _transactions.noteOf(txid);
    final result = await _wallet.bumpFee(
      walletId: walletId,
      txid: txid,
      newFeeRate: rate,
      feeFromVout: _feeFromVout,
    );
    return _follow(walletId, result.newTxid, note);
  }, (result) => result.txid);

  Future<Replacement?> cancel(wmpb.CancelPlan cancel) => _send('cancel', (walletId) async {
    // The history drops the cancelled row, so its note is read before the cancel.
    final note = _transactions.noteOf(txid);
    final result = await _wallet.cancelTransaction(
      walletId: walletId,
      txid: txid,
      maxFeeSats: cancel.feeSats.toInt(),
    );
    // The cancel spends the same coins, so it also merges them.
    return _follow(walletId, result.replacementTxid, note);
  }, (result) => result.txid);
}

/// Says that [result] took the place of a transaction. [verb] is what the user did.
void showReplacement(BuildContext context, String verb, Replacement result) => showSailToast(
  context,
  result.noteSaved ? '$verb. New txid: ${result.txid}' : '$verb, but the note did not save. New txid: ${result.txid}',
  variant: result.noteSaved ? SailToastVariant.success : SailToastVariant.destructive,
);

/// Spends an unconfirmed output of [txid] with a child that lifts it to a
/// target fee rate.
class CpfpModel extends FeeBumpModel {
  CpfpModel(super.txid);

  wmpb.PreviewCpfpResponse? preview;

  @override
  String errorText(Object error) => isExpectedBootError(error)
      ? 'Could not accelerate the transaction. Check Daemon Status, then try again.'
      : extractConnectException(error);

  @override
  Future<void Function()> readPreview(String walletId) async {
    final answer = await _wallet.previewCpfp(walletId: walletId, parentTxid: txid, targetFeeRate: rate);
    return () {
      if (preview == null && rateController.text.isEmpty) {
        rateController.text = answer.targetFeeRate.toString();
      }
      preview = answer;
    };
  }

  /// The preview that the user can accelerate with, or null.
  wmpb.PreviewCpfpResponse? get ready {
    final preview = this.preview;
    final rate = this.rate;
    // An empty field asks for the backend's rate, so any target answers it.
    return preview != null &&
            preview.reason.isEmpty &&
            rateError == null &&
            (rate == null || preview.targetFeeRate.toInt() == rate)
        ? preview
        : null;
  }

  bool get canAccelerate => ready != null && !loading && !sending && !stale;

  /// The fee rate that the transaction and its unconfirmed parents pay now.
  double get paidRate {
    final vsize = preview!.paidForVsizeVbytes.toInt();
    return vsize == 0 ? 0.0 : preview!.paidForFeeSats.toInt() / vsize;
  }

  /// Gives the id of the child, or null with [failure] when it fails.
  Future<String?> accelerate(wmpb.PreviewCpfpResponse preview) => _send('accelerate', (walletId) async {
    final result = await _wallet.createCpfp(
      walletId: walletId,
      parentTxid: txid,
      parentVout: preview.parentVout,
      targetFeeRate: preview.targetFeeRate.toInt(),
    );
    return result.childTxid;
  }, (childTxid) => childTxid);
}
