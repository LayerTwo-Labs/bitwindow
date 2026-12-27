import 'dart:async';

import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the graffiti page over the page of [context].
Future<void> showGraffitiPage(BuildContext context) => pushModernTool(context, const GraffitiPage());

const _sorts = {'time': 'Time', 'height': 'Height', 'fee': 'Fee', 'txid': 'TXID', 'message': 'Message'};

/// The texts that people wrote on the chain, with a search and a date filter.
class GraffitiPage extends StatelessWidget {
  const GraffitiPage({super.key});

  Future<void> _pickFrom(BuildContext context, GraffitiExplorerViewModel model) async {
    final last = model.toDate ?? DateTime.now();
    final date = await showSailDatePicker(
      context: context,
      initialDate: model.fromDate ?? last,
      firstDate: DateTime(2009),
      lastDate: last,
    );
    if (date != null) {
      model.setFromDate(date);
    }
  }

  Future<void> _pickTo(BuildContext context, GraffitiExplorerViewModel model) async {
    final date = await showSailDatePicker(
      context: context,
      initialDate: model.toDate ?? DateTime.now(),
      firstDate: model.fromDate ?? DateTime(2009),
      lastDate: DateTime.now(),
    );
    if (date != null) {
      model.setToDate(date);
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<GraffitiExplorerViewModel>.reactive(
    viewModelBuilder: GraffitiExplorerViewModel.new,
    builder: (context, model, _) => ModernToolPage(
      title: 'Graffiti',
      search: ModernSearch(model.searchController, 'Search by message or txid...'),
      menuItems: (context) => [
        SailMenuItem(
          onSelected: () => unawaited(_pickFrom(context, model)),
          child: SailText.primary12('From Date'),
        ),
        SailMenuItem(
          onSelected: () => unawaited(_pickTo(context, model)),
          child: SailText.primary12('To Date'),
        ),
        ...sortMenuItems(
          _sorts,
          selected: model.sortColumn,
          ascending: model.sortAscending,
          onSelected: model.onSort,
        ),
      ],
      pills: [
        if (model.fromDate case final date?)
          ModernFilterPill('From ${formatDay(date)}', onClear: () => model.setFromDate(null)),
        if (model.toDate case final date?)
          ModernFilterPill('To ${formatDay(date)}', onClear: () => model.setToDate(null)),
      ],
      actions: (context) => [
        ModernRoundButton(
          icon: SailSVGAsset.plus,
          tooltip: 'New Graffiti',
          onTap: () => ModernColumns.show(
            context,
            id: 'new_graffiti',
            ofWallet: true,
            (_, close) => NewGraffitiPanel(close: close),
          ),
        ),
      ],
      children: (_) => [
        ModernListSliver(
          title: 'Graffiti',
          error: model.readError,
          loadingText: model.loading ? 'Reading the graffiti..' : null,
          emptyText: 'No graffiti found',
          itemCount: model.entries.length,
          itemBuilder: (_, i) => _GraffitiRow(entry: model.entries[i]),
        ),
      ],
    ),
  );
}

/// The newest graffiti, for the home page.
class GraffitiCard extends StatelessWidget {
  static const _rows = 5;

  const GraffitiCard({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<GraffitiExplorerViewModel>.reactive(
    viewModelBuilder: GraffitiExplorerViewModel.new,
    builder: (context, model, _) => ModernCard(
      title: 'Graffiti',
      trailing: ModernLink.seeAll(onTap: () => showGraffitiPage(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.readError case final error?) ModernCardError(error),
          if (model.loading)
            const ModernSkeletonRows(description: 'Reading the graffiti..')
          else if (model.entries.isEmpty)
            const ModernEmpty('No graffiti found'),
          for (final entry in model.entries.take(_rows)) _GraffitiRow(entry: entry),
        ],
      ),
    ),
  );
}

class _GraffitiRow extends StatelessWidget {
  final OPReturn entry;

  const _GraffitiRow({required this.entry});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('graffiti_${entry.id}'),
    icon: SailSVGAsset.iconPen,
    accent: entry.height == 0,
    title: entry.message.replaceAll('\n', ' '),
    subtitle: entry.height == 0 ? 'In mempool' : 'Block ${formatWithThousandSpacers(entry.height)}',
    trailing: ModernAmount(
      shortTime(entry.createTime.toDateTime()),
      '',
      chevron: true,
    ),
    onTap: () => ModernColumns.show(
      context,
      id: 'graffiti_${entry.id}',
      (_, close) => ModernPanelStack(
        home: (_) => _GraffitiPanel(entry: entry, close: close),
      ),
    ),
  );
}

class _GraffitiPanel extends StatelessWidget {
  final OPReturn entry;
  final Future<void> Function() close;

  const _GraffitiPanel({required this.entry, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Graffiti',
    close: close,
    footer: ModernButton(
      'New Graffiti',
      onPressed: () async => ModernPanelStack.of(context).push((_) => NewGraffitiPanel(close: close)),
    ),
    children: [
      ModernText(entry.message, size: 22, maxLines: 1000),
      const SizedBox(height: 8),
      ModernSumRow('Date', formatTime(entry.createTime.toDateTime())),
      ModernSumRow('Block', entry.height == 0 ? 'In mempool' : formatWithThousandSpacers(entry.height)),
      if (entry.feeSats != 0) ModernSumRow('Fee', GetIt.I.get<FormatterProvider>().formatSats(entry.feeSats.toInt())),
      ModernSumRow(
        'Transaction',
        shortId(entry.txid),
        chevron: false,
        onTap: () => copyValue(context, 'Transaction ID', entry.txid),
      ),
      const ModernGroupTitle('Other Actions'),
      ModernRow(
        icon: SailSVGAsset.copy,
        title: 'Copy Message',
        onTap: () => copyValue(context, 'Message', entry.message),
      ),
      ModernRow(
        icon: SailSVGAsset.arrowRightLeft,
        title: 'Show Transaction',
        onTap: () => showLoadTransactionDialog(context, txid: entry.txid),
      ),
    ],
  );
}

/// Writes a text and broadcasts it to the chain.
class NewGraffitiPanel extends StatelessWidget {
  final Future<void> Function() close;

  const NewGraffitiPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<NewGraffitiViewModel>.reactive(
    viewModelBuilder: NewGraffitiViewModel.new,
    builder: (context, model, _) => ModernPanel(
      title: 'New Graffiti',
      close: close,
      locked: model.isBusy,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.graffitiError case final error?) ModernFormError(error),
          ModernButton(
            'Broadcast',
            loading: model.isBusy,
            onPressed: model.messageController.text.isEmpty ? null : () => model.createGraffiti(context),
          ),
        ],
      ),
      children: [
        ModernField(
          key: const ValueKey('graffiti_message'),
          controller: model.messageController,
          onChanged: model.onMessageEdited,
          label: 'Message',
          hint: 'Enter a message',
          lines: 4,
        ),
        if (model.graffitiResult case final link?)
          Semantics(
            liveRegion: true,
            child: ModernFactRow(
              icon: SailSVGAsset.check,
              title: NewGraffitiViewModel.broadcastTitle,
              trailing: ModernLink(link.text, onTap: () => openUrl(Uri.parse(link.url))),
            ),
          )
        else
          const ModernNote('Write whatever you want and broadcast it to the blockchain'),
      ],
    ),
  );
}
