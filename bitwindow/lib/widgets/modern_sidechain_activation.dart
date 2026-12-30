import 'dart:async';

import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/pages/sidechain_proposal_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:bitwindow/widgets/modern_sidechains.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Sidechain Activation page: the proposals that wait for votes, and the active sidechains.
class ModernSidechainActivation extends StatefulWidget {
  const ModernSidechainActivation({super.key});

  @override
  State<ModernSidechainActivation> createState() => _ModernSidechainActivationState();
}

typedef _Sort = ({String column, bool ascending});

class _ModernSidechainActivationState extends State<ModernSidechainActivation> {
  static const _proposalColumns = {
    'voteCount': 'Vote',
    'slot': 'SC #',
    'replacement': 'Replacement',
    'title': 'Title',
    'description': 'Description',
    'age': 'Age',
    'height': 'Height',
    'hash': 'Hash',
  };
  static const _activeColumns = {'slot': '#', 'name': 'Name', 'chaintipTxid': 'CTIP TxID'};

  _Sort _proposalSort = (column: 'slot', ascending: true);
  _Sort _activeSort = (column: 'slot', ascending: true);

  _Sort _next(_Sort sort, String column) => (column: column, ascending: column == sort.column ? !sort.ascending : true);

  int Function(T, T) _by<T>(_Sort sort, Comparable<Object> Function(T) value) =>
      (a, b) => sort.ascending ? value(a).compareTo(value(b)) : value(b).compareTo(value(a));

