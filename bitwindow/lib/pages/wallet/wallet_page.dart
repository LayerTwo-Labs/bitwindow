import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/wallet/bitdrive_page.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/pages/wallet/psbt_signer_tab.dart';
import 'package:bitwindow/pages/wallet/wallet_checks.dart';
import 'package:bitwindow/pages/wallet/wallet_consolidate.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/wallet_receive.dart';
import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/pages/wallet/wallet_timestamps.dart';
import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/hd_wallet_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/widgets/fork_mode_banner.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_addresses.dart';
import 'package:bitwindow/widgets/modern_checks.dart';
import 'package:bitwindow/widgets/modern_consolidate.dart';
import 'package:bitwindow/widgets/modern_deniability.dart';
import 'package:bitwindow/widgets/modern_graffiti.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_utxos.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:bitwindow/widgets/starters_tab.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

class WalletPageViewModel extends BaseViewModel {
  final HDWalletProvider _hdWalletProvider = GetIt.I.get<HDWalletProvider>();
  final AddressBookProvider _addressBookProvider = GetIt.I.get<AddressBookProvider>();

  String get bip47PaymentCode => _hdWalletProvider.bip47PaymentCode;

  WalletPageViewModel() {
    _hdWalletProvider.addListener(_onHdWalletProviderChanged);
    // Ensure HD wallet is initialized
    if (!_hdWalletProvider.isInitialized) {
      _hdWalletProvider.init();
    }
  }

  void _onHdWalletProviderChanged() {
    // Add payment code to address book when it becomes available
    if (bip47PaymentCode.isNotEmpty) {
      _addPaymentCodeToAddressBook();
    }
    notifyListeners();
  }

  Future<void> _addPaymentCodeToAddressBook() async {
    try {
      // Check if payment code already exists in address book
      final existingEntries = _addressBookProvider.receiveEntries
          .where((entry) => entry.address == bip47PaymentCode)
          .toList();

      if (existingEntries.isEmpty) {
        await _addressBookProvider.createEntry(
          'BIP47 Payment Code',
          bip47PaymentCode,
          Direction.DIRECTION_RECEIVE,
        );
      }
    } catch (e) {
      // Silently fail if address book update fails - payment code will still be visible
    }
  }

  Future<void> copyPaymentCode(BuildContext context) async {
    if (bip47PaymentCode.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: bip47PaymentCode));
      if (context.mounted) {
        showSailToast(context, 'BIP47 Payment Code copied to clipboard');
      }
    }
  }

  @override
  void dispose() {
    _hdWalletProvider.removeListener(_onHdWalletProviderChanged);
    super.dispose();
  }
}

/// Height the wallet tabs keep: their header, the Overview strip and a few rows.
const double walletTabsMinHeight = 320;

/// Height the claim card keeps on a short window. It scrolls the rest.
const double claimCardMinHeight = 150;

/// The most the claim card may take of [available], so the tabs below it fit.
double claimCardMaxHeight(double available) {
  if (available == double.infinity) {
    return double.infinity;
  }
  final floor = available < claimCardMinHeight ? available : claimCardMinHeight;
  return (available - walletTabsMinHeight).clamp(floor, available);
}

@RoutePage()
class WalletPage extends StatelessWidget {
  TransactionProvider get transactionProvider => GetIt.I.get<TransactionProvider>();
  BitwindowRPC get bitwindowd => GetIt.I<BitwindowRPC>();
  static final GlobalKey<InlineTabBarState> tabKey = GlobalKey<InlineTabBarState>();
  static SendPageViewModel? _sendViewModel; // Static reference to view model

  const WalletPage({
    super.key,
  });

  /// The URI a caller sent before the send form existed. The form takes it
  /// once it is ready.
  static BitcoinURI? _pendingBitcoinURI;

  @visibleForTesting
  static BitcoinURI? get pendingBitcoinURI => _pendingBitcoinURI;

  static void handleBitcoinURI(BitcoinURI uri) {
    final model = _sendViewModel;
    if (model == null) {
      _pendingBitcoinURI = uri;
      return;
    }
    model.handleBitcoinURI(uri);
  }

  @visibleForTesting
  static set sendViewModel(SendPageViewModel? model) => _sendViewModel = model;

