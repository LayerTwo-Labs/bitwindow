import 'dart:convert';

/// Type of outpoint in a UTXO
enum OutpointType {
  deposit,
  regular,
  coinbase,
  unsuccessfulWithdrawal,

  // truthcoin specific types
  payout,

  // bitname specific types
  bitnameReservation,
  bitname,

  // bitasset specific types
  bitAsset,
  bitAssetControl,
  ammLpToken,
}

/// One outpoint of a UTXO: the text form to show, and the kind it names.
class Outpoint {
  final String id;
  final OutpointType type;

  const Outpoint(this.id, this.type);

  /// Reads the externally tagged form every sidechain node writes.
  factory Outpoint.fromJson(Map<String, dynamic> json) {
    final regular = json['Regular'];
    if (regular is Map<String, dynamic>) {
      return Outpoint('${regular['txid']}:${regular['vout']}', OutpointType.regular);
    }
    final coinbase = json['Coinbase'];
    if (coinbase is Map<String, dynamic>) {
      return Outpoint('${coinbase['txid'] ?? coinbase['merkle_root']}:${coinbase['vout']}', OutpointType.coinbase);
    }
    final payout = json['Payout'];
    if (payout is Map<String, dynamic>) {
      return Outpoint('${payout['hash']}:${payout['vout']}', OutpointType.payout);
    }
    final unsuccessfulWithdrawal = json['UnsuccessfulWithdrawal'];
    if (unsuccessfulWithdrawal is Map<String, dynamic>) {
      return Outpoint(
        '${unsuccessfulWithdrawal['m6id']}:${unsuccessfulWithdrawal['vout']}',
        OutpointType.unsuccessfulWithdrawal,
      );
    }
    final deposit = json['Deposit'];
    if (deposit is String) {
      return Outpoint(deposit, OutpointType.deposit);
    }
    throw FormatException('unknown outpoint kind: ${json.keys.join(', ')}');
  }
}

/// Represents a generic sidechain UTXO
class SidechainUTXO {
  final String outpoint;
  final String address;
  final int valueSats;
  final OutpointType type;

  /// confirmed is false while a block still has to carry this coin. A node
  /// lists only mined coins, so the orchestrator adds the rest.
  final bool confirmed;

  /// withdrawal is true for an output a pending withdrawal bundle locks.
  final bool withdrawal;

  final bool spendable;

  /// The output content kind.
  final UtxoKind kind;

  SidechainUTXO({
    required this.outpoint,
    required this.address,
    required this.valueSats,
    required this.type,
    this.confirmed = true,
    this.withdrawal = false,
    this.spendable = true,
    this.kind = UtxoKind.value,
  });

  /// The sats that a withdrawal output locks: its value and its mainchain fee. 0 for any other coin.
  int get lockedSats => withdrawal ? valueSats : 0;

  factory SidechainUTXO.fromJson(Map<String, dynamic> json) {
    final outpoint = Outpoint.fromJson(json['outpoint'] as Map<String, dynamic>);
    final content = json['output']['content'] as Map<String, dynamic>;
    final (kind, valueSats) = _contentValue(content);
    return SidechainUTXO(
      outpoint: outpoint.id,
      address: json['output']['address'] as String,
      valueSats: valueSats,
      type: outpoint.type,
      confirmed: json['confirmed'] as bool? ?? true,
      withdrawal: kind == UtxoKind.withdrawal,
      spendable: (kind == UtxoKind.value || kind == UtxoKind.withdrawal) && (json['spendable'] as bool? ?? true),
      kind: kind,
    );
  }

  static List<SidechainUTXO> fromJsonList(List<dynamic> json) {
    return json.map((item) => SidechainUTXO.fromJson(item as Map<String, dynamic>)).toList();
  }
}

/// Represents a Bitnames UTXO that extends the base SidechainUTXO
class BitnamesUTXO extends SidechainUTXO {
  final String content; // The full content as a JSON string

  BitnamesUTXO({
    required super.outpoint,
    required super.address,
    required super.valueSats,
    required super.type,
    required super.confirmed,
    super.withdrawal,
    required this.content,
  });

  @override
  int get lockedSats => lockedContentSats(jsonDecode(content) as Map<String, dynamic>);

