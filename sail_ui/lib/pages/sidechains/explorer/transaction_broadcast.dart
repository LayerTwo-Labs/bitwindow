import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// True when [chain] takes a signed transaction from this explorer.
bool explorerSupportsBroadcast(String chain) => chain == 'bitnames' || chain == 'bitassets';

/// True when [transaction] waits in the mempool of a chain that rebroadcasts.
bool explorerTransactionHasActions(String chain, pb.Transaction transaction) =>
    explorerSupportsBroadcast(chain) && !transaction.confirmed && transaction.kind != pb.Kind.KIND_DEPOSIT;

const broadcastAccepted = 'The node accepted the transaction.';
const broadcastPending = 'The transaction remains pending until a block includes it.';

/// What the node does with a transaction that it accepted.
String broadcastRelay(int peerCount) =>
    peerCount == 0 ? 'No peers are connected. The node will retry.' : 'The node will relay the transaction to peers.';

/// Sends a pending transaction to the peers again, or copies it.
class RebroadcastModel extends ChangeNotifier {
  final ExplorerModel _explorer;
  final String _txid;
  bool _disposed = false;

  bool busy = false;
  String? error;
  String? notice;
  pb.RebroadcastTransactionResponse? response;

  RebroadcastModel(this._explorer, this._txid);

  Future<void> _run(Future<void> Function() action) async {
    if (busy) {
      return;
    }
    busy = true;
    error = null;
    notice = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      error = e.toString();
    } finally {
      busy = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<void> rebroadcast() => _run(() async {
    response = null;
    response = await _explorer.rebroadcastTransaction(_txid);
  });

  /// Puts the signed transaction on the clipboard.
  Future<void> copy() => _run(() async {
    await Clipboard.setData(ClipboardData(text: await _explorer.signedTransaction(_txid)));
    notice = 'The signed transaction is on the clipboard.';
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ExplorerTransactionActions extends StatefulWidget {
  final ExplorerModel model;
  final pb.Transaction transaction;
  final ValueChanged<ExplorerTarget> onOpen;

  const ExplorerTransactionActions({super.key, required this.model, required this.transaction, required this.onOpen});

  @override
  State<ExplorerTransactionActions> createState() => ExplorerTransactionActionsState();
}

class ExplorerTransactionActionsState extends State<ExplorerTransactionActions> {
  late final RebroadcastModel _actions = RebroadcastModel(widget.model, widget.transaction.txid)
    ..addListener(() => setState(() {}));

  /// Puts the signed transaction on the clipboard.
  Future<void> copy() => _actions.copy();

  @override
  void dispose() {
    _actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!explorerTransactionHasActions(widget.model.chain, widget.transaction)) {
      return const SizedBox.shrink();
    }
    final response = _actions.response;
    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: double.infinity,
          child: SailButton(label: 'Rebroadcast', disabled: _actions.busy, onPressed: _actions.rebroadcast),
        ),
        if (_actions.error case final error?)
          SailText.primary13(error, color: SailTheme.of(context).colors.error, overflow: TextOverflow.visible),
        if (_actions.notice case final notice?) SailText.secondary13(notice),
        if (response != null)
          _BroadcastResult(txid: response.txid, peerCount: response.peerCount, onOpen: widget.onOpen),
      ],
    );
  }
}

class ExplorerBroadcastButton extends StatefulWidget {
  final ExplorerModel model;
  final ValueChanged<ExplorerTarget> onOpen;

  const ExplorerBroadcastButton({super.key, required this.model, required this.onOpen});

  @override
  State<ExplorerBroadcastButton> createState() => _ExplorerBroadcastButtonState();
}

class _ExplorerBroadcastButtonState extends State<ExplorerBroadcastButton> {
  bool _open = false;