  /// Selects [outpoints] as the coins of the send form. Returns how many coins it took.
  static int selectSendCoins(List<String> outpoints) => _sendViewModel?.selectOutpoints(outpoints) ?? 0;

  static void selectSendDraft(String draftId) {
    _sendViewModel?.selectDraftById(draftId);
  }

  /// The coins and the saved transaction that the next Send panel opens with.
  static List<String>? _pendingCoins;
  static String? _pendingDraft;

  static bool get hasSendForm => _sendViewModel != null;

  /// Shows the send form again in place of the receipt of the last payment.
  static void leaveReceipt() => _sendViewModel?.leaveReceipt();

  /// Opens the Send panel with [outpoints] as its coins, or with the saved transaction [draftId].
  static void openSendPanel({List<String>? outpoints, String? draftId}) {
    _pendingCoins = outpoints;
    _pendingDraft = draftId;
    openWalletPanel(WalletPanel.send);
    if (_sendViewModel case final model?) {
      _applyPending(model);
    }
  }

  /// Starts [model] as the send form of the app, then fills in what waits for it.
  static Future<void> attachSendForm(SendPageViewModel model) async {
    _sendViewModel = model;
    final ready = model.init();
    _applyPending(model);
    await ready;
  }

  static void detachSendForm(SendPageViewModel model) {
    if (_sendViewModel == model) {
      _sendViewModel = null;
    }
  }

  static void _applyPending(SendPageViewModel model) {
    if (_pendingBitcoinURI case final uri?) {
      model.handleBitcoinURI(uri);
    }
    if (_pendingCoins case final outpoints?) {
      model.selectOutpoints(outpoints);
    }
    if (_pendingDraft case final id?) {
      model.selectDraftById(id);
    }
    dropPending();
  }

  /// Forgets what waits for a send form.
  static void dropPending() {
    _pendingBitcoinURI = null;
    _pendingCoins = null;
    _pendingDraft = null;
  }

  static const String consolidateSubtabLabel = 'Consolidate';
  static const String addressesSubtabLabel = 'Addresses';
  static const String coinNewsSubtabLabel = 'Coin News';
  static const String graffitiSubtabLabel = 'Graffiti';
  static const String startersSubtabLabel = 'Starters';

  /// The tab a caller asked for before the page mounted. The next build opens
  /// it.
  static String? _pendingSubtab;

  @visibleForTesting
  static String? get pendingSubtab => _pendingSubtab;

  /// Opens a tab by label, including an item inside a multi-select tab. A page
  /// that is not on screen yet opens the tab as it arrives.
  static void openSubtab(String label) {
    if (WalletPanel.ofLabel(label) case final panel? when SailApp.activeStyle != SailThemeStyle.classic) {
      openWalletPanel(panel);
      return;
    }
    final state = tabKey.currentState;
    if (state == null) {
      _pendingSubtab = label;
      return;
    }
    final found = walletTabIndexForLabel(state.widget.tabs, label);
    if (found == null) {
      return;
    }
    state.setIndex(found.index, found.subLabel);
  }

  static Widget _tabs(BuildContext context) {
    final allTabs = walletTabs(classic: context.sailTheme.isClassic);
    return LayoutBuilder(
      builder: (context, constraints) {
        // The claim card grows with the coin count, so it takes what
        // the tabs do not need and scrolls the rest.
        final bannerMaxHeight = claimCardMaxHeight(constraints.maxHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bannerMaxHeight),
              child: const ForkModeBanner(),
            ),
            Expanded(
              child: InlineTabBar(
                key: tabKey,
                tabs: allTabs,
                initialIndex: 0,
                hideStrip: true,
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingSubtab case final label?) {
      _pendingSubtab = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => openSubtab(label));
    }
    return QtPage(
      child: ViewModelBuilder<WalletPageViewModel>.reactive(
        viewModelBuilder: () => WalletPageViewModel(),
        builder: (context, walletPageModel, child) {
          if (!context.sailTheme.isClassic) {
            return _tabs(context);
          }
          return ViewModelBuilder<SendPageViewModel>.reactive(
            viewModelBuilder: SendPageViewModel.new,
            onViewModelReady: attachSendForm,
            onDispose: detachSendForm,
            builder: (context, model, child) => _tabs(context),
          );
        },
      ),
    );
  }
}

class GetCoinsButton extends StatefulWidget {
  /// Draws the button in place of the small one. A null [onTap] means that a claim runs.
  final Widget Function(BuildContext context, Future<void> Function()? onTap, String? error)? builder;

