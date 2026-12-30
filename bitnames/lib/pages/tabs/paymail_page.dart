import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/utils/bitnames_letter.dart';
import 'package:bitnames/utils/paymail.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// One paymail paid to a name of this wallet.
class Paymail {
  final String outpoint;
  final String address;
  final int sats;
  final int height;
  final DateTime? time;
  final String memoHex;
  OpenedLetter? opened;

  Paymail({
    required this.outpoint,
    required this.address,
    required this.sats,
    required this.height,
    required this.time,
    required this.memoHex,
  });
}

@RoutePage()
class PaymailTabPage extends StatefulWidget {
  const PaymailTabPage({super.key});

  @override
  State<PaymailTabPage> createState() => _PaymailTabPageState();
}

class _PaymailTabPageState extends State<PaymailTabPage> {
  final provider = GetIt.I.get<BitnamesProvider>();
  final chain = GetIt.I.get<BitNamesChain>();
  final rpc = GetIt.I.get<BitnamesRPC>();
  final Map<String, OpenedLetter> _read = {};
  List<Paymail> inbox = [];
  String? selected;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    provider.addListener(_load);
    chain.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    provider.removeListener(_load);
    chain.removeListener(_load);
    super.dispose();
  }

  /// Memo outputs paid to an address holding one of your names, worth at least its fee, as the node defines paymail.
  Future<void> _load() async {
    final fees = <String, int>{
      for (final e in provider.myEntries)
        if (provider.owners[e.hash] != null && e.details.paymailFeeSats != null)
          provider.owners[e.hash]!: e.details.paymailFeeSats!,
    };
    final list = <Paymail>[
      for (final e in chain.events)
        if (e.kind == BitNameEventKind.paymail && fees[e.address] != null && (e.sats ?? 0) >= fees[e.address]!)
          Paymail(
            outpoint: '${e.height}:${e.address}:${e.memo.hashCode}',
            address: e.address!,
            sats: e.sats!,
            height: e.height,
            time: e.time,
            memoHex: e.memo!,
          ),
    ];
    try {
      for (final p in list) {
        p.opened = _read[p.outpoint] ??= await readPaymail(
          rpc: rpc,
          memoHex: p.memoHex,
          mine: provider.myKeys,
          keyOf: provider.keyOf,
        );
      }
      error = null;
    } catch (e) {
      error = 'Could not read your PayMail: $e';
    }
    if (!mounted) return;
    setState(() {
      inbox = list;
      loading = !provider.initialized;
    });
  }

  String _to(Paymail p) {
    final hash = provider.nameAt(p.address);
    return hash == null ? p.address : provider.label(hash);
  }

  String _from(Paymail p) {
    final o = p.opened;
    if (o?.signer == null) return 'Anonymous';
    return o!.signatureValid ? '${o.signer} ✓' : '${o.signer} (bad signature)';
  }

  @override
  Widget build(BuildContext context) {
    final message = inbox.where((p) => p.outpoint == selected).firstOrNull;
    return QtPage(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SailCard(
              title: 'My PayMail',
              subtitle: 'Messages strangers paid your fee to send you.',
              error: error,
              child: SailSkeletonizer(
                description: 'Reading your PayMail...',
                enabled: loading,
                child: SailTable(
                  getRowId: (i) => inbox[i].outpoint,
                  selectedRowId: selected,
                  onSelectedRow: (id) => setState(() => selected = id),
                  headerBuilder: (_) => const [
                    SailTableHeaderCell(name: 'When'),
                    SailTableHeaderCell(name: 'To'),
                    SailTableHeaderCell(name: 'From'),
                    SailTableHeaderCell(name: 'Paid', alignment: Alignment.centerRight),
                    SailTableHeaderCell(name: 'Message'),
                  ],
                  rowBuilder: (context, row, _) {
                    final p = inbox[row];
                    final text = p.opened?.text.replaceAll('\n', ' ') ?? '';
                    return [
                      SailTableCell(value: shortDate(p.time)),
                      SailTableCell(value: _to(p)),
                      SailTableCell(value: _from(p)),
                      SailTableCell(
                        value: '${p.sats} sats',
                        alignment: Alignment.centerRight,
                      ),
                      SailTableCell(value: text.length > 80 ? '${text.substring(0, 80)}…' : text),
                    ];
                  },
                  rowCount: inbox.length,
                  emptyPlaceholder: 'No PayMail yet',
                ),
              ),
            ),
          ),
          const SizedBox(width: SailStyleValues.padding12),
          SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: SailColumn(
                spacing: SailStyleValues.padding12,
                children: [
                  if (message != null)
                    SailCard(
                      title: 'From ${_from(message)}',
                      subtitle: 'To ${_to(message)} · paid ${message.sats} sats',
                      child: SailText.primary13(message.opened?.text ?? '', overflow: TextOverflow.visible),
                    ),
                  const _IntakeFees(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What each of your names charges a stranger to reach you.
class _IntakeFees extends StatelessWidget {
  const _IntakeFees();

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BitnamesProvider>();
    final mine = provider.myEntries;
    return SailCard(
      title: 'Your intake fee',
      subtitle: 'A stranger pays this to put a message in your inbox. You set it when you register a name.',
      child: SailDetailGroup(
        children: [
          if (mine.isEmpty)
            const SailStackedDetail(label: 'No names', value: 'Register a name in My Names to get an inbox.'),
          for (final e in mine)
            SailStackedDetail(
              label: e.plaintextName ?? provider.label(e.hash),
              value: e.details.paymailFeeSats == null ? 'No inbox' : '${e.details.paymailFeeSats} sats',
            ),
        ],
      ),
    );
  }
}
