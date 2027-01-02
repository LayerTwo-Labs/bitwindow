import 'package:auto_route/auto_route.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// What happened on BitNames, newest first.
@RoutePage()
class ActivityTabPage extends StatelessWidget {
  const ActivityTabPage({super.key});

  @override
  Widget build(BuildContext context) {
    final chain = GetIt.I.get<BitNamesChain>();
    final provider = GetIt.I.get<BitnamesProvider>();
    return QtPage(
      child: ListenableBuilder(
        listenable: Listenable.merge([chain, provider]),
        builder: (context, _) {
          final events = chain.events;
          final tip = chain.tip;
          return SailCard(
            title: 'Activity',
            subtitle: tip == null || chain.scanned >= tip + 1
                ? 'Everything that happened on BitNames.'
                : 'Reading blocks: ${chain.scanned} of ${tip + 1}...',
            error: chain.error,
            child: SailTable(
              getRowId: (i) => '$i',
              selectableRows: false,
              headerBuilder: (_) => const [
                SailTableHeaderCell(name: 'When'),
                SailTableHeaderCell(name: 'Block'),
                SailTableHeaderCell(name: 'What happened'),
              ],
              rowBuilder: (context, row, _) {
                final e = events[row];
                return [
                  SailTableCell(value: e.time == null ? '-' : _when(e.time!)),
                  SailTableCell(value: '${e.height}'),
                  SailTableCell(value: _describe(e, provider)),
                ];
              },
              rowCount: events.length,
              emptyPlaceholder: 'Nothing has happened yet',
            ),
          );
        },
      ),
    );
  }
}

String _when(DateTime t) =>
    '${t.month}/${t.day}/${t.year} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _describe(BitNameEvent e, BitnamesProvider provider) {
  String who(String hash) {
    final mine = provider.ownedHashes.contains(hash) ? ' (you)' : '';
    return '${provider.label(hash)}$mine';
  }

  switch (e.kind) {
    case BitNameEventKind.reserved:
      return 'Someone reserved a secret name';
    case BitNameEventKind.registered:
      final seq = provider.byHash(e.nameHash!)?.details.seqId;
      return '${who(e.nameHash!)} joined${seq == null ? '' : ', phone $seq'}';
    case BitNameEventKind.updated:
      final id = e.nameId;
      if (id == null) return 'Someone changed their name\'s data';
      final entry = provider.find(id);
      return '${entry == null ? id : who(entry.hash)}: ${e.change}';
    case BitNameEventKind.paymail:
      final hash = e.address == null ? null : provider.nameAt(e.address!);
      return hash == null
          ? 'A note with ${e.sats} sats went to ${e.address}'
          : 'PayMail for ${who(hash)}: ${e.sats} sats';
  }
}
