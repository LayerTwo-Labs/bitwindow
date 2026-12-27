import 'dart:convert';

/// What one party owns inside a channel.
class ChannelBalance {
  final int sats;
  final List<int> shares;

  const ChannelBalance({required this.sats, required this.shares});

  /// Throws a [FormatException] when [json] is no balance.
  factory ChannelBalance.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) throw const FormatException('no channel balance');
    final sats = json['sats'];
    final shares = json['shares'];
    if (sats is! int || sats < 0 || shares is! List || shares.any((count) => count is! int || count < 0)) {
      throw const FormatException('no channel balance');
    }
    return ChannelBalance(sats: sats, shares: shares.cast<int>().toList());
  }

  Map<String, dynamic> toJson() => {'sats': sats, 'shares': shares};
}

/// A numbered split of a channel. [raw] is the JSON the node signs.
class ChannelStateData {
  final Map<String, dynamic> raw;

  const ChannelStateData(this.raw);

  /// Throws a [FormatException] when [json] is no state with two balances of one shape.
  static ChannelStateData parse(Object? json) {
    if (json is! Map<String, dynamic> ||
        json['channel_id'] is! String ||
        json['number'] is! int ||
        json['type'] is! String) {
      throw const FormatException('no channel state');
    }
    final balances = json['balances'];
    if (balances is! List || balances.length != 2) throw const FormatException('no channel state');
    final [first, second] = [for (final balance in balances) ChannelBalance.fromJson(balance)];
    if (first.shares.length != second.shares.length) throw const FormatException('no channel state');
    return ChannelStateData(json);
  }

  String get channelId => raw['channel_id'].toString();
  int get number => ((raw['number'] ?? 0) as num).toInt();
  bool get isClose => raw['type'] == 'Close';
  List<ChannelBalance> get balances => [
    for (final balance in (raw['balances'] as List? ?? [])) ChannelBalance.fromJson(balance),
  ];

  bool sameBalances(ChannelStateData other) =>
      jsonEncode([for (final b in balances) b.toJson()]) == jsonEncode([for (final b in other.balances) b.toJson()]);
}

enum ChannelStatus {
  opening('Waits for a signature'),
  unconfirmed('Opening'),
  open('Open'),
  closing('Closing'),
  ended('Ended');

  final String label;
  const ChannelStatus(this.label);
}

/// One channel of this wallet, as channel_list_mine reports it.
class OwnChannel {
  final String channelId;
  final String party;
  final Map<String, dynamic>? channel;
  final Map<String, dynamic> record;
  final ChannelStateData? agreed;
  final int? windowEnd;

  /// True for an opening this wallet built that the other party has yet to sign.
  final bool pendingOpen;

  const OwnChannel({
    required this.channelId,
    required this.party,
    required this.channel,
    required this.record,
    required this.agreed,
    required this.windowEnd,
    this.pendingOpen = false,
  });

  factory OwnChannel.fromJson(Map<String, dynamic> json, {bool pendingOpen = false}) => OwnChannel(
    channelId: json['channel_id'].toString(),
    party: json['party'].toString(),
    channel: json['channel'] as Map<String, dynamic>?,
    record: (json['record'] as Map<String, dynamic>?) ?? const {},
    agreed: json['agreed'] == null ? null : ChannelStateData(json['agreed'] as Map<String, dynamic>),
    windowEnd: (json['window_end'] as num?)?.toInt(),
    pendingOpen: pendingOpen,
  );

  static List<OwnChannel> listFromJson(Map<String, dynamic> json) {
    final waiting = {for (final id in (json['pending_opens'] as List? ?? [])) id.toString()};
    return [
      for (final entry in (json['channels'] as List? ?? []))
        OwnChannel.fromJson(
          entry as Map<String, dynamic>,
          pendingOpen: waiting.contains(entry['channel_id'].toString()),
        ),
    ];
  }

  String? get marketId => channel?['market_id']?.toString();
  List<String> get parties => [for (final address in (channel?['parties'] as List? ?? [])) address.toString()];
  int get window => ((channel?['window'] ?? 0) as num).toInt();
  int get stepFeeSats => ((channel?['step_fee_sats'] ?? 0) as num).toInt();
  int get reserveSats => ((channel?['reserve_sats'] ?? 0) as num).toInt();

  /// 0 or 1: the place of this wallet's party in every pair of balances.
  int get myIndex => parties.indexOf(party) == 1 ? 1 : 0;
  String? get otherParty => parties.length == 2 ? parties[1 - myIndex] : null;

  Map<String, dynamic>? get _pending => channel?['pending'] as Map<String, dynamic>?;

