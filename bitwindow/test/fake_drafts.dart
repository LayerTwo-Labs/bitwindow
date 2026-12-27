import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';

/// The saved transactions of a test wallet. The coins of an unsent one are locked.
class FakeDrafts extends ChangeNotifier implements PsbtDraftProvider {
  @override
  List<PsbtDraft> drafts = [];

  @override
  Set<String> get lockedOutpoints => {
    for (final d in drafts)
      if (d.txid.isEmpty) ...d.inputs,
  };

  @override
  bool isBroadcastPending(String id) => false;

  @override
  DraftSigningStatus? statusFor(String id) => null;

  @override
  PsbtDraft? draftSpending(String outpoint) =>
      drafts.where((d) => d.txid.isEmpty && d.inputs.contains(outpoint)).firstOrNull;

  @override
  String? modelError;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
