import 'dart:async';

import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

enum BitNameEventKind { reserved, registered, updated, paymail }

/// One BitNames action found in a block.
class BitNameEvent {
  final BitNameEventKind kind;
  final int height;

  /// The time of the mainchain block that merge mined it.
  final DateTime? time;

  /// The name the event is about; a reservation hides its name.
  final String? nameHash;

  /// The ID of a BitNames II name that changed, and what changed.
  final String? nameId;
  final String? change;

  /// The address a paymail paid, or the ID of a BitNames II name.
  final String? address;
  final int? sats;
  final String? memo;

  const BitNameEvent({
    required this.kind,
    required this.height,
    this.time,
    this.nameHash,
    this.nameId,
    this.change,
    this.address,
    this.sats,
    this.memo,
  });
}

/// Reads every BitNames block once, newest first, and keeps what each did.
class BitNamesChain extends ChangeNotifier {
  static const _pageSize = 50;

  BitnamesRPC get _rpc => GetIt.I.get<BitnamesRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  final Map<int, String> _hashes = {};
  final Map<int, List<BitNameEvent>> _events = {};
  final Map<int, DateTime> _times = {};

  /// The block that registered each name hash.
  final Map<String, BitNameEvent> registrations = {};

  int? tip;
  bool _scanning = false;
  bool _again = false;
  String? error;

  late final SidechainTipWatch _tipWatch;

  BitNamesChain() {
    _tipWatch = SidechainTipWatch(bitnamesChainType(_rpc), () => unawaited(scan()));
    unawaited(scan());
  }

  /// Every event, newest first.
  List<BitNameEvent> get events {
    final heights = _events.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final h in heights) ..._events[h]!.reversed];
  }

  /// The time of a block that is read.
  DateTime? timeOf(int height) => _times[height];

  /// How many blocks are read, out of the chain's height plus genesis.
  int get scanned => _hashes.length;

  Future<void> scan() async {
    if (_scanning) {
      _again = true;
      return;
    }
    _scanning = true;
    try {
      do {
        _again = false;
        await _scanFromTip();
      } while (_again);
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      _scanning = false;
      notifyListeners();
    }
  }

  Future<void> _scanFromTip() async {
    int? from;
    for (;;) {
      final page = await _orchestrator.explorer.listBlocks(
        _rpc.chain.registryKey,
        beforeHeight: from,
        limit: _pageSize,
      );
      if (page.isEmpty) return;
      if (from == null) tip = page.first.height;
      for (final block in page) {
        if (_hashes[block.height] == block.hash) {
          // A block read before means every block below it is read too.
          return;
        }
        _read(block.height, block.hash, block.blockTime.toInt(), await _rpc.getBlock(block.hash));
      }
      notifyListeners();
      if (page.last.height == 0 || page.length < _pageSize) return;
      from = page.last.height - 1;
    }
  }

  void _read(int height, String hash, int seconds, Map<String, dynamic>? block) {
    final time = seconds > 0 ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000) : null;
    registrations.removeWhere((_, e) => e.height == height);
    _hashes[height] = hash;
    if (time != null) _times[height] = time;
    _events[height] = blockEvents(height, time, block);
    for (final event in _events[height]!) {
      if (event.kind == BitNameEventKind.registered) {
        registrations[event.nameHash!] = event;
      }
    }
  }

  @override
  void dispose() {
    _tipWatch.dispose();
    super.dispose();
  }
}

/// The BitNames actions in one block's JSON, in block order.
List<BitNameEvent> blockEvents(int height, DateTime? time, Map<String, dynamic>? block) {
  final txs = (block?['body'] as Map<String, dynamic>?)?['transactions'] as List<dynamic>? ?? const [];
  final events = <BitNameEvent>[];
  for (final tx in txs.cast<Map<String, dynamic>>()) {
    final data = tx['data'];
    if (data is Map<String, dynamic>) {
      if (data.containsKey('BitNameReservation')) {
        events.add(BitNameEvent(kind: BitNameEventKind.reserved, height: height, time: time));
      }
      final registration = data['BitNameRegistration'];
      if (registration is Map<String, dynamic>) {
        events.add(
          BitNameEvent(
            kind: BitNameEventKind.registered,
            height: height,
            time: time,
            nameHash: registration['name_hash'] as String?,
          ),
        );
      }
      final update = data['BitNameUpdate'];
      if (update is Map<String, dynamic>) {
        events.add(BitNameEvent(kind: BitNameEventKind.updated, height: height, time: time));
      }
      final op = data['BitName'];
      if (op is Map<String, dynamic>) {
        events.add(_nameOp(op, height, time));
      }
    }
    for (final output in (tx['outputs'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>()) {
      final memo = output['memo'];
      final content = output['content'];
      final sats = content is Map<String, dynamic> ? (content['BitcoinSats'] ?? content['Value']) as num? : null;
      if (memo is String && memo.isNotEmpty && sats != null) {
        events.add(
          BitNameEvent(
            kind: BitNameEventKind.paymail,
            height: height,
            time: time,
            address: bitnamesOutputOwner(output),
            sats: sats.toInt(),
            memo: memo,
          ),
        );
      }
    }
  }
  return events;
}

/// The event of a BitNames II operation, such as `{'SetPayload': {'id': '1739-0129', …}}`.
BitNameEvent _nameOp(Map<String, dynamic> op, int height, DateTime? time) {
  final MapEntry(key: kind, value: fields) = op.entries.first;
  if (fields case {'name': {'name_hash': final String hash}} when kind == 'Register') {
    return BitNameEvent(kind: BitNameEventKind.registered, height: height, time: time, nameHash: hash);
  }
  return BitNameEvent(
    kind: BitNameEventKind.updated,
    height: height,
    time: time,
    nameId: fields is Map<String, dynamic> ? fields['id'] as String? : null,
    change: kind.replaceAllMapped(RegExp('(?<!^)[A-Z]'), (m) => ' ${m[0]}').toLowerCase(),
  );
}