  Future<void> _showForm() async {
    if (_open) {
      return;
    }
    setState(() => _open = true);
    try {
      final txid = await showThemedDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _BroadcastDialog(model: widget.model),
      );
      if (mounted && txid != null) {
        widget.onOpen(ExplorerTarget.transaction(txid));
      }
    } finally {
      if (mounted) {
        setState(() => _open = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!explorerSupportsBroadcast(widget.model.chain)) {
      return const SizedBox.shrink();
    }
    return SailRowMenuButton(
      items: () => [
        SailMenuItem(onSelected: _showForm, child: SailText.primary12('Broadcast Transaction')),
      ],
    );
  }
}

/// Sends a signed transaction that the user pastes.
class BroadcastModel extends ChangeNotifier {
  final ExplorerModel _explorer;
  final TextEditingController transaction = TextEditingController();

  /// True until the node answers.
  bool busy = false;
  String? error;
  pb.BroadcastTransactionResponse? response;

  BroadcastModel(this._explorer);

  String get subtitle => 'Paste the full signed transaction JSON for ${_explorer.chain}.';

  String? _invalid(String text) {
    if (text.trim().isEmpty) {
      return 'Paste a signed transaction.';
    }
    try {
      return jsonDecode(text) is Map<String, dynamic> ? null : 'The signed transaction must be a JSON object.';
    } on FormatException {
      return 'The signed transaction contains invalid JSON.';
    }
  }

  Future<void> broadcast() async {
    if (busy || response != null) {
      return;
    }
    final text = transaction.text;
    error = _invalid(text);
    if (error != null) {
      notifyListeners();
      return;
    }
    busy = true;
    notifyListeners();
    try {
      response = await _explorer.broadcastTransaction(text);
    } catch (e) {
      error = e.toString();
    } finally {
      busy = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    transaction.dispose();
    super.dispose();
  }
}

class _BroadcastDialog extends StatefulWidget {
  final ExplorerModel model;

  const _BroadcastDialog({required this.model});

  @override
  State<_BroadcastDialog> createState() => _BroadcastDialogState();
}

class _BroadcastDialogState extends State<_BroadcastDialog> {
  late final BroadcastModel _model = BroadcastModel(widget.model)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final response = _model.response;
    final busy = _model.busy;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: SailTheme.of(context).chrome.radiusLarge),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
          child: SingleChildScrollView(
            child: SailCard(
              title: 'Broadcast Transaction',
              subtitle: _model.subtitle,
              error: _model.error,
              withCloseButton: true,
              onClose: () async {
                if (busy) {
                  return;
                }
                Navigator.of(context).pop();
              },
              child: SailColumn(
                spacing: SailStyleValues.padding16,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (response != null)
                    _BroadcastResult(txid: response.txid, peerCount: response.peerCount)
                  else
                    SailTextarea(
                      controller: _model.transaction,
                      label: 'Signed Transaction JSON',
                      placeholder: 'Paste the signed transaction JSON',
                      minLines: 5,
                      maxLines: 8,
                      autofocus: true,
                      enabled: !busy,
                      monospace: true,
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: response != null
                        ? SailButton(
                            label: 'Open Transaction',
                            onPressed: () async => Navigator.of(context).pop(response.txid),
                          )
                        : SailButton(label: 'Broadcast', disabled: busy, onPressed: _model.broadcast),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BroadcastResult extends StatelessWidget {
  final String txid;
  final int peerCount;

  /// Null hides the Open Transaction button, for a host that holds its own.
  final ValueChanged<ExplorerTarget>? onOpen;

  const _BroadcastResult({required this.txid, required this.peerCount, this.onOpen});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13(broadcastAccepted),
        SailText.secondary13(broadcastRelay(peerCount)),
        SailText.secondary13(broadcastPending),
        SailText.primary13(txid, monospace: true, overflow: TextOverflow.visible),
        if (onOpen != null)
          SailButton(
            label: 'Open Transaction',
            variant: ButtonVariant.secondary,
            onPressed: () async => onOpen!(ExplorerTarget.transaction(txid)),
          ),
      ],
    );
  }
}
