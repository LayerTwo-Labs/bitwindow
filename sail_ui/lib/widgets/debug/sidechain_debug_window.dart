import 'dart:async';

import 'package:flutter/material.dart' show Dialog, SelectableText;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// A comprehensive debug window for sidechain applications.
/// Provides tabs for Information, Processes, Console, and Peers.
class SidechainDebugWindow extends StatelessWidget {
  final SidechainRPC rpc;
  final String sidechainName;

  const SidechainDebugWindow({
    super.key,
    required this.rpc,
    required this.sidechainName,
  });

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return ModernSidechainDebug(rpc: rpc, sidechainName: sidechainName);
    }
    return InlineTabBar(
      tabs: [
        TabItem(
          label: 'Information',
          child: SidechainInfoTab(rpc: rpc, sidechainName: sidechainName),
        ),
        const TabItem(label: 'Processes', child: SidechainProcessesTab()),
        TabItem(
          label: 'Console',
          child: SidechainConsoleTab(sidechainName: sidechainName),
        ),
        TabItem(
          label: 'Peers',
          child: SidechainPeersTab(rpc: rpc),
        ),
        TabItem(
          label: 'RPC Methods',
          child: SidechainRPCMethodsTab(rpc: rpc),
        ),
      ],
    );
  }
}

/// A debug tab: a flat head and body.
class _DebugPanel extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> actions;
  final Widget child;

  const _DebugPanel({required this.title, required this.subtitle, this.actions = const [], required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary15(title, bold: true),
                  SailText.secondary12(subtitle),
                ],
              ),
            ),
            for (final action in actions) ...[const SizedBox(width: SailStyleValues.padding12), action],
          ],
        ),
        const SizedBox(height: SailStyleValues.padding12),
        Expanded(child: child),
      ],
    );
  }
}

/// A table on a grey box.
class _GreyTable extends StatelessWidget {
  final Widget table;

  const _GreyTable({required this.table});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: table,
    );
  }
}

/// A state dot before its label.
class _DotLabel extends StatelessWidget {
  final String label;
  final SailStatusTone tone;

  const _DotLabel({required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SailStatusDot(tone: tone),
        const SizedBox(width: 6),
        Flexible(child: SailText.primary13(label, maxLines: 1)),
      ],
    );
  }
}

/// What the node of a sidechain says about its chain and its wallet. The wealth is null for a chain that has none.
typedef SidechainInfo = ({BlockchainInfo chain, double confirmed, double unconfirmed, double? wealth});

Future<SidechainInfo> readSidechainInfo(SidechainRPC rpc) async {
  final chain = await rpc.getBlockchainInfo();
  final (confirmed, unconfirmed) = await rpc.balance();
  return (chain: chain, confirmed: confirmed, unconfirmed: unconfirmed, wealth: await _sidechainWealth(rpc));
}

Future<double?> _sidechainWealth(SidechainRPC rpc) async {
  try {
    final result = await rpc.callRAW('sidechain_wealth');
    return result is int ? satoshiToBTC(result) : null;
  } catch (_) {
    // Not every sidechain has this method.
    return null;
  }
}

/// The sections of the Information tab. [keep] is the count of characters at each end of a hash.
List<DebugSection> sidechainSections(SidechainRPC rpc, String sidechainName, SidechainInfo info, {int keep = 10}) {
  final coins = GetIt.I<FormatterProvider>().formatBTC;
  return [
    (
      'General Info',
      {'Sidechain': sidechainName, 'Network': info.chain.chain, 'Connected': rpc.connected ? 'Yes' : 'No'},
    ),
    (
      'Blockchain Info',
      {
        'Current Block Height': formatWithThousandSpacers(info.chain.blocks),
        'Headers': formatWithThousandSpacers(info.chain.headers),
        'Best Block Hash': _truncateHash(info.chain.bestBlockHash, keep),
        'Sync Progress': '${(info.chain.verificationProgress * 100).toStringAsFixed(0)}%',
      },
    ),
    (
      'Wallet Info',
      {
        'Confirmed Balance': coins(info.confirmed),
        'Unconfirmed Balance': coins(info.unconfirmed),
        'Total Balance': coins(info.confirmed + info.unconfirmed),
        if (info.wealth case final wealth?) 'Total Sidechain Wealth': coins(wealth),
      },
    ),
  ];
}

