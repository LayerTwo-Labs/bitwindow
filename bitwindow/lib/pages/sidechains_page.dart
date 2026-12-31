import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/models/move_model.dart' show moveChainOf;
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/sidechains/activity_tab.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/sidechains/slot_list.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/fast_withdrawal_tab.dart';
import 'package:bitwindow/widgets/modern_drivechain_page.dart';
import 'package:bitwindow/widgets/modern_l1_gate.dart';
import 'package:bitwindow/widgets/modern_move.dart' show showMove;
import 'package:bitwindow/widgets/network_unavailable_body.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:bitwindow/widgets/starters_tab.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:sail_ui/pages/router.gr.dart' show BitcoinConfEditorRoute;
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/binaries/app_run_host.dart';

/// The slot the Sidechains tab shows. Falls back to the first active slot.
final ValueNotifier<int?> selectedSidechainSlot = ValueNotifier<int?>(null);

/// The subtab of the Sidechains tab, by index in [sidechainSubtabs].
final ValueNotifier<int> sidechainSubtab = ValueNotifier<int>(0);

/// The subtabs of the Sidechains tab, in order.
const List<String> sidechainSubtabs = [
  'Make Deposits',
  'See Withdrawals',
  'Activity',
  'Fast Withdrawal',
  'Wallet Starters',
  'Settings',
];

/// Shows the Sidechains tab of the main window, at the chain and the bundle of [request].
Future<void> showSidechainsTab([DrivechainRequest? request]) async {
  final windows = GetIt.I.isRegistered<SidechainWindows>() ? GetIt.I.get<SidechainWindows>() : null;
  if (windows != null && !windows.isMain) {
    return windows.showSidechains(request);
  }
  request?.apply();
  if (GetIt.I.isRegistered<ChainRail>()) {
    GetIt.I.get<ChainRail>().showL1();
  }
  await GetIt.I.get<AppRouter>().navigate(const SidechainsRoute());
}

/// The slot that the Drivechain page shows alone. Null shows every chain.
final drivechainFilter = ValueNotifier<int?>(null);

/// Shows the Drivechain page with the events of every chain, or of the chain in [slot].
Future<void> showDrivechain({int? slot}) => showSidechainsTab(DrivechainRequest(slot: slot));

/// What the Drivechain page shows: the events of the chain in [slot] or of every chain, and beside them the bundles of
/// [bundleSlot], or only its bundle [m6id].
class DrivechainRequest {
  final int? slot;
  final int? bundleSlot;
  final String? m6id;

  const DrivechainRequest({this.slot, this.bundleSlot, this.m6id});

  factory DrivechainRequest.fromJson(Map<String, dynamic> json) => DrivechainRequest(
    slot: json['slot'] as int?,
    bundleSlot: json['bundleSlot'] as int?,
    m6id: json['m6id'] as String?,
  );

  Map<String, dynamic> toJson() => {
    if (slot != null) 'slot': slot,
    if (bundleSlot != null) 'bundleSlot': bundleSlot,
    if (m6id != null) 'm6id': m6id,
  };

  /// Sets what the Drivechain page of this window shows.
  void apply() {
    drivechainFilter.value = slot;
    if (bundleSlot case final slot?) {
      bundleRequest.value = (slot: slot, m6id: m6id);
    }
  }
}

/// Shows [subtab] of the Sidechains tab with [slot] selected when it is active.
Future<void> showSidechainSubtab(String subtab, int slot, {String? highlight}) async {
  if (GetIt.I<SidechainProvider>().sidechains.elementAtOrNull(slot) != null) {
    selectedSidechainSlot.value = slot;
  }
  highlightedWithdrawal.value = highlight;
  sidechainSubtab.value = sidechainSubtabs.indexOf(subtab);
  await showSidechainsTab();
}

/// The withdrawal bundles that the Drivechain page opens beside it: those of a slot, or one of them.
final bundleRequest = ValueNotifier<({int slot, String? m6id})?>(null);

/// Shows the withdrawal bundles of [slot], or the bundle [m6id] of the slot.
Future<void> showSidechainWithdrawals(int slot, [String? m6id]) {
  if (SailApp.activeStyle == SailThemeStyle.classic) {
    return showSidechainSubtab('See Withdrawals', slot, highlight: m6id);
  }
  final windows = GetIt.I.isRegistered<SidechainWindows>() ? GetIt.I.get<SidechainWindows>() : null;
  final fromChain =
      (windows != null && !windows.isMain) ||
      (GetIt.I.isRegistered<ChainRail>() && GetIt.I.get<ChainRail>().chain != null);
  return showSidechainsTab(
    DrivechainRequest(slot: fromChain ? slot : drivechainFilter.value, bundleSlot: slot, m6id: m6id),
  );
}

/// The Sidechains tab: the slot list and the subtabs of the selected slot.
@RoutePage()
class SidechainsPage extends StatelessWidget {
  const SidechainsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return QtPage(
      child: ViewModelBuilder<SidechainsViewModel>.reactive(
        viewModelBuilder: () => SidechainsViewModel(),
        builder: (context, model, child) => const SidechainsTab(),
      ),
    );
  }
}

/// The body of the Sidechains tab.
class SidechainsTab extends ViewModelWidget<SidechainsViewModel> {
  const SidechainsTab({super.key});

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final hashWarning = viewModel.hashMismatchWarning;
    if (!context.sailTheme.isClassic) {
      final error = viewModel.loading ? null : viewModel.error('sidechain');
      final gate = !viewModel.networkSupportsSidechains
          ? SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: modernGap,
                children: networkNoticeCards(context, sidechainsNotice),
              ),
            )
          : viewModel.l1Gate != L1Gate.ready
          ? ModernL1Gate(model: viewModel)
          : null;
      return ModernDrivechainPage(
        gate: gate,
        notices: [
          if (hashWarning != null)
            ModernCard(child: ModernCardError('${hashMismatchLine(hashWarning)}. $hashMismatchHelp')),
          if (gate == null && error != null) ...[
            ModernCardError('$error'),
            ModernConnectionActions(onRetry: viewModel.refetchSidechains),
          ],
          if (gate == null && (viewModel.loading || !viewModel.canStartSidechains))
            ModernText(
              viewModel.loading ? 'Enforcer is initializing...' : 'This platform has no sidechain build.',
              size: 14,
              color: context.sailTheme.colors.textSecondary,
            ),
        ],
      );
    }
    if (!viewModel.networkSupportsSidechains) {
      return const _NetworkUnavailableCard();
    }
    final Widget content = viewModel.l1Gate != L1Gate.ready ? const _L1RequiredCard() : const SidechainsBody();
    if (hashWarning == null) {
      return content;
    }
    // A possibly-tampered binary outranks the gate.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HashMismatchBanner(names: hashWarning),
        Expanded(child: content),
      ],
    );
  }
}

const NetworkNotice sidechainsNotice = (
  heading: 'Unlock Sidechains with BIP300',
  intro:
      'Sidechains are only available on Drivechain-enabled networks (eCash and Signet). '
      'These networks implement BIP300, which enables trustless two-way pegged sidechains.',
  sections: [
    (
      'What Are Sidechains?',
      'Sidechains allow you to move your Bitcoin to separate blockchains with different features, '
          'while maintaining the security and scarcity of Bitcoin. Think of them as Bitcoin-backed '
          'altcoins that you can freely move between.',
    ),
    (
      'How to Enable Sidechains',
      '1. Go to Settings\n'
          '2. Switch to "eCash" or "Signet" network\n'
          '3. Restart BitWindow\n'
          '4. Return to this tab to activate sidechains',
    ),
    (
      'Learn More',
      'BIP300 (Hashrate Escrows) and BIP301 (Blind Merged Mining) enable true sidechain functionality. '
          'Visit drivechain.info to learn more about how Drivechain works and why it matters for Bitcoin.',
    ),
  ],
);

class _NetworkUnavailableCard extends StatelessWidget {
  const _NetworkUnavailableCard();

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: 'Sidechains',
      subtitle: 'Not available on this network',
      child: NetworkUnavailableBody(
        heading: sidechainsNotice.heading,
        intro: sidechainsNotice.intro,
        sections: sidechainsNotice.sections,
      ),
    );
  }
}

const double _slotListWidth = 320;

