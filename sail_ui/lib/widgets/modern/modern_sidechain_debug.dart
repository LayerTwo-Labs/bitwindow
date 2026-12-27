import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Debug page of a sidechain: the node, the processes, the console, the peers and the RPC methods.
class ModernSidechainDebug extends StatefulWidget {
  final SidechainRPC rpc;
  final String sidechainName;

  const ModernSidechainDebug({super.key, required this.rpc, required this.sidechainName});

  @override
  State<ModernSidechainDebug> createState() => _ModernSidechainDebugState();
}

class _ModernSidechainDebugState extends State<ModernSidechainDebug> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final rpc = widget.rpc;
    const title = 'Debug';
    final tabs = ModernPillTabs(
      labels: const ['Information', 'Processes', 'Console', 'Peers', 'RPC Methods'],
      onCard: false,
      selected: _tab,
      onChanged: (tab) => setState(() => _tab = tab),
    );
    return KeyedSubtree(
      key: ValueKey(_tab),
      child: switch (_tab) {
        0 => ModernReadPage(
          title: title,
          tabs: tabs,
          read: () => readSidechainInfo(rpc),
          autoRefresh: const Duration(seconds: 5),
          failure: 'Failed to load information',
          children: (context, info) => [
            for (final section in sidechainSections(rpc, widget.sidechainName, info, keep: 4)) ModernDebugCard(section),
          ],
        ),
        1 => _Processes(title: title, tabs: tabs),
        2 => ModernToolPage(
          title: title,
          tabs: tabs,
          children: (context) => const [ModernFillSliver(child: CLIConsoleView())],
        ),
        3 => ModernReadPage(
          title: title,
          tabs: tabs,
          read: () => readSidechainPeers(rpc),
          autoRefresh: const Duration(seconds: 10),
          failure: 'Failed to load peers',
          actions: (context, reload) => [
            ModernRoundButton(
              icon: SailSVGAsset.plus,
              tooltip: 'Connect Peer',
              onTap: () => ModernColumns.show(
                context,
                id: 'connect_peer',
                (context, close) => ConnectPeerPanel(rpc: rpc, onConnected: reload, close: close),
              ),
            ),
          ],
          children: (context, peers) => [
            ModernListSliver(
              title: 'Peers',
              trailing: ModernText(
                '${peers.where((peer) => peer.tone == SailStatusTone.success).length} connected',
                size: 14,
                color: SailTheme.of(context).colors.textSecondary,
              ),
              emptyText: 'No peers connected',
              itemCount: peers.length,
              itemBuilder: (context, i) => ModernStateRow(
                icon: SailSVGAsset.wifi,
                title: peers[i].address,
                state: peers[i].status,
                tone: peers[i].tone,
              ),
            ),
          ],
        ),
        _ => _Methods(title: title, tabs: tabs, rpc: rpc),
      },
    );
  }
}

class _Processes extends StatelessWidget {
  final String title;
  final ModernPillTabs tabs;