  factory BitnamesUTXO.fromJson(Map<String, dynamic> json) {
    final outpoint = Outpoint.fromJson(json['outpoint'] as Map<String, dynamic>);
    final output = json['output'] as Map<String, dynamic>;
    String outpointStr = outpoint.id;
    OutpointType type = outpoint.type;

    // Get value from content
    int valueSats = 0;
    // A BitNames II reservation is a bare string.
    final content = switch (output['content']) {
      final Map<String, dynamic> content => content,
      final kind => {'$kind': null},
    };
    if (content.containsKey('BitcoinSats')) {
      valueSats = content['BitcoinSats'] as int;
    } else if (content.containsKey('BitNameReservation')) {
      // For BitNameReservation, value is 0
      type = OutpointType.bitnameReservation;
      valueSats = 0;
    } else if (content.containsKey('BitName')) {
      // For BitName, value is 0
      type = OutpointType.bitname;
      valueSats = 0;
    }

    return BitnamesUTXO(
      outpoint: outpointStr,
      address: bitnamesOutputOwner(output) ?? '',
      valueSats: valueSats,
      type: type,
      confirmed: json['confirmed'] as bool? ?? true,
      withdrawal: withdrawalContent(content) != null,
      content: jsonEncode(content),
    );
  }

  /// The hash of the BitName this coin holds, or null for any other coin.
  String? get bitNameHash =>
      type == OutpointType.bitname ? (jsonDecode(content) as Map<String, dynamic>)['BitName'] as String? : null;
}

/// The address that holds a BitNames output. An output of a BitNames II name gives the ID of the name.
String? bitnamesOutputOwner(Map<String, dynamic> output) => switch (output['owner']) {
  {'Address': final String address} => address,
  {'Name': {'id': final String id}} => id,
  _ => output['address'] as String?,
};

/// The hashes of the BitNames that the coins hold.
Set<String> ownedBitNames(Iterable<SidechainUTXO> utxos) =>
    utxos.whereType<BitnamesUTXO>().map((utxo) => utxo.bitNameHash).nonNulls.toSet();

/// The content kind of a sidechain output.
enum UtxoKind { value, withdrawal, swapOffer, swapReserved, swapProven, unknown }

/// The kind and value of an output content; an unknown kind is worth 0.
(UtxoKind, int) _contentValue(Map<String, dynamic> content) {
  int sats(Object? v) => v is num ? v.toInt() : 0;
  final value = content['Value'];
  if (value != null) return (UtxoKind.value, sats(value));
  final withdrawal = content['Withdrawal'];
  if (withdrawal is Map<String, dynamic>) return (UtxoKind.withdrawal, _withdrawalSats(withdrawal));
  final offer = content['SwapOffer'];
  if (offer is Map<String, dynamic>) return (UtxoKind.swapOffer, sats(offer['escrow_sats']));
  final reserved = content['SwapReserved'];
  if (reserved is Map<String, dynamic>) {
    final terms = reserved['terms'];
    final bond = terms is Map<String, dynamic> ? sats(terms['bond_sats']) : 0;
    return (UtxoKind.swapReserved, sats(reserved['escrow_sats']) + bond);
  }
  final proven = content['SwapProven'];
  if (proven is Map<String, dynamic>) return (UtxoKind.swapProven, sats(proven['amount_sats']));
  return (UtxoKind.unknown, 0);
}

/// The withdrawal that an output [content] holds, or null for any other output.
Map<String, dynamic>? withdrawalContent(Map<String, dynamic> content) =>
    switch (content['Withdrawal'] ?? content['BitcoinWithdrawal']) {
      final Map<String, dynamic> withdrawal => withdrawal,
      _ => null,
    };

/// The sats that a withdrawal output with [content] locks. 0 for any other output.
int lockedContentSats(Map<String, dynamic> content) => switch (withdrawalContent(content)) {
  final withdrawal? => _withdrawalSats(withdrawal),
  null => 0,
};

/// A withdrawal output locks its value and its mainchain fee, as the orchestrator counts it.
int _withdrawalSats(Map<String, dynamic> withdrawal) =>
    ((withdrawal['value_sats'] ?? withdrawal['value']) as int) +
    ((withdrawal['main_fee_sats'] ?? withdrawal['main_fee'] ?? 0) as int);