String _truncateHash(String hash, int keep) =>
    hash.length <= keep * 2 ? hash : '${hash.substring(0, keep)}...${hash.substring(hash.length - keep)}';

/// Information tab showing sidechain blockchain info, balance, and wealth.
class SidechainInfoTab extends StatefulWidget {
  final SidechainRPC rpc;
  final String sidechainName;

  const SidechainInfoTab({
    super.key,
    required this.rpc,
    required this.sidechainName,
  });

  @override
  State<SidechainInfoTab> createState() => _SidechainInfoTabState();
}

class _SidechainInfoTabState extends State<SidechainInfoTab> {
  SidechainInfo? _info;
  bool _isLoading = true;
  String? _error;
  Timer? _autoRefreshTimer;
  bool _autoRefreshEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  void _toggleAutoRefresh() {
    setState(() {
      _autoRefreshEnabled = !_autoRefreshEnabled;
      if (_autoRefreshEnabled) {
        _autoRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          if (mounted) {
            _loadInfo();
          }
        });
      } else {
        _autoRefreshTimer?.cancel();
        _autoRefreshTimer = null;
      }
    });
  }

  Future<void> _loadInfo() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final info = await readSidechainInfo(widget.rpc);
      if (mounted) {
        setState(() {
          _info = info;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const _DebugPanel(
        title: 'Debug Information',
        subtitle: 'General information about the sidechain node',
        child: Center(child: LoadingIndicator()),
      );
    }

    if (_error != null) {
      return _DebugPanel(
        title: 'Debug Information',
        subtitle: 'General information about the sidechain node',
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SailText.secondary13('Failed to load information'),
              const SizedBox(height: 8),
              SailText.secondary12(
                _error!,
                color: context.sailTheme.colors.error,
              ),
              const SizedBox(height: 16),
              SailButton(label: 'Retry', onPressed: () async => _loadInfo()),
            ],
          ),
        ),
      );
    }

    final actions = [
      SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailText.secondary12('Auto-Refresh'),
          SailToggle(
            value: _autoRefreshEnabled,
            onChanged: (_) => _toggleAutoRefresh(),
          ),
        ],
      ),
      SailButton(
        label: 'Refresh',
        onPressed: () async => _loadInfo(),
        variant: ButtonVariant.outline,
      ),
    ];
    final sections = [
      for (final (title, details) in sidechainSections(widget.rpc, widget.sidechainName, _info!))
        SidechainInfoSection(title: title, details: details),
    ];

    return _DebugPanel(
      title: 'Debug Information',
      subtitle: 'General information about the ${widget.sidechainName} node',
      actions: actions,
      child: SingleChildScrollView(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) const SizedBox(width: SailStyleValues.padding12),
              Expanded(child: section),
            ],
          ],
        ),
      ),
    );
  }
}

/// Section widget for displaying grouped information.
class SidechainInfoSection extends StatelessWidget {
  final String title;
  final Map<String, String> details;