  const GetCoinsButton({super.key, this.builder});

  /// Only signet has a faucet. On eCash, coins come from the miner.
  static bool get visible =>
      GetIt.I.get<TransactionProvider>().address.isNotEmpty &&
      GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  State<GetCoinsButton> createState() => _GetCoinsButtonState();
}

class _GetCoinsButtonState extends State<GetCoinsButton> {
  final TransactionProvider _transactionProvider = GetIt.I.get<TransactionProvider>();
  bool _isClaiming = false;
  String? _claimError;

  @override
  void initState() {
    super.initState();
    _transactionProvider.addListener(_onTransactionProviderChanged);
  }

  @override
  void dispose() {
    _transactionProvider.removeListener(_onTransactionProviderChanged);
    super.dispose();
  }

  void _onTransactionProviderChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _claimFaucet() async {
    if (_isClaiming || _transactionProvider.address.isEmpty) {
      return;
    }

    setState(() {
      _isClaiming = true;
      _claimError = null;
    });

    try {
      final network = (GetIt.I.get<BitcoinConfProvider>().network).toReadableNet();
      final response = await http.post(
        Uri.parse('https://node.$network.drivechain.info/api/faucet.v1.FaucetService/DispenseCoins'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'destination': _transactionProvider.address,
          'amount': 2.1,
        }),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _FaucetHttpError(response.statusCode, response.body);
      }

      final data = jsonDecode(response.body);
      if (data is Map && data['txid'] != null) {
        final txid = data['txid'];
        if (!mounted) {
          return;
        }

        final network = GetIt.I.get<BitcoinConfProvider>().network;
        final notificationProvider = GetIt.I.get<NotificationProvider>();
        notificationProvider.add(
          title: '2.1 ${activeTicker.symbol} is on the way to your wallet',
          content: txid,
          dialogType: DialogType.info,
          onPressed: () => openUrl(Uri.parse(mempoolTxUrl(txid, network))),
        );
      }
    } catch (error, stackTrace) {
      final log = GetIt.I.get<Logger>();
      String userMessage = error.toString();
      if (error is _FaucetHttpError) {
        log.e(
          'faucet claim failed: status=${error.statusCode} body=${error.body}',
          error: error,
          stackTrace: stackTrace,
        );
        userMessage = error.serverMessage ?? userMessage;
      } else {
        log.e('faucet claim failed', error: error, stackTrace: stackTrace);
      }
      if (mounted) {
        setState(() => _claimError = 'Failed to claim from faucet: $userMessage');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isClaiming = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!GetCoinsButton.visible) {
      return const SizedBox.shrink();
    }
    if (widget.builder case final builder?) {
      return builder(context, _isClaiming ? null : _claimFaucet, _claimError);
    }

    final button = SailButton(
      onPressed: () async => await _claimFaucet(),
      label: 'Get Coins',
      loading: _isClaiming,
      loadingLabel: 'Claiming',
      variant: ButtonVariant.secondary,
      insideTable: true,
    );
    final error = _claimError;
    if (error == null) {
      return button;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(width: SailStyleValues.padding08),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: SailTooltip(message: error, child: SailInlineError(error, maxLines: 1)),
        ),
      ],
    );
  }
}

