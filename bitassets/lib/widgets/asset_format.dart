import 'package:bitassets/providers/bitassets_provider.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The id of the coin of the chain in the calls of this app.
const nativeAssetId = 'btc';

/// One form for each way to write an asset id: the node writes the coin of the chain as "00", and a BitAsset with "01"
/// before its hash.
String assetKey(String id) => switch (id) {
  '' || '00' => nativeAssetId,
  _ when id.length == 66 && id.startsWith('01') => id.substring(2),
  _ => id,
};

bool isNativeAsset(String id) => assetKey(id) == nativeAssetId;

/// The name of an asset, or its short id.
String assetName(String id) {
  final key = assetKey(id);
  if (key == nativeAssetId) {
    return activeTicker.symbol;
  }
  final entry = GetIt.I.get<BitAssetsProvider>().entries.where((entry) => entry.hash == key).firstOrNull;
  return entry?.plaintextName ?? shortId(key);
}

/// What the forms count an asset in: the smallest unit of the coin of the chain, or the asset.
String assetUnit(String id) => isNativeAsset(id) ? activeTicker.subunit : assetName(id);

SailSVGAsset assetIcon(String id) => isNativeAsset(id) ? SailSVGAsset.layers : SailSVGAsset.gem;

/// [amount] with no unit. The coin of the chain shows in the unit of the app.
String assetNumber(String id, int amount) {
  final text = assetAmount(id, amount);
  return isNativeAsset(id) ? text.substring(0, text.lastIndexOf(' ')) : formatWithThousandSpacers(amount);
}

/// [amount] with its unit.
String assetAmount(String id, int amount) => isNativeAsset(id)
    ? GetIt.I.get<FormatterProvider>().formatSats(amount)
    : '${formatWithThousandSpacers(amount)} ${assetName(id)}';

/// The network fee of a reservation, a registration or a new auction.
String get networkFeeEstimate => '~${formatSatoshis(1000)}';
