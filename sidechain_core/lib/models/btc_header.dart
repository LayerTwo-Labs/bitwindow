/// One BTC header of the CoinShift BTC header chain.
class BtcHeaderInfo {
  final int height;
  final String hash;
  final String prevHash;
  final int version;
  final String merkleRoot;
  final int time;
  final String bits;
  final int nonce;
  final String chainwork;
  final int medianTimePast;

  /// The L2 block that added the header, -1 for the anchor.
  final int arrivedL2Height;
  final bool inBestChain;
  final String raw;

  const BtcHeaderInfo({
    required this.height,
    required this.hash,
    required this.prevHash,
    required this.version,
    required this.merkleRoot,
    required this.time,
    required this.bits,
    required this.nonce,
    required this.chainwork,
    required this.medianTimePast,
    required this.arrivedL2Height,
    required this.inBestChain,
    required this.raw,
  });

  factory BtcHeaderInfo.fromJson(Map<String, dynamic> json) => BtcHeaderInfo(
    height: (json['height'] as num).toInt(),
    hash: json['hash'] as String,
    prevHash: json['prev_hash'] as String? ?? '',
    version: (json['version'] as num?)?.toInt() ?? 0,
    merkleRoot: json['merkle_root'] as String? ?? '',
    time: (json['time'] as num?)?.toInt() ?? 0,
    bits: json['bits'] as String? ?? '',
    nonce: (json['nonce'] as num?)?.toInt() ?? 0,
    chainwork: json['chainwork'] as String? ?? '',
    medianTimePast: (json['median_time_past'] as num?)?.toInt() ?? 0,
    arrivedL2Height: (json['arrived_l2_height'] as num?)?.toInt() ?? -1,
    inBestChain: json['in_best_chain'] as bool? ?? false,
    raw: json['raw'] as String? ?? '',
  );

  String get shortHash => hash.length <= 8 ? hash : '${hash.substring(0, 8)}…';

  /// The chainwork as 0x-hex without leading zeros.
  String get chainworkDisplay {
    final trimmed = chainwork.replaceFirst(RegExp('^0+'), '');
    return '0x${trimmed.isEmpty ? '0' : trimmed}';
  }

  String get bitsDisplay => '0x$bits';

  String get arrivedDisplay => arrivedL2Height < 0 ? '—' : '$arrivedL2Height';
}

/// What relay_btc_headers did.
class RelayBtcHeadersResult {
  final String? txid;
  final String? pendingTxid;
  final int count;
  final int? firstHeight;
  final int? lastHeight;
  final int sourceTipHeight;
  final String sourceTipHash;
  final String? note;

  const RelayBtcHeadersResult({
    this.txid,
    this.pendingTxid,
    required this.count,
    this.firstHeight,
    this.lastHeight,
    required this.sourceTipHeight,
    required this.sourceTipHash,
    this.note,
  });

  factory RelayBtcHeadersResult.fromJson(Map<String, dynamic> json) => RelayBtcHeadersResult(
    txid: json['txid'] as String?,
    pendingTxid: json['pending_txid'] as String?,
    count: (json['count'] as num?)?.toInt() ?? 0,
    firstHeight: (json['first_height'] as num?)?.toInt(),
    lastHeight: (json['last_height'] as num?)?.toInt(),
    sourceTipHeight: (json['source_tip_height'] as num?)?.toInt() ?? 0,
    sourceTipHash: json['source_tip_hash'] as String? ?? '',
    note: json['note'] as String?,
  );
}