  Widget _sortButton(String key, Map<String, String> columns, _Sort sort, ValueChanged<_Sort> onSort) => Builder(
    builder: (context) => ModernFieldButton(
      key: ValueKey(key),
      icon: SailSVGAsset.menu,
      tooltip: 'Sort',
      onTap: () => openRowMenu(
        context,
        sortMenuItems(
          columns,
          selected: sort.column,
          ascending: sort.ascending,
          onSelected: (column) => setState(() => onSort(_next(sort, column))),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ViewModelBuilder<SidechainActivationManagementViewModel>.reactive(
    viewModelBuilder: SidechainActivationManagementViewModel.new,
    builder: (context, model, _) {
      bool replaces(SidechainProposal proposal) => model.activeSlots.contains(proposal.slot);
      final proposals = [...model.sidechainProposals]
        ..sort(
          _by(
            _proposalSort,
            (proposal) => proposalValue(_proposalSort.column, proposal, replacement: replaces(proposal)),
          ),
        );
      final active = [...model.activeSidechains.nonNulls]
        ..sort(_by(_activeSort, (sidechain) => activeSidechainValue(_activeSort.column, sidechain)));
      return ModernToolPage(
        title: 'Sidechain Activation',
        actions: (context) => [
          ModernRoundButton(
            key: const ValueKey('propose_sidechain'),
            icon: SailSVGAsset.plus,
            tooltip: 'Propose New Sidechain',
            onTap: () => showProposalPanel(context),
          ),
        ],
        children: (context) => [
          ModernCard(
            title: 'Pending Sidechain Proposals',
            trailing: _sortButton(
              'sort_proposals',
              _proposalColumns,
              _proposalSort,
              (sort) => _proposalSort = sort,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (proposals.isEmpty) const ModernEmpty('No pending sidechain proposals'),
                for (final proposal in proposals) _ProposalRow(proposal: proposal, replacement: replaces(proposal)),
              ],
            ),
          ),
          ModernCard(
            title: 'Active Sidechains',
            trailing: _sortButton('sort_active', _activeColumns, _activeSort, (sort) => _activeSort = sort),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (active.isEmpty) const ModernEmpty('No active sidechains'),
                for (final sidechain in active) _ActiveRow(sidechain: sidechain),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _ProposalRow extends StatelessWidget {
  final SidechainProposal proposal;
  final bool replacement;

  const _ProposalRow({required this.proposal, required this.replacement});

  String get _votes {
    final votes = formatWithThousandSpacers(proposal.voteCount);
    final threshold = proposal.activationThreshold;
    return threshold == 0 ? votes : '$votes of ${formatWithThousandSpacers(threshold)}';
  }

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('proposal_${proposal.slot}_${proposal.dataHash}'),
    icon: SailSVGAsset.boxes,
    title: proposal.title,
    subtitle: [
      'Slot ${proposal.slot}',
      if (replacement) 'Replacement',
      '${formatWithThousandSpacers(proposal.proposalAge)} blocks',
    ].join(' · '),
    trailing: ModernAmount(_votes, 'votes', chevron: true),
    onTap: () => ModernColumns.show(
      context,
      id: 'proposal:${proposal.slot}:${proposal.dataHash}',
      (context, close) => ModernPanel(
        key: const ValueKey('proposal_panel'),
        title: proposal.title,
        close: close,
        children: [
          ModernBigValue(_votes, detail: 'votes'),
          ModernValueRow('Slot', '${proposal.slot}'),
          ModernValueRow('Replacement', replacement ? 'Yes' : 'No'),
          ModernValueRow('Age', '${formatWithThousandSpacers(proposal.proposalAge)} blocks'),
          ModernValueRow('Height', formatWithThousandSpacers(proposal.proposalHeight)),
          if (proposal.dataHash.isNotEmpty) ModernCopyRow('Hash', proposal.dataHash),
          if (proposal.description.isNotEmpty) ...[
            const ModernGroupTitle('Description'),
            ModernText(proposal.description, maxLines: 100),
          ],
        ],
      ),
    ),
  );
}

class _ActiveRow extends StatelessWidget {
  final SidechainOverview sidechain;

  const _ActiveRow({required this.sidechain});

  @override
  Widget build(BuildContext context) {
    final info = sidechain.info;
    final txid = info.chaintipTxid;
    return ModernRow(
      key: ValueKey('active_${info.slot}'),
      icon: slotIcon(info.slot),
      title: info.title,
      subtitle: 'Slot ${info.slot} · CTIP ${txid.isEmpty ? 'N/A' : shortId(txid)}',
      trailing: const ModernAmount('Active', '', chevron: true),
      onTap: () => ModernColumns.show(
        context,
        id: 'active:${info.slot}',
        (context, close) => ModernPanel(
          key: const ValueKey('active_panel'),
          title: info.title,
          close: close,
          footer: txid.isEmpty
              ? null
              : ModernButton(
                  'Show Chaintip Transaction',
                  secondary: true,
                  onPressed: () => showLoadTransactionDialog(context, txid: txid),
                ),
          children: [
            ModernValueRow('Slot', '${info.slot}'),
            const ModernValueRow('Active', 'Yes'),
            if (txid.isEmpty) const ModernValueRow('CTIP TxID', 'N/A') else ModernCopyRow('CTIP TxID', txid),
          ],
        ),
      ),
    );
  }
}

/// Opens the form for a new sidechain proposal beside the page.
Future<void> showProposalPanel(BuildContext page) => ModernColumns.show(
  page,
  id: 'propose',
  phonePage: true,
  (context, close) => ModernPanelStack(
    home: (context) => _ProposalPanel(page: page, close: close),
  ),
);

class _ProposalPanel extends StatefulWidget {
  final BuildContext page;
  final Future<void> Function() close;

  const _ProposalPanel({required this.page, required this.close});

  @override
  State<_ProposalPanel> createState() => _ProposalPanelState();
}

class _ProposalPanelState extends State<_ProposalPanel> {
  bool _checked = false;

  Future<void> _submit(SidechainProposalViewModel model) async {
    setState(() => _checked = true);
    if (!model.fieldsValid) {
      return;
    }
    await model.submit((message) {
      if (widget.page.mounted) {
        showSailToast(widget.page, message);
      }
      if (mounted) {
        unawaited(widget.close());
      }
    });
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<SidechainProposalViewModel>.reactive(
    viewModelBuilder: SidechainProposalViewModel.new,
    builder: (context, model, _) {
      Widget field(
        String key,
        String label,
        String hint,
        TextEditingController controller, {
        String? Function(String value)? validate,
        bool number = false,
        int lines = 1,
      }) => ModernField(
        key: ValueKey('proposal_$key'),
        label: label,
        hint: hint,
        controller: controller,
        lines: lines,
        keyboardType: number ? TextInputType.number : null,
        // A field shows its error after the first press of the button, or once it holds a wrong value.
        error: _checked || controller.text.isNotEmpty ? validate?.call(controller.text) : null,
      );
      return ModernPanel(
        key: const ValueKey('propose_panel'),
        title: 'Propose New Sidechain',
        close: widget.close,
        busy: model.isProposing,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (model.hasErrorForKey('proposal'))
              ModernCardError('Failed to propose sidechain: ${model.error('proposal')}'),
            ModernButton('Propose Sidechain', loading: model.isProposing, onPressed: () => _submit(model)),
          ],
        ),
        children: [
          ModernFields(
            children: [
              ModernFieldPair(
                children: [
                  field(
                    'slot',
                    'Slot',
                    '0-255',
                    model.slotController,
                    number: true,
                    validate: model.validateSlot,
                  ),
                  field(
                    'version',
                    'Version',
                    '0',
                    model.versionController,
                    number: true,
                    validate: model.validateVersion,
                  ),
                ],
              ),
              field('title', 'Title', 'Sidechain title', model.titleController, validate: model.validateTitle),
              field('description', 'Description', 'Sidechain description', model.descriptionController, lines: 3),
            ],
          ),
          const ModernGroupTitle('Optional'),
          ModernRow(
            key: const ValueKey('proposal_help'),
            icon: SailSVGAsset.info,
            title: 'Read More',
            onTap: () async => ModernPanelStack.of(context).push(
              (context) => ModernPanel(
                title: 'Optional',
                close: widget.close,
                children: [ModernText(proposalHelp.trim(), size: 14, maxLines: 100)],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ModernFields(
            children: [
              field(
                'tarball',
                'Release Tarball Hash (256 Bits)',
                'Gitian build tarball hash',
                model.tarballHashController,
                validate: (value) => model.validateHash(value, 256),
              ),
              field(
                'commit',
                'Build Commit Hash (160 Bits)',
                'Gitian build commit hash',
                model.commitHashController,
                validate: (value) => model.validateHash(value, 160),
              ),
            ],
          ),
        ],
      );
    },
  );
}