/// The slot list at the left, the selected slot at the right.
class SidechainsBody extends ViewModelWidget<SidechainsViewModel> {
  const SidechainsBody({super.key});

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final error = viewModel.loading ? null : viewModel.error('sidechain');
    final phone = SailStyleValues.phoneLayout(context);
    final list = SailSkeletonizer(
      description: 'Waiting for enforcer to become available..',
      enabled: viewModel.loading,
      child: SidechainSlotList(showInactive: !phone, nodeButtons: true),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[
          SailText.primary13('$error', color: context.sailTheme.colors.error),
          const SailSpacing(SailStyleValues.padding08),
          _ConnectionActions(onRetry: viewModel.refetchSidechains),
          const SailSpacing(SailStyleValues.padding08),
        ],
        if (viewModel.loading || !viewModel.canStartSidechains) ...[
          SailText.secondary12(
            viewModel.loading ? 'Enforcer is initializing...' : 'This platform has no sidechain build.',
          ),
          const SailSpacing(SailStyleValues.padding08),
        ],
        Expanded(
          child: phone
              ? list
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: _slotListWidth, child: list),
                    const SizedBox(width: SailStyleValues.padding12),
                    const Expanded(child: _SelectedSidechainPane()),
                  ],
                ),
        ),
      ],
    );
  }
}

/// The chain's band and the subtabs under it.
class _SelectedSidechainPane extends ViewModelWidget<SidechainsViewModel> {
  const _SelectedSidechainPane();

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final slot = viewModel.selectedSlot;
    final title = slot == null ? null : viewModel.sidechains[slot]?.info.title;
    Widget ofSlot(Widget Function(int slot, String title) body) {
      if (slot == null || title == null) {
        return Center(
          child: SailText.secondary13(
            viewModel.sidechainsLoaded
                ? 'No sidechains are active yet. Use Add / Remove to vote one in.'
                : 'Reading the sidechain slots...',
          ),
        );
      }
      return body(slot, title);
    }

    final tabs = ValueListenableBuilder<int>(
      valueListenable: sidechainSubtab,
      builder: (context, index, _) => InlineTabBar(
        key: const ValueKey('sidechain_subtabs'),
        selectedIndex: index,
        onTabChanged: (i) => sidechainSubtab.value = i,
        tabs: [
          TabItem(
            label: sidechainSubtabs[0],
            child: ofSlot(
              (slot, title) => SingleChildScrollView(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: DepositForm(key: ValueKey('deposit_$slot'), slot: slot, name: title),
                  ),
                ),
              ),
            ),
          ),
          TabItem(
            label: sidechainSubtabs[1],
            child: ofSlot(
              (slot, title) => SidechainWithdrawalsTab(
                key: ValueKey('withdrawals_$slot'),
                slot: slot,
                name: title,
                onAck: () => viewModel.openWithdrawals(slot),
              ),
            ),
          ),
          TabItem(label: sidechainSubtabs[2], child: const SidechainActivityTab()),
          TabItem(label: sidechainSubtabs[3], child: const FastWithdrawalTab()),
          TabItem(label: sidechainSubtabs[4], child: const StartersTab()),
          TabItem(
            label: sidechainSubtabs[5],
            child: ofSlot(
              (slot, title) => SidechainSettingsTab(
                key: ValueKey('settings_$slot'),
                info: viewModel.sidechains[slot]!.info,
                binary: viewModel.sidechainForSlot(slot),
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SidechainTitleBar(slot: slot),
        Expanded(child: tabs),
      ],
    );
  }
}

/// A band in the selected chain's colour over the subtabs, at least as tall as the tab row, with its header.
class _SidechainTitleBar extends StatelessWidget {
  final int? slot;

  const _SidechainTitleBar({required this.slot});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final shade = slot == null ? null : slotShade(theme, slot!);
    final style = DefaultTextStyle.of(context).style.merge(SailStyleValues.thirteen);
    final height = (style.fontSize ?? 13) * MediaQuery.textScalerOf(context).scale(1) * 1.3 + 9;
    return Container(
      key: const ValueKey('sidechain_title_bar'),
      constraints: BoxConstraints(minHeight: height.ceilToDouble()),
      margin: const EdgeInsets.only(bottom: SailStyleValues.padding04),
      padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: shade ?? theme.colors.backgroundSecondary,
        border: Border.all(color: theme.colors.border),
      ),
      child: slot == null ? null : SidechainHeader(slot: slot!),
    );
  }
}

/// The settings of one sidechain: its declared details, the binary the orchestrator runs, its hashes and its source.
class SidechainSettingsTab extends StatefulWidget {
  final ListSidechainsResponse_Sidechain info;
  final Sidechain? binary;

  const SidechainSettingsTab({super.key, required this.info, required this.binary});

  @override
  State<SidechainSettingsTab> createState() => _SidechainSettingsTabState();
}

class _SidechainSettingsTabState extends State<SidechainSettingsTab> {
  final _state = GetIt.I.get<BackendStateProvider>();

  /// The status of the node binary itself. The poll of the app reads a chain's test app build in its place.
  BinaryStatusMsg? _status;
  bool _fetching = false;

  ListSidechainsResponse_Sidechain get info => widget.info;
  Sidechain? get binary => widget.binary;

  @override
  void initState() {
    super.initState();
    _state.addListener(_fetch);
    unawaited(_fetch());
  }

  @override
  void didUpdateWidget(SidechainSettingsTab old) {
    super.didUpdateWidget(old);
    if (old.binary?.registryKey != binary?.registryKey) {
      _status = null;
      unawaited(_fetch());
    }
  }

  @override
  void dispose() {
    _state.removeListener(_fetch);
    super.dispose();
  }

  Future<void> _fetch() async {
    final name = binary?.registryKey;
    if (name == null || _fetching) {
      return;
    }
    _fetching = true;
    try {
      final status = (await GetIt.I.get<OrchestratorRPC>().getBinaryStatus(name, forceBackend: true)).status;
      if (mounted && name == binary?.registryKey) {
        setState(() => _status = status);
      }
    } catch (_) {
      // The next change of the binaries asks again.
    } finally {
      _fetching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        final status = _status;
        final url = binary == null ? null : sidechainDownloadUrl(binary!);
        final repo = status?.repoUrl ?? binary?.repoUrl ?? '';
        return SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: SailColumn(
                spacing: SailStyleValues.padding16,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailDetailGroup(
                    spacing: SailStyleValues.padding04,
                    children: [
                      SettingsLine(label: 'Number', child: _settingsText('${info.slot}')),
                      SettingsLine(label: 'Title', child: _settingsText(info.title)),
                      SettingsLine(label: 'Description', child: _settingsText(info.description)),
                      SettingsLine(label: 'Version', child: _settingsText('${info.nversion}')),
                      SettingsLine.copy(label: 'Hash ID 1', value: info.hashid1),
                      SettingsLine.copy(label: 'Hash ID 2', value: info.hashid2),
                      const SettingsLine(label: 'Software', child: SoftwareVersionToggle()),
                      if (binary != null)
                        SidechainBinaryLine(name: binary!.registryKey, status: status, onChanged: _fetch),
                      SettingsLine(
                        label: 'Source',
                        trailing: repo.isEmpty ? null : _settingsCopy(repo),
                        child: repo.isEmpty
                            ? _settingsText('None declared')
                            : SailTappable(
                                onTap: () => openUrl(Uri.parse(repo)),
                                child: SailText.primary12(
                                  repo,
                                  color: context.sailTheme.colors.primary,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                      ),
                      url == null
                          ? SettingsLine(label: 'Download URL', child: _settingsText('None for this platform'))
                          : SettingsLine.copy(label: 'Download URL', value: url),
                    ],
                  ),
                  SidechainHashTable(info: info, status: status),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A Settings line: the label in a fixed column, then the value from the left, then [trailing].
class SettingsLine extends StatelessWidget {
  final String label;
  final Widget child;
  final Widget? trailing;

  const SettingsLine({super.key, required this.label, required this.child, this.trailing});

  /// A monospace value with a copy button after it.
  SettingsLine.copy({super.key, required this.label, required String value})
    : child = _settingsText(value, monospace: true),
      trailing = _settingsCopy(value);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 120, child: SailText.secondary12(label)),
        Flexible(child: child),
        if (trailing != null) ...[const SizedBox(width: SailStyleValues.padding08), trailing!],
      ],
    );
  }
}

/// A copy button no taller than a line of text, so it adds no space to its row.
Widget _settingsCopy(String text) => CopyButton(text: text, padding: const EdgeInsets.all(1));

/// A selectable value of a Settings line, from the left. The whole tab reads at 12 px, the size of its buttons.
Widget _settingsText(String value, {bool monospace = false}) =>
    SelectionArea(child: SailText.primary12(value, monospace: monospace, maxLines: 4));

/// Locked runs the v1.0 software that the proposal's hashes name; Latest runs the newest release. Latest comes later.
class SoftwareVersionToggle extends StatelessWidget {
  const SoftwareVersionToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return SailRow(
      spacing: SailStyleValues.padding04,
      children: [
        SailButton(label: 'Locked (v1.0)', onPressed: () async {}),
        SailTooltip(
          message: 'Running the latest release comes later',
          child: SailButton(
            label: 'Latest',
            variant: ButtonVariant.outline,
            disabled: true,
            onPressed: () async {},
          ),
        ),
      ],
    );
  }
}

/// Picks an executable for a sidechain; null when the user cancels.
@visibleForTesting
Future<String?> Function() pickBinaryFile = () async =>
    (await FilePicker.pickFile(dialogTitle: 'Choose the sidechain binary'))?.path;

/// The binary the orchestrator runs, with buttons to show its folder, pick another file and return to the default.
class SidechainBinaryLine extends StatefulWidget {
  final String name;
  final BinaryStatusMsg? status;