  const _Processes({required this.title, required this.tabs});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BinaryProvider>();
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) => ModernToolPage(
        title: title,
        tabs: tabs,
        children: (context) => [
          ModernListSliver(
            title: 'Processes',
            emptyText: 'No processes running',
            itemCount: provider.binaries.length,
            itemBuilder: (context, i) {
              final binary = provider.binaries[i];
              final state = binaryState(provider, binary);
              return ModernStateRow(
                icon: SailSVGAsset.iconTerminal,
                title: binary.name,
                subtitle: '${binaryTypeName(binary)} · Port ${binary.port}',
                state: state.label,
                tone: state.tone,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Connects the node of a sidechain to a peer.
class ConnectPeerPanel extends StatefulWidget {
  final SidechainRPC rpc;
  final Future<void> Function() onConnected;
  final Future<void> Function() close;

  const ConnectPeerPanel({super.key, required this.rpc, required this.onConnected, required this.close});

  @override
  State<ConnectPeerPanel> createState() => _ConnectPeerPanelState();
}

class _ConnectPeerPanelState extends State<ConnectPeerPanel> {
  final TextEditingController _address = TextEditingController();
  bool _connecting = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final address = _address.text.trim();
    if (address.isEmpty) {
      setState(() => _error = 'Please enter a peer address');
      return;
    }
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await widget.rpc.callRAW('connect_peer', [address]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Failed to connect: ${extractConnectException(e)}';
        });
      }
      return;
    }
    if (mounted) {
      final reload = widget.onConnected;
      showSailToast(context, 'Connecting to $address...');
      await widget.close();
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Connect to Peer',
    close: widget.close,
    locked: _connecting,
    footer: ModernButton('Connect', loading: _connecting, onPressed: _connect),
    children: [
      ModernField(
        controller: _address,
        label: 'Address',
        hint: peerAddressHint,
        autofocus: true,
        error: _error,
        onSubmitted: (_) => _connect(),
      ),
    ],
  );
}

class _Methods extends StatefulWidget {
  final String title;
  final ModernPillTabs tabs;
  final SidechainRPC rpc;

  const _Methods({required this.title, required this.tabs, required this.rpc});

  @override
  State<_Methods> createState() => _MethodsState();
}

class _MethodsState extends State<_Methods> {
  final TextEditingController _query = TextEditingController();
  late final List<String> _methods = [...widget.rpc.getMethods()]..sort();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _query,
    builder: (context, _) {
      final query = _query.text.toLowerCase();
      final shown = _methods.where((method) => method.toLowerCase().contains(query)).toList();
      return ModernToolPage(
        title: widget.title,
        tabs: widget.tabs,
        search: ModernSearch(_query, 'Search methods...'),
        children: (context) => [
          ModernListSliver(
            title: 'RPC Methods',
            trailing: ModernText(
              '${shown.length} method${shown.length == 1 ? '' : 's'}',
              size: 14,
              color: SailTheme.of(context).colors.textSecondary,
            ),
            emptyText: 'No method found',
            itemCount: shown.length,
            itemBuilder: (context, i) => ModernRow(
              icon: SailSVGAsset.iconTerminal,
              title: shown[i],
              onTap: () => ModernColumns.show(
                context,
                id: 'method_${shown[i]}',
                phonePage: true,
                (context, close) => MethodPanel(rpc: widget.rpc, method: shown[i], close: close),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Calls one RPC method, and shows its result.
class MethodPanel extends StatefulWidget {
  final SidechainRPC rpc;
  final String method;
  final Future<void> Function() close;

  const MethodPanel({super.key, required this.rpc, required this.method, required this.close});

  @override
  State<MethodPanel> createState() => _MethodPanelState();
}

class _MethodPanelState extends State<MethodPanel> {
  final TextEditingController _params = TextEditingController();
  bool _running = false;
  String? _result;
  String? _error;

  @override
  void dispose() {
    _params.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _result = null;
      _error = null;
    });
    String? result;
    String? error;
    try {
      result = await callSidechainMethod(widget.rpc, widget.method, _params.text);
    } catch (e) {
      error = extractConnectException(e);
    }
    if (mounted) {
      setState(() {
        _running = false;
        _result = result;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return ModernPanel(
      title: widget.method,
      close: widget.close,
      footer: ModernButton('Execute', loading: _running, onPressed: _run),
      children: [
        ModernField(
          controller: _params,
          label: 'Parameters (Optional)',
          hint: 'Enter parameters (JSON or string)',
          lines: 2,
        ),
        const SizedBox(height: 16),
        if (_error case final error?) ModernFormError(error),
        if (_result case final result?) ...[
          Row(
            children: [
              const Expanded(child: ModernGroupTitle('Result')),
              ModernLink('Copy', onTap: () => copyValue(context, 'Result', result)),
            ],
          ),
          SelectableText(
            result,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: theme.colors.text,
              fontFamily: theme.chrome.textFamily(monospace: true),
            ),
          ),
        ],
      ],
    );
  }
}