  /// The number of a posted state that waits out its window.
  int? get pendingNumber => (_pending?['number'] as num?)?.toInt();

  /// The split of the posted state, in the order of the parties.
  List<ChannelBalance> get pendingBalances => [
    for (final balance in (_pending?['balances'] as List? ?? [])) ChannelBalance.fromJson(balance),
  ];

  bool get postedByMe => _pending != null && (_pending!['poster'] == 'One' ? 1 : 0) == myIndex;

  bool get restored => record['restored'] == true;
  bool get signedClose => record['signed_close'] == true;
  bool get hasEvidence => record['evidence'] != null;

  /// The states this party signed, lowest first.
  List<ChannelStateData> get signed => [
    for (final state in (record['signed'] as List? ?? [])) ChannelStateData(state as Map<String, dynamic>),
  ]..sort((a, b) => a.number.compareTo(b.number));

  /// The signed states held from the other party, as the node wrote them.
  List<Map<String, dynamic>> get held => [
    for (final state in (record['held'] as List? ?? [])) state as Map<String, dynamic>,
  ];

  /// The highest update the other party signed, which this party may post alone.
  Map<String, dynamic>? get postable {
    final updates = held.where((signed) => (signed['state'] as Map?)?['type'] != 'Close').toList()
      ..sort((a, b) => ChannelStateData(b['state']).number.compareTo(ChannelStateData(a['state']).number));
    return updates.firstOrNull;
  }

  /// The number of the latest state both parties signed. The opening is state 1.
  int get stateNumber => agreed?.number ?? 1;

  int get trades => (stateNumber - 1) ~/ 2;

  /// The latest split both parties signed.
  List<ChannelBalance> get balances {
    if (agreed case final state?) return state.balances;
    return [
      for (final balance in (channel?['opening'] as List? ?? [])) ChannelBalance.fromJson(balance),
    ];
  }

  ChannelBalance? get mine => balances.length == 2 ? balances[myIndex] : null;
  ChannelBalance? get theirs => balances.length == 2 ? balances[1 - myIndex] : null;

  ChannelStatus get status {
    if (pendingOpen) return ChannelStatus.opening;
    if (record['gone_height'] != null) return ChannelStatus.ended;
    if (channel == null) return ChannelStatus.unconfirmed;
    if (_pending != null) return ChannelStatus.closing;
    return ChannelStatus.open;
  }

  /// A restored record neither signs nor posts.
  bool get canSign => status == ChannelStatus.open && !restored && !signedClose;

  /// The close of the latest agreed state, unsigned.
  Map<String, dynamic> get closeState => {
    'channel_id': channelId,
    'number': stateNumber,
    'type': 'Close',
    'balances': [for (final balance in balances) balance.toJson()],
  };
}

/// 12000 as 12,000.
String formatCount(int value) =>
    value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (match) => '${match[1]},');

/// A balance in words: "12,000 sats · 400 Yes". [labels] names each share slot.
String describeBalance(ChannelBalance balance, List<String> labels) => [
  '${formatCount(balance.sats)} sats',
  for (final (index, shares) in balance.shares.indexed)
    if (shares > 0) '${formatCount(shares)} ${index < labels.length ? labels[index] : 'shares'}',
].join(' · ');

enum ChannelMessageKind {
  /// An opening that needs the signature of the party that puts shares in.
  open,

  /// The signature that answers [open].
  openSigned,

  /// A trade: the update signed by its proposer, and the unsigned lock-in.
  propose,

  /// The update and the lock-in, signed by the party that accepted.
  accept,

  /// The lock-in signed by the proposer, which makes the trade final.
  finish,

  /// A signed close, which the receiver puts on chain.
  close,
}

/// What two parties of a channel copy to each other.
class ChannelMessage {
  static const _tag = 'truthcoin_channel';

  final ChannelMessageKind kind;
  final String channelId;
  final Map<String, dynamic> body;

  const ChannelMessage(this.kind, this.channelId, this.body);

  String encode() => jsonEncode({_tag: 1, 'kind': kind.name, 'channel_id': channelId, ...body});

  /// Null when [text] is no channel message.
  static ChannelMessage? decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text.trim());
    } catch (_) {
      return null;
    }
    if (json is! Map<String, dynamic> || json[_tag] != 1) return null;
    final name = json['kind'];
    final kind = ChannelMessageKind.values.where((kind) => kind.name == name).firstOrNull;
    final id = json['channel_id'];
    if (kind == null || id is! String) return null;
    return ChannelMessage(kind, id, json);
  }

  Map<String, dynamic>? map(String key) => switch (body[key]) {
    final Map<String, dynamic> value => value,
    _ => null,
  };
}