  /// Runs after the binary changed, to read its new status.
  final Future<void> Function() onChanged;

  const SidechainBinaryLine({super.key, required this.name, required this.status, required this.onChanged});

  @override
  State<SidechainBinaryLine> createState() => _SidechainBinaryLineState();
}

class _SidechainBinaryLineState extends State<SidechainBinaryLine> {
  String? error;

  Future<void> _setPath(String path) async {
    try {
      await GetIt.I.get<OrchestratorRPC>().setBinaryPath(widget.name, path);
      setState(() => error = null);
      await widget.onChanged();
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  Future<void> _select() async {
    final path = await pickBinaryFile();
    if (path != null) {
      await _setPath(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.status?.binaryPath ?? '';
    final chosen = widget.status?.binaryPathChosen ?? false;
    return SettingsLine(
      label: 'Binary',
      trailing: path.isEmpty ? null : _settingsCopy(path),
      child: SailColumn(
        spacing: SailStyleValues.padding04,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _settingsText(
            path.isEmpty ? 'No binary: download it, or select a file you built' : path,
            monospace: path.isNotEmpty,
          ),
          Wrap(
            spacing: SailStyleValues.padding04,
            children: [
              if (path.isNotEmpty)
                SailButton(
                  label: 'Open Containing Folder',
                  variant: ButtonVariant.outline,
                  onPressed: () => openDir(Directory(p.dirname(path))),
                ),
              SailButton(label: 'Select File...', variant: ButtonVariant.outline, onPressed: _select),
              if (chosen)
                SailButton(
                  label: 'Use Default',
                  variant: ButtonVariant.outline,
                  onPressed: () => _setPath(''),
                ),
            ],
          ),
          if (error != null) SailText.primary12(error!, color: context.sailTheme.colors.error, maxLines: 3),
        ],
      ),
    );
  }
}

/// A proposal hash, or '' when it is all zeros: the proposal declared none.
String _declared(String hash) => RegExp(r'^0*$').hasMatch(hash) ? '' : hash;

/// What the proposal and the chains config expect, beside what the binary on disk is.
class SidechainHashTable extends StatelessWidget {
  final ListSidechainsResponse_Sidechain info;
  final BinaryStatusMsg? status;

  const SidechainHashTable({super.key, required this.info, required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final hashes = [
      (
        name: 'Hash 1\nTarball-Sha256',
        expected: _declared(info.hashid1),
        local: status?.archiveSha256 ?? '',
        noExpected: 'Not declared',
        noLocal: 'Not recorded: no download',
      ),
      (
        name: 'Hash 2\nGit Commit',
        expected: _declared(info.hashid2),
        local: status?.gitCommit ?? '',
        noExpected: 'Not declared',
        noLocal: 'Unknown: not a local build',
      ),
      (
        name: 'Executable\nSha256',
        expected: status?.pinnedSha256 ?? '',
        local: status?.sha256 ?? '',
        noExpected: 'Not pinned in chains_config.json',
        noLocal: 'No binary',
      ),
    ];
    Widget cell(String text, {bool mono = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08, vertical: SailStyleValues.padding04),
      child: SelectionArea(
        child: SailText.primary12(text, monospace: mono, color: color, maxLines: 3),
      ),
    );
    Widget heading(String text) => cell(text, color: theme.colors.textSecondary);
    Widget value(String text, String missing) =>
        text.isEmpty ? cell(missing, color: theme.colors.textSecondary) : cell(text, mono: true);
    Widget mark(String expected, String local) {
      if (expected.isEmpty || local.isEmpty) {
        return cell('');
      }
      final same = expected.toLowerCase() == local.toLowerCase();
      return cell(same ? '✓' : '✗', color: same ? theme.colors.success : theme.colors.error);
    }

    return SailCard(
      title: 'Hashes',
      child: Table(
        key: const ValueKey('sidechain_hash_table'),
        columnWidths: const {
          0: IntrinsicColumnWidth(),
          1: FlexColumnWidth(),
          2: FlexColumnWidth(),
          3: FlexColumnWidth(),
        },
        border: TableBorder(horizontalInside: BorderSide(color: theme.colors.border)),
        children: [
          TableRow(children: [heading(''), for (final h in hashes) heading(h.name)]),
          TableRow(children: [heading('Expected'), for (final h in hashes) value(h.expected, h.noExpected)]),
          TableRow(children: [heading('Local'), for (final h in hashes) value(h.local, h.noLocal)]),
          TableRow(children: [heading('Match'), for (final h in hashes) mark(h.expected, h.local)]),
        ],
      ),
    );
  }
}

/// Where [binary] downloads from on this network and platform. Null when it has no download here.
String? sidechainDownloadUrl(Sidechain binary) {
  final network = GetIt.I.isRegistered<BitcoinConfProvider>() ? GetIt.I.get<BitcoinConfProvider>().network : null;
  final config = binary.metadata.downloadConfig;
  final base = config.baseUrl(network);
  final files = network == null ? config.files.values.firstOrNull : config.files[network];
  final file = files?[OS.current] ?? '';
  if (base.isEmpty || file.isEmpty) {
    return null;
  }
  return base.endsWith('/') ? '$base$file' : base;
}

/// A detail line whose monospace value has a copy button. A long [wrap] value takes more lines.
Widget _copyLine(String label, String value, {bool copy = true, bool wrap = false}) => SailDetailLine.child(
  label: label,
  trailing: copy ? CopyButton(text: value) : null,
  child: SelectionArea(
    child: SailText.primary13(value, monospace: true, textAlign: TextAlign.end, maxLines: wrap ? 4 : 1),
  ),
);

/// The fields of a sidechain as its proposal declared them.
List<Widget> sidechainDetailLines(ListSidechainsResponse_Sidechain info) => [
  SailDetailLine(label: 'Number', value: '${info.slot}'),
  SailDetailLine(label: 'Title', value: info.title),
  SailDetailLine(label: 'Description', value: info.description, wrap: true),
  SailDetailLine(label: 'Version', value: '${info.nversion}'),
  _copyLine('Hash ID 1', info.hashid1),
  _copyLine('Hash ID 2', info.hashid2),
];

/// One line about the selected slot: its name, node state and balance.
class SidechainHeader extends ViewModelWidget<SidechainsViewModel> {
  final int slot;

  const SidechainHeader({super.key, required this.slot});

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final overview = viewModel.sidechains[slot];
    if (overview == null) {
      return const SizedBox.shrink();
    }
    final formatter = GetIt.I<FormatterProvider>();
    final binary = viewModel.sidechainForSlot(slot);
    final progress = binary == null ? null : viewModel._downloadProgressFor(binary);
    final status = viewModel.statusFor(slot);
    final balance = viewModel.yourBalance(slot);

    final items = <Widget>[
      SailText.primary13('$slot: ${overview.info.title}', bold: true),
      if (binary != null && sidechainVersionLabel(binary) != null) SailText.secondary12(sidechainVersionLabel(binary)!),
      if (binary != null && progress != null)
        _ActionProgress(
          key: ValueKey('${binary.isDownloaded ? 'updating' : 'downloading'}_slot_${binary.slot}_${binary.name}'),
          label: binary.isDownloaded ? 'Updating' : 'Downloading',
          current: progress.mbDownloaded.toDouble(),
          goal: progress.mbTotal > 0 ? progress.mbTotal.toDouble() : 0,
          color: context.sailTheme.colors.orange,
          tooltip: progress.mbTotal > 0
              ? '${formatDataSizeFromMB(progress.mbDownloaded.toDouble())} of '
                    '${formatDataSizeFromMB(progress.mbTotal.toDouble())}'
              : '${formatDataSizeFromMB(progress.mbDownloaded.toDouble())} so far (size unknown)',
        )
      else if (status != null)
        Flexible(
          child: SidechainStatusCell(status: status, separator: const _HeaderSeparator()),
        ),
      if (binary != null && binary.updateAvailable && progress == null)
        SailButton(
          key: ValueKey('update_slot_${binary.slot}_${binary.name}'),
          label: 'Update Available',
          variant: ButtonVariant.link,
          textColor: context.sailTheme.colors.textSecondary,
          padding: EdgeInsets.zero,
          onPressed: () => viewModel.update(context, binary),
        ),
      if (balance != null)
        ListenableBuilder(
          listenable: formatter,
          builder: (context, _) =>
              SailText.secondary12('Your balance ${formatter.formatBTC(balance.confirmed)}', maxLines: 1),
        ),
    ];
    return Row(
      children: [
        for (final (i, item) in items.indexed) ...[if (i > 0) const _HeaderSeparator(), item],
      ],
    );
  }
}

/// Two spaces, a bar and two spaces, between the items of the sidechain header.
class _HeaderSeparator extends StatelessWidget {
  const _HeaderSeparator();

  @override
  Widget build(BuildContext context) => SailText.secondary12('  |  ', monospace: true);
}

/// Why the sidechains tab can't do anything yet.
enum L1Gate { ready, unavailable, stopped, starting, syncing }

/// The enforcer must connect and complete its sync before the tab opens.
@visibleForTesting
L1Gate resolveL1Gate({
  required bool walletNeedsBackends,
  required bool remoteEnforcerAvailable,
  required bool coreConnected,
  required bool enforcerConnected,
  required bool coming,
  required bool synced,
  required bool chainIsEmpty,
}) {
  if (!walletNeedsBackends && !remoteEnforcerAvailable) {
    return L1Gate.unavailable;
  }
  if ((walletNeedsBackends && !coreConnected) || !enforcerConnected) {
    return coming ? L1Gate.starting : L1Gate.stopped;
  }
  // A fresh regtest node sits at 0/0 with nothing to sync from, and isSynced
  // needs a non-zero goal — waiting for it would block the tab until someone
  // mines. The orchestrator calls that steady state too (health.go). Once the
  // chain has any height this no longer applies: catching up is real syncing.
  if (chainIsEmpty) {
    return L1Gate.ready;
  }
  return synced ? L1Gate.ready : L1Gate.syncing;
}

/// Names the networks that serve sidechains in light mode.
String lightSidechainNetworksLine(List<String> networks) {
  if (networks.isEmpty) {
    return 'No network hosts an enforcer yet, so light mode serves sidechains nowhere.';
  }
  return 'Light mode serves sidechains on ${networks.join(', ')}.';
}

/// Why the sidechains wait for the L1.
String l1GateTitle(L1Gate gate) => switch (gate) {
  L1Gate.unavailable => 'Sidechains Are Unavailable in Light Mode',
  L1Gate.stopped => 'The Enforcer Connection Is Not Ready',
  L1Gate.starting => 'The Enforcer Connection Starts',
  _ => 'The Enforcer Sync Is Not Complete',
};

String l1GateText(L1Gate gate) => switch (gate) {
  L1Gate.unavailable => 'This network hosts no enforcer. Select full mode in Settings to use sidechains here.',
  L1Gate.stopped => 'The enforcer must connect and complete its sync before this tab can show sidechain data.',
  // One string for both: the enforcer drops in and out while it
  // catches up, and a per-state string reflows the page each time.
  _ => 'The slot list and balances stay empty until the enforcer reaches the chain tip.',
};

/// Stands in for the whole tab while the L1 stack is missing, and in full mode
/// doubles as the place to start it — the same daemons the bottom nav reports on.
class _L1RequiredCard extends ViewModelWidget<SidechainsViewModel> {
  const _L1RequiredCard();

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final gate = viewModel.l1Gate;

    if (gate == L1Gate.unavailable) {
      return SailCard(
        title: l1GateTitle(gate),
        child: Padding(
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.secondary13(l1GateText(gate)),
              SailText.secondary13(lightSidechainNetworksLine(viewModel.remoteEnforcerNetworks)),
              SailText.secondary13('Your Bitcoin wallet still uses Electrum.'),
            ],
          ),
        ),
      );
    }

    return SailCard(
      title: l1GateTitle(gate),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 820,
              child: SailText.secondary13(
                l1GateText(gate),
              ),
            ),
            const SailSpacing(SailStyleValues.padding16),
            // The same cards the bottom nav shows, so status, sync progress and
            // the per-daemon restart/logs controls stay in one implementation.
            if (NodeModeProvider.runsLocalBackends)
              DaemonConnectionCard(
                connection: viewModel.mainchainConnection,
                syncInfo: viewModel.mainchainSyncInfo,
                infoMessage: null,
                restartDaemon: () => viewModel.restartDaemon(BitcoinCore()),
                stopDaemon: () => viewModel.stopDaemon(BitcoinCore()),
                navigateToLogs: viewModel.navigateToLogs,
              ),
            DaemonConnectionCard(
              connection: viewModel.enforcerConnection,
              syncInfo: viewModel.enforcerSyncInfo,
              infoMessage: viewModel.enforcerInfoMessage,
              remote: !NodeModeProvider.runsLocalBackends,
              restartDaemon: NodeModeProvider.runsLocalBackends ? () => viewModel.restartDaemon(Enforcer()) : null,
              stopDaemon: NodeModeProvider.runsLocalBackends ? () => viewModel.stopDaemon(Enforcer()) : null,
              navigateToLogs: viewModel.navigateToLogs,
            ),
            if (gate == L1Gate.stopped && NodeModeProvider.runsLocalBackends) ...[
              const SailSpacing(SailStyleValues.padding16),
              _ConnectionActions(onRetry: viewModel.restartL1),
            ],
            if (gate == L1Gate.stopped &&
                NodeModeProvider.runsLocalBackends &&
                SailStyleValues.phoneLayout(context)) ...[
              const SailSpacing(SailStyleValues.padding16),
              SailButton(label: 'Start Bitcoin Core + Enforcer', onPressed: viewModel.startL1),
              const SailSpacing(SailStyleValues.padding12),
              SailText.secondary12('The first start must download and check the chain.'),
            ] else if (gate == L1Gate.stopped && NodeModeProvider.runsLocalBackends) ...[
              const SailSpacing(SailStyleValues.padding16),
              Row(
                children: [
                  SailButton(
                    label: 'Start Bitcoin Core + Enforcer',
                    onPressed: viewModel.startL1,
                  ),
                  const SizedBox(width: SailStyleValues.padding12),
                  Flexible(
                    child: SailText.secondary12('The first start must download and check the chain.'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The two ways out of a failed mainchain connection.
class _ConnectionActions extends StatelessWidget {
  final Future<void> Function() onRetry;

  const _ConnectionActions({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SailStyleValues.padding08,
      runSpacing: SailStyleValues.padding08,
      children: [
        SailButton(
          key: const ValueKey('retry_connection'),
          label: 'Retry Connection',
          variant: ButtonVariant.outline,
          onPressed: () async {
            try {
              await onRetry();
            } catch (error) {
              if (context.mounted) {
                showSailToast(context, 'Could not retry the connection: $error', variant: SailToastVariant.destructive);
              }
            }
          },
        ),
        SailButton(
          key: const ValueKey('reconfigure_mainchain'),
          label: 'Reconfigure Mainchain Connection',
          variant: ButtonVariant.outline,
          onPressed: () async => GetIt.I.get<AppRouter>().push(BitcoinConfEditorRoute()),
        ),
      ],
    );
  }
}

String hashMismatchLine(String names) => 'Hash mismatch detected for $names';

const String hashMismatchHelp =
    'The downloaded binaries do not match the expected hashes from the release server.\n'
    'This could indicate the binaries were tampered with or the download was corrupted.\n'
    'Re-download these sidechains to resolve.';

class _HashMismatchBanner extends StatelessWidget {
  final String names;

  const _HashMismatchBanner({required this.names});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailTooltip(
      message: hashMismatchHelp,
      child: Container(
        padding: const EdgeInsets.all(SailStyleValues.padding12),
        margin: const EdgeInsets.only(bottom: SailStyleValues.padding08),
        decoration: BoxDecoration(
          color: theme.colors.error.withValues(alpha: 0.1),
          borderRadius: context.sailTheme.chrome.radius,
          border: Border.all(color: theme.colors.error.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            SailSVG.fromAsset(SailSVGAsset.triangleAlert, width: 18, color: theme.colors.error),
            const SizedBox(width: SailStyleValues.padding08),
            Expanded(
              child: SailText.primary13(
                hashMismatchLine(names),
                color: theme.colors.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The version of [chain] as the header shows it, or null when the release has no number.
String? sidechainVersionLabel(Binary chain) {
  final version = chain.version;
  if (version.isEmpty || int.tryParse(version[0]) == null) {
    return null;
  }
  return 'v$version';
}

/// A grey square with the icon of [chain].
class SidechainIconTile extends StatelessWidget {
  final Binary? chain;
  final double size;

  const SidechainIconTile({super.key, required this.chain, this.size = 28});

  static SailSVGAsset iconFor(Binary? chain) => switch (chain) {
    Thunder() => SailSVGAsset.zap,
    BitNames() => SailSVGAsset.atSign,
    BitNamesII() => SailSVGAsset.atSign,
    BitAssets() => SailSVGAsset.gem,
    Truthcoin() => SailSVGAsset.scale,
    ZSide() => SailSVGAsset.shield,
    Photon() => SailSVGAsset.layers,
    CoinShift() => SailSVGAsset.arrowRightLeft,
    Sidepot() => SailSVGAsset.spade,
    _ => SailSVGAsset.blocks,
  };

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colors.secondaryButtonBackground,
        borderRadius: theme.chrome.radius,
      ),
      child: SailSVG.fromAsset(
        iconFor(chain),
        width: size / 2,
        height: size / 2,
        color: theme.colors.textSecondary,
      ),
    );
  }
}

/// The state of a sidechain node.
class SidechainStatus {
  final String label;
  final String? detail;
  final SailStatusTone tone;

  const SidechainStatus(this.label, {this.detail, this.tone = SailStatusTone.neutral});
}

/// A status dot, the state and its detail.
class SidechainStatusCell extends StatelessWidget {
  final SidechainStatus status;

  /// Non-null shows the detail as a link that runs this.
  final VoidCallback? onDetail;

  /// Stands between the label and the detail. Null leaves a small gap.
  final Widget? separator;

  const SidechainStatusCell({super.key, required this.status, this.onDetail, this.separator});

  @override
  Widget build(BuildContext context) {
    final detail = status.detail;
    final onDetail = this.onDetail;
    final cell = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SailStatusDot(tone: status.tone),
        const SizedBox(width: 6),
        SailText.primary12(status.label, maxLines: 1),
        if (detail != null) ...[
          separator ?? const SizedBox(width: 6),
          Flexible(
            child: onDetail == null
                ? SailText.secondary12(detail, maxLines: 1)
                : MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const ValueKey('sidechain_status_detail'),
                      onTap: onDetail,
                      child: SailText.primary12(
                        detail,
                        maxLines: 1,
                        color: SailTheme.of(context).colors.textSecondary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
          ),
        ],
      ],
    );
    return detail != null && status.tone == SailStatusTone.error ? SailTooltip(message: detail, child: cell) : cell;
  }
}

Future<void> showSidechainDetails(BuildContext context, ListSidechainsResponse_Sidechain info) {
  return showThemedDialog<void>(
    context: context,
    builder: (context) => SidechainDetailsDialog(info: info),
  );
}

/// The fields of a sidechain as its proposal declared them.
class SidechainDetailsDialog extends StatelessWidget {
  final ListSidechainsResponse_Sidechain info;

  const SidechainDetailsDialog({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    return SailDialogFrame(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SailCard(
          title: 'Sidechain Details',
          withCloseButton: true,
          child: SailDetailGroup(children: sidechainDetailLines(info)),
        ),
      ),
    );
  }
}

/// A label, a slim progress bar and its percent.
class _ActionProgress extends StatelessWidget {
  final String label;
  final double current;
  final double goal;
  final Color color;
  final String tooltip;

  const _ActionProgress({
    super.key,
    required this.label,
    required this.current,
    required this.goal,
    required this.color,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final fraction = goal > 0 ? (current / goal).clamp(0.0, 1.0) : 0.0;

    return SailTooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.secondary12(label),
          const SizedBox(width: SailStyleValues.padding08),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 64,
              height: 6,
              color: colors.backgroundSecondary,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: fraction,
                heightFactor: 1,
                child: ColoredBox(color: color),
              ),
            ),
          ),
          const SizedBox(width: SailStyleValues.padding08),
          SizedBox(
            width: 32,
            child: SailText.secondary12(progressPercent(current, goal), textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }
}

/// Whole percent done, never 100% before the goal; a dash when the goal is unknown.
@visibleForTesting
String progressPercent(double current, double goal) {
  if (goal <= 0) {
    return '—';
  }
  final percent = min((current * 100 / goal).floor(), 100);
  return current < goal ? '${min(percent, 99)}%' : '$percent%';
}

/// Downloads [sidechain]. A chain not made by Layer Two Labs first asks the user to accept the risk.
Future<void> downloadSidechain(BuildContext context, BinaryProvider binaries, Sidechain sidechain) async {
  if (!sidechain.developedByLayerTwoLabs && !await _confirmUntrustedDownload(context, sidechain)) {
    return;
  }
  await binaries.download(sidechain);
}

// Third-party sidechains aren't vetted by Layer Two Labs, so make the user
// accept the risk before the download starts.
Future<bool> _confirmUntrustedDownload(BuildContext context, Sidechain sidechain) async {
  final title = 'Download ${sidechain.name}?';
  const text =
      'This sidechain was not developed by Layer Two Labs, has not been audited for security '
      'issues, and can introduce dangerous code at any time. Run this sidechain at your own risk.';
  const action = 'Download Anyway';
  if (!context.sailTheme.isClassic) {
    return confirmInPanel(context, title: title, text: text, action: action, destructive: true);
  }
  final confirmed = await showThemedDialog<bool>(
    context: context,
    builder: (dialogContext) => SailAlertCard(
      title: title,
      subtitle: text,
      confirmText: action,
      confirmButtonVariant: ButtonVariant.destructive,
      onConfirm: () async => Navigator.of(dialogContext).pop(true),
      onCancel: () async => Navigator.of(dialogContext).pop(false),
    ),
  );
  return confirmed == true;
}

/// The RPC connection of [sidechain], or null when it has none.
RPCConnection? sidechainConnection(Sidechain sidechain) {
  // Check if binary is running
  final rpc = switch (sidechain) {
    var b when b is BitcoinCore =>
      GetIt.I.isRegistered<BitcoindConnection>() ? GetIt.I.get<BitcoindConnection>() : null,
    var b when b is Enforcer => GetIt.I.isRegistered<EnforcerRPC>() ? GetIt.I.get<EnforcerRPC>() : null,
    var b when b is BitWindow => GetIt.I.isRegistered<BitwindowRPC>() ? GetIt.I.get<BitwindowRPC>() : null,
    var b when b is Thunder => GetIt.I.isRegistered<ThunderRPC>() ? GetIt.I.get<ThunderRPC>() : null,
    var b when b is BitNames => GetIt.I.isRegistered<BitnamesRPC>() ? GetIt.I.get<BitnamesRPC>() : null,
    var b when b is BitNamesII => GetIt.I.isRegistered<Bitnames2Live>() ? GetIt.I.get<Bitnames2Live>() : null,
    var b when b is BitAssets => GetIt.I.isRegistered<BitAssetsRPC>() ? GetIt.I.get<BitAssetsRPC>() : null,
    var b when b is ZSide => GetIt.I.isRegistered<ZSideRPC>() ? GetIt.I.get<ZSideRPC>() : null,
    var b when b is Truthcoin => GetIt.I.isRegistered<TruthcoinRPC>() ? GetIt.I.get<TruthcoinRPC>() : null,
    var b when b is Photon => GetIt.I.isRegistered<PhotonRPC>() ? GetIt.I.get<PhotonRPC>() : null,
    var b when b is CoinShift => GetIt.I.isRegistered<CoinShiftRPC>() ? GetIt.I.get<CoinShiftRPC>() : null,
    var b when b is Sidepot => GetIt.I.isRegistered<SidepotRPC>() ? GetIt.I.get<SidepotRPC>() : null,
    _ => null,
  };

  return rpc;
}

/// Why the build of [sidechain] on disk cannot run on the network the node runs, or null when it can.
String? sidechainUnavailable(Sidechain sidechain) {
  if (!GetIt.I.isRegistered<BackendStateProvider>()) {
    return null;
  }
  final name = GetIt.I.get<BinaryProvider>().orchestratorName(sidechain);
  final reason = GetIt.I.get<BackendStateProvider>().binaries[name]?.unavailable ?? '';
  return reason.isEmpty ? null : reason;
}

/// True when the build of [sidechain] can run on the network the node runs.
bool sidechainStartable(Sidechain sidechain) => sidechainUnavailable(sidechain) == null;

/// True when the app runs the node of [sidechain] in its own process.
bool sidechainRunsInApp(Sidechain sidechain) {
  if (!GetIt.I.isRegistered<AppRunHost>()) {
    return false;
  }
  final name = GetIt.I.get<BinaryProvider>().orchestratorName(sidechain);
  return name != null && GetIt.I.get<AppRunHost>().hosts(name);
}

/// The next step of the node of [sidechain], or the work it does. No run means that the user must wait. Null while the
/// node runs, and for a chain with no build.
({String label, Future<void> Function()? run})? sidechainNodeStep(BuildContext context, Sidechain sidechain) {
  final binaries = GetIt.I.get<BinaryProvider>();
  final status = sidechainNodeStatus(sidechain);
  if (GetIt.I.isRegistered<DownloadProvider>() && GetIt.I.get<DownloadProvider>().statusFor(sidechain.type) != null) {
    return (label: [status.label, ?status.detail].join(' '), run: null);
  }
  final up = binaries.isSidechainUp(sidechain);
  if (binaries.isStopping(sidechain) || (binaries.isInitializing(sidechain) && !up)) {
    return (label: status.label, run: null);
  }
  final inApp = sidechainRunsInApp(sidechain);
  final localBuilds = !GetIt.I.isRegistered<NodeModeProvider>() || GetIt.I.get<NodeModeProvider>().localBuildsAvailable;
  if (up || (!localBuilds && !inApp)) {
    return null;
  }
  final name = chainName(sidechain.slot);
  if (!sidechain.isDownloaded && !inApp) {
    return (
      label: 'Download $name',
      run: () => tryOrToast(
        context,
        'Could not download $name',
        () => downloadSidechain(context, binaries, sidechain),
      ),
    );
  }
  return sidechainStartable(sidechain)
      ? (
          label: 'Start $name',
          run: () => tryOrToast(
            context,
            'Could not start $name',
            () => binaries.start(sidechain, background: true),
          ),
        )
      : null;
}

/// The state of the node of [sidechain]: download, sync, run or stop.
SidechainStatus sidechainNodeStatus(Sidechain sidechain) {
  final binaries = GetIt.I.get<BinaryProvider>();
  final progress = (GetIt.I.isRegistered<DownloadProvider>()
      ? GetIt.I.get<DownloadProvider>().statusFor(sidechain.type)
      : null);
  if (progress != null) {
    return SidechainStatus(
      sidechain.isDownloaded ? 'Updating' : 'Downloading',
      detail: progressPercent(
        progress.mbDownloaded.toDouble(),
        progress.mbTotal > 0 ? progress.mbTotal.toDouble() : 0,
      ),
      tone: SailStatusTone.warning,
    );
  }
  if (binaries.isStopping(sidechain)) {
    return const SidechainStatus('Stopping', tone: SailStatusTone.warning);
  }
  if (binaries.isSidechainUp(sidechain)) {
    final sync = _sidechainSyncInfo(sidechain);
    if (sync != null && sync.mainchainSyncing) {
      final (label, _) = mainchainSyncText(sync.mainchainSyncPhase);
      final done = sync.progressCurrent;
      final total = sync.progressGoal;
      final fraction = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;
      final percent = done < total ? min(fraction * 100, 99.9) : fraction * 100;
      return SidechainStatus(label, detail: '${percent.toStringAsFixed(1)}%', tone: SailStatusTone.warning);
    }
    if (sync != null && !sync.isSynced && sync.progressGoal > 0) {
      return SidechainStatus(
        'Syncing',
        detail: progressPercent(sync.progressCurrent, sync.progressGoal),
        tone: SailStatusTone.warning,
      );
    }
    return SidechainStatus(
      'Running',
      detail: sync != null && sync.progressCurrent > 0
          ? '${formatWithThousandSpacers(sync.progressCurrent.toInt())} block${sync.progressCurrent == 1 ? '' : 's'}'
          : null,
      tone: SailStatusTone.success,
    );
  }
  if (binaries.isInitializing(sidechain)) {
    return const SidechainStatus('Starting', tone: SailStatusTone.warning);
  }
  if (sidechainUnavailable(sidechain) case final reason?) {
    return SidechainStatus('Not available', detail: reason);
  }
  final error = binaries.connectionError(sidechain) ?? binaries.startupError(sidechain);
  if (error != null) {
    return SidechainStatus('Not running', detail: error, tone: SailStatusTone.error);
  }
  if (SailApp.activeStyle != SailThemeStyle.classic && sidechainRunsInApp(sidechain)) {
    return const SidechainStatus('Not running');
  }
  if (!sidechain.isDownloaded) {
    return const SidechainStatus('Not downloaded');
  }
  return const SidechainStatus('Not running', detail: 'Downloaded');
}

SyncInfo? _sidechainSyncInfo(Binary b) {
  final type = switch (b) {
    Thunder() => SidechainType.SIDECHAIN_TYPE_THUNDER,
    ZSide() => SidechainType.SIDECHAIN_TYPE_ZSIDE,
    BitNames() => SidechainType.SIDECHAIN_TYPE_BITNAMES,
    BitNamesII() => SidechainType.SIDECHAIN_TYPE_BITNAMES2,
    BitAssets() => SidechainType.SIDECHAIN_TYPE_BITASSETS,
    Truthcoin() => SidechainType.SIDECHAIN_TYPE_TRUTHCOIN,
    Photon() => SidechainType.SIDECHAIN_TYPE_PHOTON,
    CoinShift() => SidechainType.SIDECHAIN_TYPE_COINSHIFT,
    Sidepot() => SidechainType.SIDECHAIN_TYPE_SIDEPOT,
    _ => null,
  };
  if (type == null || !GetIt.I.isRegistered<SyncProvider>()) {
    return null;
  }
  return GetIt.I.get<SyncProvider>().sidechains[type];
}

/// Starts the node of [sidechain] and opens its window.
Future<void> startSidechainNode(Sidechain sidechain) async {
  await GetIt.I.get<BinaryProvider>().start(sidechain, background: true);
  await openSidechain(sidechain);
}

/// Opens [sidechain] in its own window, or shows the window when it is open.
Future<void> openSidechain(Sidechain sidechain) => GetIt.I.get<SidechainWindows>().open(sidechain);

class SidechainsViewModel extends BaseViewModel with ChangeTrackingMixin {
  /// Opens the withdrawal admin at a slot.
  final Future<void> Function(int slot) openWithdrawals;
  final BalanceProvider _balanceProvider = GetIt.I.get<BalanceProvider>();
  final SidechainProvider _sidechainProvider = GetIt.I.get<SidechainProvider>();
  final EnforcerRPC _enforcerRPC = GetIt.I.get<EnforcerRPC>();
  final BinaryProvider _binaryProvider = GetIt.I.get<BinaryProvider>();
  final BitcoinConfProvider _confProvider = GetIt.I.get<BitcoinConfProvider>();
  final SyncProvider _syncProvider = GetIt.I.get<SyncProvider>();
  final NodeModeProvider? _nodeMode = GetIt.I.isRegistered<NodeModeProvider>() ? GetIt.I.get<NodeModeProvider>() : null;
  DownloadProvider? get _downloadProvider =>
      GetIt.I.isRegistered<DownloadProvider>() ? GetIt.I.get<DownloadProvider>() : null;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  DownloadProgress? _downloadProgressFor(Binary b) => _downloadProvider?.statusFor(b.type);

  bool _isDownloadingFor(Binary b) => _downloadProgressFor(b) != null;

  SidechainsViewModel({this.openWithdrawals = openWithdrawalAdmin}) {
    initChangeTracker();
    selectedSidechainSlot.addListener(notifyListeners);

    _sidechainProvider.addListener(_onChange);
    _sidechainProvider.fetch();

    _walletReader.addListener(_onChange);
    _nodeMode?.addListener(_onChange);
    _balanceProvider.addListener(notifyListeners);

    _binaryProvider.addListener(_onChange);
    _binaryProvider.addListener(notifyListeners);
    _syncProvider.addListener(_onChange);
    _syncProvider.addListener(notifyListeners);
    // DownloadProvider polls every 100ms while downloads are active. Without
    // this listener the table never rebuilds during a download, so progress
    // never advances and the button doesn't flip from "Download" → "Start"
    // until the user touches the row.
    _downloadProvider?.addListener(_onChange);
    // _onChange only fires notifyListeners on start/stop transitions because
    // mbDownloaded isn't in the tracked binaryStates map — so without this
    // direct hook the in-flight progress bar never repaints (#1728). Cheap:
    // active downloads only, and the rebuild reads o(1) provider state.
    _downloadProvider?.addListener(notifyListeners);
  }

  bool get loading => _enforcerRPC.initializingBinary;

  bool get localBuildsAvailable => _nodeMode?.localBuildsAvailable ?? true;

  /// True when this device can start a sidechain, from a local build or in the app process.
  bool get canStartSidechains =>
      localBuildsAvailable || _binaryProvider.binaries.whereType<Sidechain>().any(sidechainRunsInApp);

  /// Networks that serve sidechains in light mode.
  List<String> get remoteEnforcerNetworks => _nodeMode?.remoteEnforcerNetworks ?? const [];

  /// The connection state before the tab can read BIP300 data.
  L1Gate get l1Gate => resolveL1Gate(
    walletNeedsBackends: NodeModeProvider.runsLocalBackends,
    remoteEnforcerAvailable: _nodeMode?.remoteEnforcerAvailable ?? false,
    coreConnected: _binaryProvider.isConnected(BitcoinCore()),
    enforcerConnected: _binaryProvider.isConnected(Enforcer()),
    coming:
        _binaryProvider.isInitializing(BitcoinCore()) ||
        _binaryProvider.isInitializing(Enforcer()) ||
        _isDownloadingFor(BitcoinCore()) ||
        _isDownloadingFor(Enforcer()),
    synced: NodeModeProvider.runsLocalBackends
        ? _syncProvider.isSynced
        : (_syncProvider.enforcerSyncInfo?.isSynced ?? false),
    chainIsEmpty: _regtestChainIsEmpty,
  );

  /// Regtest alone can legitimately sit at height 0 with nothing to sync from.
  /// Any reported height means it is catching up like any other chain — and an
  /// absent or failed sample is unknown, not empty, so it never opens the tab.
  bool get _regtestChainIsEmpty {
    if (_confProvider.network != BitcoinNetwork.BITCOIN_NETWORK_REGTEST) {
      return false;
    }
    if (_syncProvider.mainchainError != null || _syncProvider.enforcerError != null) {
      return false;
    }
    final mainchain = _syncProvider.mainchainSyncInfo;
    final enforcer = _syncProvider.enforcerSyncInfo;
    if (mainchain == null || enforcer == null) {
      return false;
    }
    return mainchain.progressGoal == 0 &&
        mainchain.progressCurrent == 0 &&
        enforcer.progressGoal == 0 &&
        enforcer.progressCurrent == 0;
  }

  RPCConnection get mainchainConnection => GetIt.I.get<BitcoindConnection>();
  RPCConnection get enforcerConnection => _enforcerRPC;

  SyncInfo? get mainchainSyncInfo => _syncProvider.mainchainSyncInfo;
  SyncInfo? get enforcerSyncInfo => _syncProvider.enforcerSyncInfo;

  /// The enforcer boots behind Core and reports 0/0 until headers land, which
  /// reads as a fault unless we say what it is waiting for.
  String? get enforcerInfoMessage {
    if (mainchainConnection.initializingBinary) {
      return 'Waiting for mainchain to finish initializing';
    }
    if (_syncProvider.inHeaderSync) {
      return 'Waiting for L1 to sync headers...';
    }
    return null;
  }

  Binary _binaryFor(Binary binary) =>
      _binaryProvider.binaries.firstWhere((b) => b.name == binary.name, orElse: () => binary);

  Future<void> restartDaemon(Binary binary) => _binaryProvider.restart(_binaryFor(binary));

  Future<void> stopDaemon(Binary binary) => _binaryProvider.stop(_binaryFor(binary));

  Future<void> startL1() async {
    // Starting the enforcer boots the whole L1 chain: Core first, then this.
    await _binaryProvider.start(_binaryFor(Enforcer()));
  }

  /// The daemon cards enable "View logs" on their own and then call this
  /// unconditionally, so it has to be supplied wherever a card is rendered.
  void navigateToLogs(String title, String logPath, BinaryType binaryType) =>
      unawaited(openLogWindow(title, logPath, binaryType));

  /// Check if current network supports sidechains (L2L networks only)
  bool get networkSupportsSidechains {
    final network = _confProvider.network;
    return network == BitcoinNetwork.BITCOIN_NETWORK_ECASH ||
        network == BitcoinNetwork.BITCOIN_NETWORK_SIGNET ||
        network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
  }

  /// True when no local enforcer runs, so nothing can add, remove or withdraw.
  /// Reading chains, chain settings and deposits all work without one.
  bool get sidechainManagementUnavailable => !NodeModeProvider.runsLocalBackends;

  List<SidechainOverview?> get sidechains => _sidechainProvider.sidechains;

  Sidechain? sidechainForSlot(int slot) {
    return _binaryProvider.binaries.firstWhereOrNull((b) => b is Sidechain && b.slot == slot) as Sidechain?;
  }

  RPCConnection? rpcForSlot(int slot) {
    final sidechain = sidechainForSlot(slot);
    return sidechain == null ? null : sidechainConnection(sidechain);
  }

  /// Returns names of sidechains with hash mismatches, formatted for display.
  String? get hashMismatchWarning {
    final mismatched = <String>[];
    for (final binary in _binaryProvider.binaries) {
      if (binary.downloadInfo.hashMatch == false) {
        mismatched.add(binaryTitle(binary));
      }
    }
    if (mismatched.isEmpty) {
      return null;
    }
    if (mismatched.length == 1) {
      return mismatched.first;
    }
    final last = mismatched.removeLast();
    return '${mismatched.join(', ')} and $last';
  }

  /// The user's wallet balance in BTC on the chain in [slot], or null while the chain does not run.
  ({double confirmed, double pending})? yourBalance(int slot) {
    final rpc = sidechainRPC(slot);
    if (rpc == null || !rpc.connected || !_balanceProvider.connections.contains(rpc)) {
      return null;
    }
    final (confirmed, pending) = _balanceProvider.balanceFor(rpc);
    return (confirmed: confirmed, pending: pending);
  }

  /// The state of the node in [slot], or null when this build has no binary for it.
  SidechainStatus? statusFor(int slot) {
    final sidechain = sidechainForSlot(slot);
    return sidechain == null ? null : sidechainNodeStatus(sidechain);
  }

  /// The Classic node button of [slot]: Download, Open or Exit. Null while a download runs or this build has no binary.
  Widget? nodeButton(BuildContext context, int slot) {
    final sidechain = sidechainForSlot(slot);
    if (sidechain == null || !localBuildsAvailable || _downloadProgressFor(sidechain) != null) {
      return null;
    }

    // A null action shows the button as busy.
    Widget button(String key, String label, Future<void> Function()? action) => SailButton(
      key: ValueKey('${key}_slot_${sidechain.slot}_${sidechain.name}'),
      label: label,
      variant: ButtonVariant.outline,
      small: true,
      insideTable: true,
      loading: action == null,
      onPressed: action,
    );

    if (_binaryProvider.isStopping(sidechain)) {
      return button('exiting', 'Exit', null);
    }
    if (_binaryProvider.isWindowOpen(sidechain)) {
      return button('exit', 'Exit', () => _binaryProvider.stop(sidechain));
    }
    if (_binaryProvider.isSidechainUp(sidechain)) {
      return button('open', 'Open', () => openSidechain(sidechain));
    }
    if (_binaryProvider.isInitializing(sidechain)) {
      return button('opening', 'Open', null);
    }
    if (!sidechain.isDownloaded) {
      return button('download', 'Download', () => downloadSidechain(context, _binaryProvider, sidechain));
    }
    return button('open', 'Open', () => startSidechain(sidechain));
  }

  /// The start, open and stop items of a node that the app runs in its own process.
  List<SailMenuItem> appRunMenuItems(int slot, {Future<void> Function()? beforeOpen}) {
    final sidechain = sidechainForSlot(slot);
    if (sidechain == null || !sidechainRunsInApp(sidechain) || _binaryProvider.isStopping(sidechain)) {
      return const [];
    }
    if (_binaryProvider.isConnected(sidechain)) {
      return [
        SailMenuItem(
          onSelected: () async {
            await beforeOpen?.call();
            await openSidechain(sidechain);
          },
          child: SailText.primary12('Open ${sidechain.name}'),
        ),
        SailMenuItem(
          onSelected: () => unawaited(_binaryProvider.stop(sidechain)),
          child: SailText.primary12('Stop ${sidechain.name}'),
        ),
      ];
    }
    if (_binaryProvider.isSidechainUp(sidechain) || _binaryProvider.isInitializing(sidechain)) {
      return const [];
    }
    return [
      SailMenuItem(
        onSelected: () async {
          await beforeOpen?.call();
          await startSidechain(sidechain);
        },
        child: SailText.primary12('Start ${sidechain.name}'),
      ),
    ];
  }

  /// The row button of a node that the app runs in its own process: Open when it runs, else Start.
  /// A null run means the node starts or stops, so the button waits.
  ({String label, Future<void> Function()? run})? appRunButton(int slot) {
    final sidechain = sidechainForSlot(slot);
    if (sidechain == null || !sidechainRunsInApp(sidechain)) {
      return null;
    }
    if (_binaryProvider.isConnected(sidechain)) {
      return _binaryProvider.isStopping(sidechain)
          ? (label: 'Open', run: null)
          : (label: 'Open', run: () => openSidechain(sidechain));
    }
    if (_binaryProvider.isStopping(sidechain) ||
        _binaryProvider.isSidechainUp(sidechain) ||
        _binaryProvider.isInitializing(sidechain)) {
      return (label: 'Start', run: null);
    }
    return (label: 'Start', run: () => startSidechain(sidechain));
  }

  /// Starts the node of the sidechain and opens its window.
  Future<void> startSidechain(Sidechain sidechain) => startSidechainNode(sidechain);

  Future<void> update(BuildContext context, Sidechain sidechain) async {
    try {
      await _binaryProvider.update(sidechain);
    } catch (error) {
      if (context.mounted) {
        showSailToast(context, 'Could not update ${sidechain.name}: $error', variant: SailToastVariant.destructive);
      }
    }
  }

  Future<void> refetchSidechains() => _sidechainProvider.fetch();

  Future<void> restartL1() => _binaryProvider.restartL1();

  /// Opens the chain in [slot] in its own window, or downloads it first.
  Future<void> openOrDownload(BuildContext context, int slot) async {
    final sidechain = sidechainForSlot(slot);
    if (sidechain == null) {
      return;
    }
    if (!sidechain.isDownloaded &&
        !sidechainRunsInApp(sidechain) &&
        localBuildsAvailable &&
        _downloadProgressFor(sidechain) == null) {
      await downloadSidechain(context, _binaryProvider, sidechain);
      return;
    }
    await openSidechain(sidechain);
  }

  /// The [sidechainNodeStep] of the chain in [slot].
  ({String label, Future<void> Function()? run})? nodeStep(BuildContext context, int slot) =>
      switch (sidechainForSlot(slot)) {
        final sidechain? => sidechainNodeStep(context, sidechain),
        null => null,
      };

  /// The open, start, download and stop items of the node in [slot], whichever apply.
  List<SailMenuItem> nodeMenuItems(BuildContext context, int slot, {Future<void> Function()? beforeOpen}) {
    final sidechain = sidechainForSlot(slot);
    if (sidechain == null) {
      return const [];
    }
    if (sidechainRunsInApp(sidechain)) {
      return appRunMenuItems(slot, beforeOpen: beforeOpen);
    }
    final name = sidechain.name;
    SailMenuItem item(String label, Future<void> Function() run) =>
        SailMenuItem(onSelected: () => unawaited(run()), child: SailText.primary12(label));
    final open = item('Open $name', () async {
      await beforeOpen?.call();
      await openSidechain(sidechain);
    });
    if (!localBuildsAvailable ||
        _downloadProgressFor(sidechain) != null ||
        _binaryProvider.isStopping(sidechain) ||
        _binaryProvider.isInitializing(sidechain)) {
      return [open];
    }
    if (_binaryProvider.isSidechainUp(sidechain)) {
      return [open, item('Stop $name', () => _binaryProvider.stop(sidechain))];
    }
    if (!sidechain.isDownloaded) {
      return [item('Download $name', () => downloadSidechain(context, _binaryProvider, sidechain))];
    }
    if (!sidechainStartable(sidechain)) {
      return [open];
    }
    return [
      open,
      item('Start $name', () async {
        await beforeOpen?.call();
        await startSidechain(sidechain);
      }),
    ];
  }

  /// The right-click menu of the slot list row of [slot]. No [details] is for a panel that shows them.
  /// [beforeOpen] runs before the app of the sidechain opens.
  List<SailMenuEntity> menuItems(
    BuildContext context,
    int slot, {
    bool details = true,
    Future<void> Function()? beforeOpen,
  }) {
    final overview = sidechains[slot];
    if (overview == null) {
      return [];
    }
    final binary = sidechainForSlot(slot);
    final settingsConnection = rpcForSlot(slot);
    final phone = SailStyleValues.phoneLayout(context);
    SailMenuItem item(String label, Future<void> Function() run) =>
        SailMenuItem(onSelected: () => unawaited(run()), child: SailText.primary12(label));
    return [
      ...nodeMenuItems(context, slot, beforeOpen: beforeOpen),
      if (binary != null && binary.updateAvailable) item('Update ${binary.name}', () => update(context, binary)),
      const SailMenuItemDivider(),
      item(
        'Make Deposit',
        () => !context.sailTheme.isClassic
            ? showMove(context, chain: moveChainOf(slot, overview.info.title), deposit: true)
            : phone
            ? showDepositModal(context, slot, overview.info.title)
            : showSidechainSubtab('Make Deposits', slot),
      ),
      if (!context.sailTheme.isClassic)
        item('See Withdrawals', () => showSidechainWithdrawals(slot))
      else if (!phone)
        item('See Withdrawals', () => showSidechainSubtab('See Withdrawals', slot)),
      item('ACK Withdrawals…', () => openWithdrawals(slot)),
      const SailMenuItemDivider(),
      if (details) item('Details', () => showSidechainDetails(context, overview.info)),
      if (overview.info.chaintipTxid != '')
        item('Show Chaintip Transaction', () async => showTransactionDetails(context, overview.info.chaintipTxid)),
      if (binary != null) item('View Logs', () => openLogWindow('${binary.name} Logs', binary.logPath(), binary.type)),
      if (settingsConnection != null)
        item('Node Settings', () => showChainSettings(context, connection: settingsConnection)),
    ];
  }

  /// The selected slot: the slot the user picked while it is active, else the first active slot.
  int? get selectedSlot {
    final picked = selectedSidechainSlot.value;
    if (picked != null && picked < sidechains.length && sidechains[picked] != null) {
      return picked;
    }
    final first = sidechains.indexWhere((s) => s != null);
    return first < 0 ? null : first;
  }

  /// True once the slots were read.
  bool get sidechainsLoaded => _sidechainProvider.loaded;

  /// Selects [slot] when it holds a sidechain.
  void selectSlot(int slot) {
    if (slot < sidechains.length && sidechains[slot] != null) {
      selectedSidechainSlot.value = slot;
    }
  }

  @override
  void dispose() {
    selectedSidechainSlot.removeListener(notifyListeners);
    _sidechainProvider.removeListener(_onChange);
    _walletReader.removeListener(_onChange);
    _nodeMode?.removeListener(_onChange);
    _balanceProvider.removeListener(notifyListeners);
    _binaryProvider.removeListener(_onChange);
    _binaryProvider.removeListener(notifyListeners);
    _syncProvider.removeListener(_onChange);
    _syncProvider.removeListener(notifyListeners);
    _downloadProvider?.removeListener(_onChange);
    _downloadProvider?.removeListener(notifyListeners);
    super.dispose();
  }

  void _onChange() {
    // Core data that affects the UI
    if (track('sidechains', _sidechainProvider.sidechains)) {
      _dropInactiveSelection();
    }

    // Switching between an electrum and a backend-backed wallet changes nothing
    // else tracked here, so without this the tab keeps rendering the old gate.
    final gate = l1Gate;
    if (track('l1Gate', gate) && gate == L1Gate.ready) {
      // SidechainProvider only refetches once isSynced flips, which never
      // happens on an empty regtest chain — the slot list would stay as it was
      // when the daemons were still down.
      unawaited(_sidechainProvider.fetch());
    }

    // Binary states that affect the node buttons - notify immediately
    // so sidechain list buttons update instantly when binaries connect/disconnect.
    final binaryChanged = track('binaryStates', _getBinaryStates());

    // Loading and error states
    track('loading', loading);
    // Error handling
    final errorChanged = track('error', _sidechainProvider.error);
    if (errorChanged) {
      setErrorForObject('sidechain', _sidechainProvider.error);
    }

    if (binaryChanged) {
      // Binary state changes (connect/disconnect/start/stop) must rebuild
      // immediately - bypass the ChangeTrackingMixin debounce.
      notifyListeners();
    } else {
      notifyIfChanged();
    }
  }

  /// Moves the selection to the first active slot once the picked slot is no longer active.
  void _dropInactiveSelection() {
    final picked = selectedSidechainSlot.value;
    if (picked == null || sidechains.elementAtOrNull(picked) != null) {
      return;
    }
    final first = sidechains.indexWhere((s) => s != null);
    if (first >= 0) {
      selectedSidechainSlot.value = first;
    }
  }

  // Helper method to track binary states efficiently.
  // Uses per-binary helper methods for connected/initializing/stopping,
  // and tracks errors + download state for status icon tooltips.
  Map<String, dynamic> _getBinaryStates() {
    final states = <String, dynamic>{};

    for (final binary in _binaryProvider.binaries) {
      final key = binary.name;
      states['${key}_connected'] = _binaryProvider.isConnected(binary);
      states['${key}_initializing'] = _binaryProvider.isInitializing(binary);
      states['${key}_stopping'] = _binaryProvider.isStopping(binary);
      states['${key}_downloading'] = _isDownloadingFor(binary);
      states['${key}_error'] = _binaryProvider.connectionError(binary);
      states['${key}_downloaded'] = binary.isDownloaded;
    }

    return states;
  }
}
