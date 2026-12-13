import 'package:sail_ui/sail_ui.dart';

final depositAddressPattern = RegExp(r'^[A-Za-z0-9_]{1,80}$');

/// The sidechain deposit fee, in sats.
const int sidechainDepositFeeSats = 1000;

/// A send to the sidechain deposit address `s<slot>_<address>_<checksum>`.
class SendDeposit {
  final int slot;

  /// The known sidechain of [slot], or null.
  final Sidechain? sidechain;

  const SendDeposit({required this.slot, this.sidechain});

  String get chainName => sidechain?.name ?? 'sidechain $slot';

  /// True when [address] is a deposit address. An L1 address has no underscore.
  static bool matches(String address) => address.contains('_');

  /// The deposit to [address]. Throws a [FormatException] for a bad slot, address or checksum.
  static SendDeposit parse(String address) {
    final slot = parseDepositAddress(address)?.slot;
    if (slot == null || !depositAddressPattern.hasMatch(address)) {
      throw const FormatException('Invalid sidechain deposit address');
    }
    return SendDeposit(slot: slot, sidechain: Sidechain.fromSlot(slot));
  }
}

/// The sats of a deposit of [amountSats] at [feeSats]. [subtractFee] takes the fee out of the amount.
({int deposited, int chainGets, int total}) depositSats({
  required int amountSats,
  required int feeSats,
  required bool subtractFee,
}) {
  final deposited = subtractFee ? amountSats - feeSats : amountSats;
  return (
    deposited: deposited,
    chainGets: deposited - sidechainDepositFeeSats,
    total: subtractFee ? amountSats : amountSats + feeSats,
  );
}
