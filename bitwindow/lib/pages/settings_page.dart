import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/gen/version.dart';
import 'package:bitwindow/pages/settings/settings_advanced.dart';
import 'package:bitwindow/pages/settings/settings_network.dart';
import 'package:bitwindow/pages/settings/settings_node_mode.dart';
import 'package:bitwindow/pages/settings/settings_reset.dart';
import 'package:bitwindow/pages/settings/settings_soft_forks.dart';
import 'package:bitwindow/pages/settings/settings_wallet.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:bitwindow/widgets/modern_wallet_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SettingsReset;

@RoutePage()
class SettingsPage extends StatefulWidget {
  final int initialSection;

  const SettingsPage({super.key, @PathParam('section') this.initialSection = 0});

  static SettingsPageState? _currentState;
  static int? _pendingSection;

  static void setSection(int index) {
    if (_currentState != null) {
      _currentState!.openSection(index);
    } else {
      _pendingSection = index;
    }
  }

  /// The index of the section named [label].
  static int sectionIndex(String label) => sections.indexWhere((s) => s.label == label);

  static final List<SailSettingsSection> sections = [
    SailSettingsSection(
      label: 'Node Mode',
      icon: SailSVGAsset.iconConnectionStatus,
      summary: (_) => GetIt.I.get<NodeModeProvider>().isFull ? 'Full node' : 'Light',
      builder: (_) => const SettingsNodeMode(),
    ),
    SailSettingsSection(
      label: 'Network',
      icon: SailSVGAsset.iconDeposit,
      summary: (_) => GetIt.I.get<BitcoinConfProvider>().network.toDisplayName(),
      builder: (_) => const SettingsNetwork(),
    ),
    SailSettingsSection(
      label: 'Soft Forks',
      icon: SailSVGAsset.badgeCheck,
      summary: (_) => enforcedForksText(),
      builder: (_) => const SettingsSoftForks(),
    ),
    SailSettingsSection(
      label: 'Wallet',
      icon: SailSVGAsset.wallet,
      summary: (_) => 'Wallets, encryption and backup',
      builder: (context) => context.sailTheme.isClassic ? const SettingsWallet() : const ModernWalletSettings(),
    ),
    SailSettingsSection(
      label: 'Appearance',
      icon: SailSVGAsset.darkMode,
      summary: (context) => appearanceText(context.sailTheme),
      builder: (_) => const SettingsAppearance(),
    ),
    SailSettingsSection(
      label: 'Advanced',
      icon: SailSVGAsset.settings,
      summary: (_) => 'Developer options',
      builder: (_) => const SettingsAdvanced(),
    ),
    SailSettingsSection(
      label: 'Reset',
      icon: SailSVGAsset.refreshCw,
      summary: (_) => 'Choose what to delete',
      builder: (_) => const SettingsReset(),
    ),
    SailSettingsSection(
      label: 'About',
      icon: SailSVGAsset.info,
      summary: (_) => 'BitWindow',
      builder: (_) => SettingsInfo(
        appName: 'BitWindow',
        versionString: AppVersion.versionString,
        buildDate: AppVersion.buildDate,
        commitFull: AppVersion.commitFull,
        applicationName: AppVersion.appName,
      ),
    ),
  ];

  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  late int _selectedIndex;
  late int _openRequest;

  @override
  void initState() {
    super.initState();
    SettingsPage._currentState = this;
    final pending = SettingsPage._pendingSection;
    SettingsPage._pendingSection = null;
    _openRequest = pending != null || widget.initialSection != 0 ? 1 : 0;
    _selectedIndex = (pending ?? widget.initialSection).clamp(0, SettingsPage.sections.length - 1);
  }

  @override
  void dispose() {
    if (SettingsPage._currentState == this) {
      SettingsPage._currentState = null;
    }
    super.dispose();
  }

  void openSection(int index) {
    if (index >= 0 && index < SettingsPage.sections.length) {
      setState(() {
        _selectedIndex = index;
        _openRequest++;
      });
    }
  }

  void setSelectedIndex(int index) {
    if (index >= 0 && index < SettingsPage.sections.length) {
      setState(() {
        _selectedIndex = index;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return ListenableBuilder(
        listenable: Listenable.merge([
          GetIt.I.get<NodeModeProvider>(),
          GetIt.I.get<BitcoinConfProvider>(),
          GetIt.I.get<BinaryProvider>(),
          if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I.get<SyncProvider>(),
        ]),
        builder: (context, _) => QtPage(
          child: ModernSettings(
            sections: SettingsPage.sections,
            selected: _selectedIndex,
            onSelected: setSelectedIndex,
            openRequest: _openRequest,
          ),
        ),
      );
    }
    return SailSettingsScaffold(
      subtitle: 'Manage your BitWindow settings',
      selectedIndex: _selectedIndex,
      onSectionSelected: setSelectedIndex,
      sections: SettingsPage.sections,
      phoneOpenRequest: _openRequest,
    );
  }
}