  const SidechainInfoSection({
    super.key,
    required this.title,
    required this.details,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailText.primary13(title, bold: true),
        const SizedBox(height: SailStyleValues.padding08),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12, vertical: 6),
          decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
          child: Column(
            children: [
              for (final e in details.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SailText.secondary13(e.key),
                      const SizedBox(width: SailStyleValues.padding12),
                      Expanded(
                        child: SailText.primary13(
                          e.value,
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The state of [binary].
({String label, SailStatusTone tone}) binaryState(BinaryProvider binaries, Binary binary) =>
    binaries.isConnected(binary)
    ? (label: 'Connected', tone: SailStatusTone.success)
    : binaries.isInitializing(binary)
    ? (label: 'Initializing', tone: SailStatusTone.warning)
    : (label: 'Disconnected', tone: SailStatusTone.error);

/// Processes tab showing running binaries managed by the application.
class SidechainProcessesTab extends StatelessWidget {
  const SidechainProcessesTab({super.key});

  @override
  Widget build(BuildContext context) {
    final binaryProvider = GetIt.I.get<BinaryProvider>();
    final theme = context.sailTheme;

    return ListenableBuilder(
      listenable: binaryProvider,
      builder: (context, _) {
        final allBinaries = binaryProvider.binaries;

        return _DebugPanel(
          title: 'Binaries',
          subtitle: 'Managed by orchestrator',
          child: _GreyTable(
            table: SailTable(
              backgroundColor: theme.colors.formField,
              getRowId: (index) => allBinaries[index].name,
              headerBuilder: (context) => [
                const SailTableHeaderCell(name: 'Name'),
                const SailTableHeaderCell(name: 'Type'),
                const SailTableHeaderCell(name: 'Port'),
                const SailTableHeaderCell(name: 'Status'),
              ],
              rowBuilder: (context, row, selected) {
                final binary = allBinaries[row];
                final state = binaryState(binaryProvider, binary);
                return [
                  SailTableCell(value: binary.name),
                  SailTableCell(value: binary.type.name),
                  SailTableCell(value: binary.port.toString()),
                  SailTableCell(
                    value: state.label,
                    child: _DotLabel(label: state.label, tone: state.tone),
                  ),
                ];
              },
              rowCount: allBinaries.length,
              emptyPlaceholder: 'No processes running',
            ),
          ),
        );
      },
    );
  }
}

/// Console tab wrapping the integrated console view.
class SidechainConsoleTab extends StatelessWidget {
  final String sidechainName;

  const SidechainConsoleTab({super.key, required this.sidechainName});

  @override
  Widget build(BuildContext context) {
    return _DebugPanel(
      title: 'Debug Console',
      subtitle: 'Execute $sidechainName CLI commands',
      child: const CLIConsoleView(),
    );
  }
}

Future<List<SidechainPeerInfo>> readSidechainPeers(SidechainRPC rpc) async {
  final peers = await rpc.callRAW('list_peers');
  return [
    if (peers is List)
      for (final peer in peers)
        if (peer is Map<String, dynamic>) SidechainPeerInfo.fromJson(peer),
  ];
}

/// Peers tab showing connected peers.
class SidechainPeersTab extends StatefulWidget {
  final SidechainRPC rpc;

  const SidechainPeersTab({super.key, required this.rpc});

  @override
  State<SidechainPeersTab> createState() => _SidechainPeersTabState();
}

class _SidechainPeersTabState extends State<SidechainPeersTab> {
  List<SidechainPeerInfo> _peers = [];
  bool _isLoading = true;
  String? _error;
  Timer? _autoRefreshTimer;
  bool _autoRefreshEnabled = false;

  @override
  void initState() {
    super.initState();
    _loadPeers();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  void _toggleAutoRefresh() {
    setState(() {
      _autoRefreshEnabled = !_autoRefreshEnabled;
      if (_autoRefreshEnabled) {
        _autoRefreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
          if (mounted) {
            _loadPeers();
          }
        });
      } else {
        _autoRefreshTimer?.cancel();
        _autoRefreshTimer = null;
      }
    });
  }

  Future<void> _connectPeer(String address) async {
    try {
      await widget.rpc.callRAW('connect_peer', [address]);
      if (mounted) {
        showSailToast(context, 'Connecting to $address...');
        await _loadPeers();
      }
    } catch (e) {
      if (mounted) {
        showSailToast(
          context,
          'Failed to connect: $e',
          variant: SailToastVariant.destructive,
        );
      }
    }
  }

  void _showConnectPeerDialog() {
    showThemedDialog(
      context: context,
      builder: (context) => ConnectPeerDialog(onConnect: _connectPeer),
    );
  }

  Future<void> _loadPeers() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final peers = await readSidechainPeers(widget.rpc);
      if (mounted) {
        setState(() {
          _peers = peers;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;

    if (_isLoading) {
      return const _DebugPanel(
        title: 'Peer Information',
        subtitle: 'Connected peers and their details',
        child: Center(child: LoadingIndicator()),
      );
    }

    if (_error != null) {
      return _DebugPanel(
        title: 'Peer Information',
        subtitle: 'Connected peers and their details',
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SailText.secondary13('Failed to load peers'),
              const SizedBox(height: 8),
              SailText.secondary12(_error!, color: theme.colors.error),
              const SizedBox(height: 16),
              SailButton(label: 'Retry', onPressed: () async => _loadPeers()),
            ],
          ),
        ),
      );
    }

    return _DebugPanel(
      title: 'Peer Information',
      subtitle: 'Connected peers and their details',
      actions: [
        SailRow(
          spacing: SailStyleValues.padding08,
          children: [
            SailText.secondary12('Auto-Refresh'),
            SailToggle(
              value: _autoRefreshEnabled,
              onChanged: (_) => _toggleAutoRefresh(),
            ),
          ],
        ),
        SailButton(
          label: 'Connect Peer',
          onPressed: () async => _showConnectPeerDialog(),
        ),
        SailButton(
          label: 'Refresh',
          onPressed: () async => _loadPeers(),
          variant: ButtonVariant.outline,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.secondary13('${_peers.length} peer(s) connected'),
          const SizedBox(height: SailStyleValues.padding08),
          Expanded(
            child: _GreyTable(
              table: SailTable(
                backgroundColor: theme.colors.formField,
                getRowId: (index) => _peers[index].address,
                headerBuilder: (context) => [
                  const SailTableHeaderCell(name: 'Address'),
                  const SailTableHeaderCell(name: 'Status'),
                ],
                rowBuilder: (context, row, selected) {
                  final peer = _peers[row];
                  return [
                    SailTableCell(value: peer.address),
                    SailTableCell(
                      value: peer.status,
                      child: _DotLabel(
                        label: peer.status,
                        tone: peer.tone,
                      ),
                    ),
                  ];
                },
                rowCount: _peers.length,
                emptyPlaceholder: 'No peers connected',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Generic peer info class that works across all sidechains.
class SidechainPeerInfo {
  final String address;
  final String status;

  SidechainPeerInfo({required this.address, required this.status});

  SailStatusTone get tone =>
      status.toLowerCase().contains('connected') ? SailStatusTone.success : SailStatusTone.neutral;

  factory SidechainPeerInfo.fromJson(Map<String, dynamic> json) {
    return SidechainPeerInfo(
      address: json['address'] as String? ?? json['addr'] as String? ?? 'Unknown',
      status: json['status'] as String? ?? json['state'] as String? ?? 'Connected',
    );
  }
}

const String peerAddressHint = 'e.g., 127.0.0.1:8080 or peer.example.com:8080';

/// Dialog for connecting to a new peer.
class ConnectPeerDialog extends StatefulWidget {
  final Future<void> Function(String address) onConnect;

  const ConnectPeerDialog({super.key, required this.onConnect});

  @override
  State<ConnectPeerDialog> createState() => _ConnectPeerDialogState();
}

class _ConnectPeerDialogState extends State<ConnectPeerDialog> {
  final _addressController = TextEditingController();
  bool _isConnecting = false;
  String? _error;

  @override
  void dispose() {
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      setState(() => _error = 'Please enter a peer address');
      return;
    }

    setState(() {
      _isConnecting = true;
      _error = null;
    });

    try {
      await widget.onConnect(address);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isConnecting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return Dialog(
      backgroundColor: theme.colors.backgroundSecondary,
      shape: RoundedRectangleBorder(borderRadius: theme.chrome.radiusLarge),
      child: SizedBox(
        width: 440,
        child: SailCard(
          title: 'Connect to Peer',
          withCloseButton: true,
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SailText.secondary13('Enter the address of the peer you want to connect to.'),
              SailTextField(
                controller: _addressController,
                hintText: peerAddressHint,
                enabled: !_isConnecting,
                errorText: _error,
              ),
              SailDialogActionButton(
                action: SailDialogAction(
                  label: 'Connect',
                  loadingLabel: _isConnecting ? 'Connecting...' : null,
                  onPressed: _connect,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calls [method] with [params], which is a JSON array, one value or empty. Returns the result as text.
Future<String> callSidechainMethod(SidechainRPC rpc, String method, String params) async =>
    _formatResult(await rpc.callRAW(method, _parseParams(params.trim())));

List<dynamic>? _parseParams(String text) {
  if (text.isEmpty) {
    return null;
  }
  return text.startsWith('[') ? _parseJsonArray(text) : [text];
}

List<dynamic> _parseJsonArray(String text) {
  // Simple JSON array parser
  final result = <dynamic>[];
  var depth = 0;
  var inString = false;
  var escape = false;
  var currentItem = StringBuffer();

  for (var i = 0; i < text.length; i++) {
    final char = text[i];

    if (escape) {
      currentItem.write(char);
      escape = false;
      continue;
    }

    if (char == '\\' && inString) {
      currentItem.write(char);
      escape = true;
      continue;
    }

    if (char == '"') {
      inString = !inString;
      currentItem.write(char);
      continue;
    }

    if (inString) {
      currentItem.write(char);
      continue;
    }

    if (char == '[') {
      if (depth > 0) {
        currentItem.write(char);
      }
      depth++;
      continue;
    }

    if (char == ']') {
      depth--;
      if (depth == 0) {
        final item = currentItem.toString().trim();
        if (item.isNotEmpty) {
          result.add(_parseValue(item));
        }
      } else {
        currentItem.write(char);
      }
      continue;
    }

    if (char == ',' && depth == 1) {
      final item = currentItem.toString().trim();
      if (item.isNotEmpty) {
        result.add(_parseValue(item));
      }
      currentItem = StringBuffer();
      continue;
    }

    if (depth > 0) {
      currentItem.write(char);
    }
  }

  return result;
}

dynamic _parseValue(String value) {
  if (value == 'null') {
    return null;
  }
  if (value == 'true') {
    return true;
  }
  if (value == 'false') {
    return false;
  }
  if (value.startsWith('"') && value.endsWith('"')) {
    return value.substring(1, value.length - 1);
  }
  final asInt = int.tryParse(value);
  if (asInt != null) {
    return asInt;
  }
  final asDouble = double.tryParse(value);
  if (asDouble != null) {
    return asDouble;
  }
  return value;
}

String _formatResult(dynamic result) {
  if (result == null) {
    return 'null';
  }
  if (result is Map || result is List) {
    try {
      const encoder = JsonEncoder.withIndent('  ');
      return encoder.convert(result);
    } catch (e) {
      return result.toString();
    }
  }
  return result.toString();
}

/// RPC Methods tab showing available RPC methods for the sidechain.
class SidechainRPCMethodsTab extends StatefulWidget {
  final SidechainRPC rpc;

  const SidechainRPCMethodsTab({super.key, required this.rpc});

  @override
  State<SidechainRPCMethodsTab> createState() => _SidechainRPCMethodsTabState();
}

class _SidechainRPCMethodsTabState extends State<SidechainRPCMethodsTab> {
  List<String> _methods = [];
  List<String> _filteredMethods = [];
  final _searchController = TextEditingController();
  String? _selectedMethod;
  String? _methodResult;
  bool _isExecuting = false;
  final _paramsController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadMethods();
    _searchController.addListener(_filterMethods);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _paramsController.dispose();
    super.dispose();
  }

  void _loadMethods() {
    final methods = widget.rpc.getMethods();
    setState(() {
      _methods = methods..sort();
      _filteredMethods = _methods;
    });
  }

  void _filterMethods() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredMethods = _methods;
      } else {
        _filteredMethods = _methods.where((m) => m.toLowerCase().contains(query)).toList();
      }
    });
  }

  Future<void> _executeMethod() async {
    if (_selectedMethod == null) {
      return;
    }

    setState(() {
      _isExecuting = true;
      _methodResult = null;
    });

    try {
      final result = await callSidechainMethod(widget.rpc, _selectedMethod!, _paramsController.text);
      if (mounted) {
        setState(() {
          _methodResult = result;
          _isExecuting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _methodResult = 'Error: $e';
          _isExecuting = false;
        });
      }
    }
  }

  void _copyResult() {
    if (_methodResult != null) {
      Clipboard.setData(ClipboardData(text: _methodResult!));
      showSailToast(context, 'Copied to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;

    return _DebugPanel(
      title: 'RPC Methods',
      subtitle: 'Browse and execute available RPC methods',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Methods list
          SizedBox(
            width: 250,
            child: Column(
              children: [
                SailTextField(
                  controller: _searchController,
                  hintText: 'Search methods...',
                  prefixIcon: SailSVG.fromAsset(
                    SailSVGAsset.search,
                    color: theme.colors.textSecondary,
                    width: 16,
                    height: 16,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.backgroundSecondary,
                      borderRadius: context.sailTheme.chrome.radius,
                    ),
                    child: ListView.builder(
                      itemCount: _filteredMethods.length,
                      itemBuilder: (context, index) {
                        final method = _filteredMethods[index];
                        final isSelected = method == _selectedMethod;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() {
                              _selectedMethod = method;
                              _methodResult = null;
                              _paramsController.clear();
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            color: isSelected ? theme.colors.primary.withValues(alpha: 0.1) : null,
                            child: SailText.primary13(
                              method,
                              monospace: true,
                              color: isSelected ? theme.colors.primary : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SailText.secondary12('${_filteredMethods.length} method${_filteredMethods.length == 1 ? '' : 's'}'),
              ],
            ),
          ),
          const SizedBox(width: 16),
          // Method details and execution
          Expanded(
            child: _selectedMethod == null
                ? Center(
                    child: SailText.secondary13(
                      'Select a method to view details',
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary15(_selectedMethod!),
                      const SizedBox(height: 16),
                      SailText.secondary13('Parameters (Optional):'),
                      const SizedBox(height: 8),
                      SailTextField(
                        controller: _paramsController,
                        hintText: 'Enter parameters (JSON or string)',
                        maxLines: 2,
                      ),
                      const SizedBox(height: 16),
                      SailButton(
                        label: _isExecuting ? 'Executing...' : 'Execute',
                        onPressed: _executeMethod,
                        disabled: _isExecuting,
                      ),
                      const SizedBox(height: 16),
                      if (_methodResult != null) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SailText.secondary13('Result:'),
                            SailButton(
                              label: 'Copy',
                              onPressed: () async => _copyResult(),
                              variant: ButtonVariant.secondary,
                              small: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colors.backgroundSecondary,
                              borderRadius: context.sailTheme.chrome.radius,
                            ),
                            child: SingleChildScrollView(
                              child: SelectableText(
                                _methodResult!,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: _methodResult!.startsWith('Error:') ? theme.colors.error : theme.colors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// JSON encoder for formatting results.
class JsonEncoder {
  final String? indent;

  const JsonEncoder.withIndent(this.indent);

  String convert(dynamic object) {
    return _encode(object, 0);
  }

  String _encode(dynamic object, int depth) {
    final indentStr = indent ?? '';
    final currentIndent = indentStr * depth;
    final nextIndent = indentStr * (depth + 1);

    if (object == null) {
      return 'null';
    }
    if (object is bool) {
      return object.toString();
    }
    if (object is num) {
      return object.toString();
    }
    if (object is String) {
      return '"${_escapeString(object)}"';
    }

    if (object is List) {
      if (object.isEmpty) {
        return '[]';
      }
      final items = object.map((e) => '$nextIndent${_encode(e, depth + 1)}').join(',\n');
      return '[\n$items\n$currentIndent]';
    }

    if (object is Map) {
      if (object.isEmpty) {
        return '{}';
      }
      final entries = object.entries.map((e) => '$nextIndent"${e.key}": ${_encode(e.value, depth + 1)}').join(',\n');
      return '{\n$entries\n$currentIndent}';
    }

    return object.toString();
  }

  String _escapeString(String s) {
    return s
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r')
        .replaceAll('\t', '\\t');
  }
}
