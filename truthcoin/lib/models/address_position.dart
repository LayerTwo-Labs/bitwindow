import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/voting.dart';

/// One share position, with the wallet address that holds it. The node scopes
/// market_positions to one address, so every read names its address.
class AddressPosition {
  final String address;
  final SharePosition position;

  const AddressPosition(this.address, this.position);

  /// Names the position within the wallet.
  String get id => '$address-${position.marketId}-${position.outcomeIndex}';
}

/// Why the positions of the wallet did not load.
class PositionsUnread implements Exception {
  final String message;

  const PositionsUnread(this.message);
}

/// The positions of every one of [addresses], the largest value first, and their total value.
Future<({List<AddressPosition> positions, int valueSats})> readPositions(
  TruthcoinRPC rpc,
  List<String> addresses,
) async {
  final positions = <AddressPosition>[];
  var value = 0;
  for (final address in addresses) {
    try {
      final holdings = UserHoldings.fromJson(await rpc.marketPositions(address: address));
      positions.addAll([for (final position in holdings.positions) AddressPosition(address, position)]);
      value += holdings.totalValueSats;
    } catch (e) {
      throw PositionsUnread('Failed to load the positions of $address: $e');
    }
  }
  positions.sort((a, b) => b.position.currentValueSats.compareTo(a.position.currentValueSats));
  return (positions: positions, valueSats: value);
}
