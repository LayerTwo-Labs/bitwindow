/// One header of a CoinShift guest header chain (BTC, LTC or BCH; all have the 80-byte Bitcoin layout).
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

  /// First and last 3 bytes: the leading bytes of a PoW hash are zeros.
  String get shortHash => hash.length <= 12 ? hash : '${hash.substring(0, 6)}...${hash.substring(hash.length - 6)}';

  /// The chainwork as 0x-hex without leading zeros.
  String get chainworkDisplay {
    final trimmed = chainwork.replaceFirst(RegExp('^0+'), '');
    return '0x${trimmed.isEmpty ? '0' : trimmed}';
  }

  String get bitsDisplay => '0x$bits';

  String get arrivedDisplay => arrivedL2Height < 0 ? '—' : '$arrivedL2Height';
}

/// Which BTC, LTC or BCH header chain CoinShift tracks (btc_chain_info, ltc_chain_info, bch_chain_info): fabricated
/// test headers (from a local regtest BTC guest, or forged by CoinShift for LTC and BCH), or real mainnet headers from
/// a checkpoint.
class BtcChainInfo {
  /// `btc`, `ltc`, `bch` or `xmr`.
  final String chain;

  /// `test` or `real`.
  final String mode;

  /// `regtest`, `bitcoin`, `litecoin` or `bitcoincash`.
  final String guestNetwork;
  final int anchorHeight;
  final String anchorHash;
  final int tipHeight;

  /// `core`, `esplora`, `electrum` or `forge` (test LTC and BCH); null with no source.
  final String? sourceKind;
  final String? sourceHost;
  final int? sourceTip;
  final String? sourceError;

  const BtcChainInfo({
    this.chain = 'btc',
    required this.mode,
    required this.guestNetwork,
    required this.anchorHeight,
    required this.anchorHash,
    required this.tipHeight,
    this.sourceKind,
    this.sourceHost,
    this.sourceTip,
    this.sourceError,
  });

  factory BtcChainInfo.fromJson(Map<String, dynamic> json) => BtcChainInfo(
    chain: json['chain'] as String? ?? 'btc',
    mode: json['mode'] as String? ?? 'test',
    guestNetwork: json['guest_network'] as String? ?? '',
    anchorHeight: (json['anchor_height'] as num?)?.toInt() ?? 0,
    anchorHash: json['anchor_hash'] as String? ?? '',
    tipHeight: (json['tip_height'] as num?)?.toInt() ?? 0,
    sourceKind: json['source_kind'] as String?,
    sourceHost: json['source_host'] as String?,
    sourceTip: (json['source_tip'] as num?)?.toInt(),
    sourceError: json['source_error'] as String?,
  );

  bool get isReal => mode == 'real';

  bool get isLtc => chain == 'ltc';

  bool get isXmr => chain == 'xmr';

  bool get isBch => chain == 'bch';

  /// Test LTC and BCH headers have no source: CoinShift forges them when asked.
  bool get isForged => sourceKind == 'forge';

  /// `BTC`, `LTC`, `BCH` or `XMR`.
  String get symbol => chain.toUpperCase();

  /// The tag after a BTC height: `mainnet` or `test`.
  String get tag => isReal ? 'mainnet' : 'test';

  /// Whether CoinShift is still behind its source.
  bool get syncing => sourceTip != null && tipHeight < sourceTip!;

