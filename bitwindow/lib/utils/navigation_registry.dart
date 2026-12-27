class NavigationTarget {
  final int tabIndex;
  final String? sectionLabel;

  /// A wallet subtab by label.
  final String? subtabLabel;

  const NavigationTarget({required this.tabIndex, this.sectionLabel, this.subtabLabel});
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
  static const int more = 8;
}

final Map<String, NavigationTarget> navigationRegistry = {
  // Settings sections
  'settings_node_mode.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Node Mode'),
  'settings_network.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Network'),
  'settings_soft_forks.dart': NavigationTarget(tabIndex: TabIndices.settings, sectionLabel: 'Soft Forks'),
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
  'wallet_overview.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Overview'),
  'wallet_send.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Send'),
  'wallet_receive.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Receive'),
  'wallet_utxos.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'UTXOs'),
  'wallet_checks.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Checks'),
  'wallet_timestamps.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Timestamps'),
  'wallet_hd.dart': NavigationTarget(tabIndex: TabIndices.tools),
  'psbt_signer_tab.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'PSBT Signer'),
  'denability_page.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Deniability'),
  'wallet_consolidate.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Consolidate'),
  'wallet_multisig_lounge.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'Multisig Lounge'),
  'bitdrive_page.dart': NavigationTarget(tabIndex: TabIndices.wallet, subtabLabel: 'BitDrive'),
};
