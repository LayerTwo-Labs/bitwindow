import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:collection/collection.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// An active sidechain slot that is no account of the wallet.
class OtherSlot {
  final int slot;
  final String name;
  final SailSVGAsset icon;

  /// The binary BitWindow runs for the slot, or null when it runs outside BitWindow.
  final Sidechain? binary;

  const OtherSlot({required this.slot, required this.name, required this.icon, this.binary});

  /// The row id of the slot in the accounts table.
  String get rowId => 'slot_$slot';
}

/// The active sidechains of the parent chain that are no account of [accounts], by slot.
List<OtherSlot> otherSlots(AccountsProvider accounts) {
  final binaries = GetIt.I<BinaryProvider>().binaries.whereType<Sidechain>();
  final taken = {for (final a in accounts.accounts) ?a.slot};
  final out = <OtherSlot>[];
  for (final overview in GetIt.I<SidechainProvider>().sidechains.nonNulls) {
    final slot = overview.info.slot;
    if (taken.contains(slot)) {
      continue;
    }
    final binary = binaries.firstWhereOrNull((b) => b.slot == slot);
    out.add(
      OtherSlot(
        slot: slot,
        name: overview.info.title,
        icon: binary == null ? SailSVGAsset.externalLink : accountIcon(binary),
        binary: binary,
      ),
    );
  }
  return out.sortedBy<num>((s) => s.slot);
}

/// True shows the active slots that are no account under the accounts.
class ShowAllSlotsSetting extends SettingValue<bool> {
  ShowAllSlotsSetting({super.newValue});

  @override
  String get key => 'accounts_show_all_slots';

  @override
  bool defaultValue() => false;

  @override
  bool? fromJson(String jsonString) => jsonString == 'true';

  @override
  String toJson() => value.toString();

  @override
  SettingValue<bool> withValue([bool? value]) => ShowAllSlotsSetting(newValue: value);
}