  /// One line naming the mode and where the headers come from.
  String get modeLine {
    if (!isReal) {
      if (isLtc) return 'Test headers: forged by CoinShift under Litecoin regtest rules (not real Litecoin)';
      if (isBch) return 'Test headers: forged by CoinShift under Bitcoin Cash regtest rules (not real Bitcoin Cash)';
      return 'Test headers: local regtest BTC guest (not real Bitcoin)';
    }
    final coin = switch (chain) {
      'xmr' => 'Monero',
      'ltc' => 'Litecoin',
      'bch' => 'Bitcoin Cash',
      _ => 'Bitcoin',
    };
    final node = isBch ? 'Bitcoin Cash Node' : '$coin Core node';
    final source = switch (sourceKind) {
      'esplora' => 'the Esplora API at ${sourceHost ?? '?'}',
      'electrum' => 'the Electrum server at ${sourceHost ?? '?'}',
      'core' => 'the $node at ${sourceHost ?? '?'}',
      'monerod' => 'the monerod at ${sourceHost ?? '?'}',
      _ => 'no source',
    };
    return 'Real $coin mainnet headers from $source, checkpoint $anchorHeight';
  }

  /// CoinShift's tip against its source's tip.
  String get syncLine {
    if (isForged) return 'CoinShift tip $tipHeight; new test headers are forged when you relay';
    if (sourceError != null) return 'CoinShift tip $tipHeight; source unreachable: $sourceError';
    if (sourceTip == null) return 'CoinShift tip $tipHeight; no $symbol source configured';
    return 'CoinShift tip $tipHeight / source tip $sourceTip${syncing ? ' (syncing)' : ''}';
  }
}

/// One Monero header CoinShift holds (xmr_header_tip, xmr_headers): its hashing blob's fields, and the difficulty
/// CoinShift computed for it.
class XmrHeaderInfo {
  final int height;
  final String id;
  final String prevId;
  final int majorVersion;
  final int minorVersion;
  final int timestamp;
  final int nonce;
  final int txCount;

  /// Decimal; null for the checkpoint's oldest header.
  final String? difficulty;
  final String cumulativeDifficulty;

  /// The L2 block that added the header, -1 for the checkpoint.
  final int arrivedL2Height;
  final bool inBestChain;
  final String raw;

  const XmrHeaderInfo({
    required this.height,
    required this.id,
    this.prevId = '',
    this.majorVersion = 16,
    this.minorVersion = 16,
    required this.timestamp,
    this.nonce = 0,
    this.txCount = 1,
    this.difficulty,
    this.cumulativeDifficulty = '0',
    this.arrivedL2Height = -1,
    this.inBestChain = true,
    this.raw = '',
  });

  factory XmrHeaderInfo.fromJson(Map<String, dynamic> json) => XmrHeaderInfo(
    height: (json['height'] as num).toInt(),
    id: json['id'] as String,
    prevId: json['prev_id'] as String? ?? '',
    majorVersion: (json['major_version'] as num?)?.toInt() ?? 0,
    minorVersion: (json['minor_version'] as num?)?.toInt() ?? 0,
    timestamp: (json['timestamp'] as num?)?.toInt() ?? 0,
    nonce: (json['nonce'] as num?)?.toInt() ?? 0,
    txCount: (json['tx_count'] as num?)?.toInt() ?? 0,
    difficulty: json['difficulty'] as String?,
    cumulativeDifficulty: json['cumulative_difficulty'] as String? ?? '0',
    arrivedL2Height: (json['arrived_l2_height'] as num?)?.toInt() ?? -1,
    inBestChain: json['in_best_chain'] as bool? ?? false,
    raw: json['raw'] as String? ?? '',
  );

  /// First and last 3 bytes, like the BTC and LTC hashes.
  String get shortId => id.length <= 12 ? id : '${id.substring(0, 6)}...${id.substring(id.length - 6)}';

  /// The difficulty with thousands separators, or a dash.
  String get difficultyDisplay => difficulty == null ? '—' : groupDigitText(difficulty!);

  String get arrivedDisplay => arrivedL2Height < 0 ? '—' : '$arrivedL2Height';
}

/// [digits] with a comma every three digits.
String groupDigitText(String digits) => digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// What relay_btc_headers, relay_ltc_headers, relay_bch_headers or relay_xmr_headers did.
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
    sourceTipHash: json['source_tip_hash'] as String? ?? json['source_tip_id'] as String? ?? '',
    note: json['note'] as String?,
  );
}
