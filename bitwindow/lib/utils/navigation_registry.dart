class NavigationTarget {
  final int tabIndex;
  final String? sectionLabel;
  final int? subtabIndex;

  const NavigationTarget({required this.tabIndex, this.sectionLabel, this.subtabIndex});
}

// Tab indices for bitwindow
class TabIndices {
  static const int overview = 0;
  static const int wallet = 1;
  static const int sidechains = 2;
  static const int network = 3;
  static const int tools = 4;
  static const int console = 5;
  static const int settings = 6;
  static const int regtestScripts = 7;
}

// Wallet subtab indices (matches InlineTabBar order in wallet_page.dart)
class WalletSubtabs {
  static const int overview = 0;
  static const int send = 1;
  static const int receive = 2;
  static const int utxos = 3;
  static const int checks = 4;
  static const int timestamps = 5;
  static const int tools = 6;
}

final Map<String, NavigationTarget> navigationRegistry = {
  // Settings sections
  'settings_node_mode.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Node mode'),
  'settings_network.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Network'),
  'settings_soft_forks.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Soft forks'),
  'settings_wallet.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Wallet'),
  'settings_appearance.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Appearance'),
  'settings_advanced.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Advanced'),
  'settings_reset.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Reset'),
  'settings_about.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'About'),

  // Main tabs
  'overview_page.dart': NavigationTarget(tabIndex: TabIndices.overview),
  'sidechains_page.dart': NavigationTarget(tabIndex: TabIndices.sidechains),
  'mining_page.dart': NavigationTarget(tabIndex: TabIndices.network),
  'learn_page.dart': NavigationTarget(tabIndex: TabIndices.tools),
  'console_page.dart': NavigationTarget(tabIndex: TabIndices.console),
  'bitwindow_console_tab.dart': NavigationTarget(tabIndex: TabIndices.console),

  // Wallet tab and subtabs
  'wallet_page.dart': NavigationTarget(tabIndex: TabIndices.wallet),
  'wallet_overview.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.overview),
  'wallet_send.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.send),
  'wallet_receive.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.receive),
  'wallet_utxos.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.utxos),
  'wallet_checks.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.checks),
  'wallet_timestamps.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.timestamps),
  'denability_page.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.tools),
  'wallet_hd.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.tools),
  'bitdrive_page.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.tools),
  'wallet_multisig_lounge.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabIndex: WalletSubtabs.tools),
};