/// The subtabs of Send/Receive, in order. Classic shows the tools as tabs, Modern in a Tools menu.
List<TabItem> walletTabs({required bool classic}) {
  void fetchTransactions() => GetIt.I.get<TransactionProvider>().fetch();
  final deniability = (
    label: 'Deniability',
    child: NoWalletGate(
      child: classic
          ? DeniabilityTab(newWindowButton: SubWindowTypes.deniability)
          : DeniabilityView(newWindow: SubWindowTypes.deniability),
    ),
  );
  final consolidate = (
    label: WalletPage.consolidateSubtabLabel,
    child: NoWalletGate(child: classic ? const ConsolidateTab() : const ConsolidateView()),
  );
  final multisig = (label: 'Multisig Lounge', child: NoWalletGate(child: MultisigLoungeTab()));
  final bitDrive = (label: 'BitDrive', child: NoWalletGate(child: BitDriveTab()));
  const psbtSigner = (label: 'PSBT Signer', child: NoWalletGate(child: PsbtSignerTab()));
  return [
    SingleTabItem(
      label: 'Overview',
      child: NoWalletGate(child: classic ? const OverviewTab() : const L1ActivityView()),
    ),
    if (classic) ...[
      const SingleTabItem(
        label: 'Send',
        child: NoWalletGate(child: SendTab()),
      ),
      const SingleTabItem(
        label: 'Receive',
        child: NoWalletGate(child: ReceiveTab()),
      ),
    ] else
      const SingleTabItem(
        label: WalletPage.addressesSubtabLabel,
        child: NoWalletGate(child: AddressesView()),
      ),
    SingleTabItem(
      label: 'UTXOs',
      child: NoWalletGate(child: classic ? const UTXOsTab() : const UtxosView()),
    ),
    if (classic) ...[
      SingleTabItem(label: deniability.label, child: deniability.child, onTap: fetchTransactions),
      SingleTabItem(label: multisig.label, child: multisig.child),
      SingleTabItem(label: bitDrive.label, child: bitDrive.child),
      SingleTabItem(label: consolidate.label, child: consolidate.child, onTap: fetchTransactions),
      SingleTabItem(label: psbtSigner.label, child: psbtSigner.child),
      SingleTabItem(
        label: classicWalletLabels['Timestamps']!,
        child: const NoWalletGate(child: TimestampsTab()),
      ),
      SingleTabItem(
        label: classicWalletLabels['Checks']!,
        child: const NoWalletGate(child: ChecksTab()),
      ),
    ] else ...[
      const SingleTabItem(
        label: 'Checks',
        child: NoWalletGate(child: ChecksView()),
      ),
      const SingleTabItem(
        label: 'Timestamps',
        child: NoWalletGate(child: TimestampsTab()),
      ),
      MultiSelectTabItem(
        title: 'Tools',
        items: [
          TabItem(label: deniability.label, child: deniability.child, onTap: fetchTransactions),
          TabItem(label: consolidate.label, child: consolidate.child, onTap: fetchTransactions),
          TabItem(label: bitDrive.label, child: bitDrive.child),
          TabItem(label: multisig.label, child: multisig.child),
          const TabItem(label: 'Decode Transaction', child: LoadTransactionDialog()),
          const TabItem(label: WalletPage.startersSubtabLabel, child: StartersTab()),
          const TabItem(label: WalletPage.graffitiSubtabLabel, child: GraffitiPage()),
          TabItem(
            label: WalletPage.coinNewsSubtabLabel,
            child: CoinNewsPage(onBack: () async => GetIt.I.get<AppRouter>().navigate(const OverviewRoute())),
          ),
        ],
      ),
    ],
  ];
}

/// Wallet tabs Classic names differently, by their Modern label.
const classicWalletLabels = {'Checks': 'Paper Wallet', 'Timestamps': 'Timestamp a File'};

/// Where a label sits in the wallet tab bar. [subLabel] is set when the label
/// names an item inside a multi-select tab.
class WalletTabLocation {
  final int index;
  final String? subLabel;

  const WalletTabLocation(this.index, this.subLabel);
}

/// Finds [label], or its Classic name, among [tabs] and inside every multi-select tab.
WalletTabLocation? walletTabIndexForLabel(List<TabItem> tabs, String label) {
  for (var i = 0; i < tabs.length; i++) {
    final tab = tabs[i];
    if (tab is MultiSelectTabItem) {
      if (tab.items.any((item) => item.label == label)) {
        return WalletTabLocation(i, label);
      }
      continue;
    }
    if (tab.label == label || tab.label == classicWalletLabels[label]) {
      return WalletTabLocation(i, null);
    }
  }
  return null;
}

class DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const DetailRow({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: SailText.primary13(
              label,
              monospace: true,
              color: context.sailTheme.colors.textTertiary,
            ),
          ),
          Expanded(
            child: SailText.secondary13(
              value,
              monospace: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _FaucetHttpError implements Exception {
  _FaucetHttpError(this.statusCode, this.body);

  final int statusCode;
  final String body;

  String? get serverMessage {
    try {
      final data = jsonDecode(body);
      return data is Map && data['message'] is String ? data['message'] as String : null;
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() => 'HTTP $statusCode';
}
