import 'package:bitwindow/dialogs/network_statistics_dialog.dart';
import 'package:bitwindow/pages/debug_window.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const String _title = 'Debug';

/// The Debug page: the node, its processes, its console, its network, its peers and the binaries.
class DebugView extends StatefulWidget {
  const DebugView({super.key});

  @override
  State<DebugView> createState() => _DebugViewState();
}

class _DebugViewState extends State<DebugView> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = ModernPillTabs(
      labels: const ['Information', 'Processes', 'Console', 'Network', 'Peers', 'Binaries'],
      onCard: false,
      selected: _tab,
      onChanged: (tab) => setState(() => _tab = tab),
    );
    return KeyedSubtree(
      key: ValueKey(_tab),
      child: switch (_tab) {
        0 => ModernReadPage(
          title: _title,
          tabs: tabs,
          read: readNodeInfo,
          failure: 'Could not read the node information',
          children: (context, info) => [for (final section in nodeSections(info)) ModernDebugCard(section)],
        ),
        1 => _Processes(tabs: tabs),
        2 => ModernToolPage(
          title: _title,
          tabs: tabs,
          children: (context) => const [ModernFillSliver(child: CLIConsoleView())],
        ),
        3 => ModernReadPage(
          title: _title,
          tabs: tabs,
          read: () => GetIt.I.get<BitwindowRPC>().bitwindowd.getNetworkStats(),
          failure: 'Failed to load network statistics',
          children: (context, stats) => [for (final section in networkSections(stats)) ModernDebugCard(section)],
        ),
        4 => ModernReadPage(
          title: _title,
          tabs: tabs,
          read: readPeers,
          failure: 'Could not read the peers',
          children: (context, peers) => [
            ModernListSliver(
              title: 'Peers',
              emptyText: 'No peers connected',
              itemCount: peers.length,
              itemBuilder: (context, i) => _PeerRow(peers[i]),
            ),
          ],
        ),
        _ => _Binaries(tabs: tabs),
      },
    );
  }
}

class _Processes extends StatefulWidget {
  final ModernPillTabs tabs;

  const _Processes({required this.tabs});

  @override
  State<_Processes> createState() => _ProcessesState();
}

class _ProcessesState extends State<_Processes> {
  final DrivechaindState _drivechaind = DrivechaindState();
  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();

  @override
  void dispose() {
    _drivechaind.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_drivechaind, _binaries, GetIt.I.get<BitcoinConfProvider>()]),
    builder: (context, _) => ModernToolPage(
      title: _title,
      tabs: widget.tabs,
      children: (context) => [
        ModernListSliver(
          title: 'Processes',
          emptyText: 'No processes running',
          itemCount: _binaries.binaries.length,
          itemBuilder: (context, i) {
            final binary = _binaries.binaries[i];
            final state = processState(binary, _drivechaind);
            return ModernStateRow(
              icon: SailSVGAsset.iconTerminal,
              title: binary.name,
              subtitle: '${binaryTypeName(binary)} · Port ${state.port}',
              state: state.label,
              tone: state.tone,
            );
          },
        ),
      ],
    ),
  );
}

String _ping(double seconds) => '${(seconds * 1000).round()} ms';

class _PeerRow extends StatelessWidget {
  final PeerInfo peer;

  const _PeerRow(this.peer);

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('peer_${peer.id}'),
    icon: SailSVGAsset.wifi,
    title: peer.addr,
    subtitle: [
      if (peer.subVer.isNotEmpty) peer.subVer,
      peer.inbound ? 'Inbound' : 'Outbound',
    ].join(' · '),
    trailing: ModernAmount(_ping(peer.pingTime), '', chevron: true),
    onTap: () => ModernColumns.show(
      context,
      id: 'peer_${peer.id}',
      phonePage: true,
      (context, close) => PeerPanel(peer: peer, close: close),
    ),
  );
}

/// One peer: its connection, its sync and its traffic.
class PeerPanel extends StatelessWidget {
  final PeerInfo peer;
  final Future<void> Function() close;

  const PeerPanel({super.key, required this.peer, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Peer ${peer.id}',
    close: close,
    children: [
      ModernValueRow('Address', peer.addr, onTap: () => copyValue(context, 'Address', peer.addr)),
      ModernValueRow('Subversion', peer.subVer),
      ModernValueRow('Connection', peer.inbound ? 'Inbound' : 'Outbound'),
      ModernValueRow('Ping', _ping(peer.pingTime)),
      ModernValueRow('Received', formatTraffic(peer.bytesRecv)),
      ModernValueRow('Sent', formatTraffic(peer.bytesSent)),
      for (final (title, details) in peerSections(peer)) ...[
        ModernGroupTitle(title),
        for (final MapEntry(:key, :value) in details.entries)
          if (value.isNotEmpty && !_shown.contains(key)) ModernValueRow(key, value),
      ],
    ],
  );

  /// The fields that the top of the panel shows.
  static const _shown = {
    'ID',
    'Address',
    'Subversion',
    'Inbound',
    'Ping Time',
    'Bytes Sent',
    'Bytes Received',
  };
}

class _Binaries extends StatelessWidget {
  final ModernPillTabs tabs;

  const _Binaries({required this.tabs});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BinaryProvider>();
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) => ModernToolPage(
        title: _title,
        tabs: tabs,
        children: (context) => [
          ModernListSliver(
            title: 'Binary Hashes',
            emptyText: 'No binaries configured',
            itemCount: provider.binaries.length,
            itemBuilder: (context, i) => _BinaryRow(provider.binaries[i]),
          ),
        ],
      ),
    );
  }
}

class _BinaryRow extends StatelessWidget {
  final Binary binary;

  const _BinaryRow(this.binary);

  @override
  Widget build(BuildContext context) {
    final status = binary.isDownloaded ? 'Downloaded' : 'Not downloaded';
    final match = binary.downloadInfo.hashMatch;
    final subtitle = [if (binary.version.isNotEmpty) binary.version, status].join(' · ');
    Future<void> open() => ModernColumns.show(
      context,
      id: 'binary_${binary.name}',
      (context, close) => BinaryPanel(binary: binary, close: close),
    );
    if (match == null) {
      return ModernRow(icon: SailSVGAsset.fileText, title: binary.name, subtitle: subtitle, onTap: open);
    }
    return ModernStateRow(
      icon: SailSVGAsset.fileText,
      title: binary.name,
      subtitle: subtitle,
      state: hashVerdict(match),
      tone: match ? SailStatusTone.success : SailStatusTone.error,
      onTap: open,
    );
  }
}

/// One binary with its SHA256 hash.
class BinaryPanel extends StatelessWidget {
  final Binary binary;
  final Future<void> Function() close;

  const BinaryPanel({super.key, required this.binary, required this.close});

  @override
  Widget build(BuildContext context) {
    final hash = binary.downloadInfo.hash;
    return ModernPanel(
      title: binary.name,
      close: close,
      footer: hash == null ? null : ModernButton('Copy Hash', onPressed: () => copyValue(context, 'SHA256 hash', hash)),
      children: [
        ModernValueRow('Version', binary.version),
        ModernValueRow('Status', binary.isDownloaded ? 'Downloaded' : 'Not downloaded'),
        ModernValueRow('Verified', hashVerdict(binary.downloadInfo.hashMatch)),
        ModernValueRow('SHA256 Hash', hash ?? '-'),
      ],
    );
  }
}
