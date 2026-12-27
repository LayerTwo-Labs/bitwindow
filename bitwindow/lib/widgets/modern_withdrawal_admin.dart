import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/explorer/m4_explorer_page.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/providers/m4_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/widgets/modern_sidechains.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/drivechain/v1/drivechain.pb.dart' as drivechainpb;
import 'package:sidechain_core/gen/m4/v1/m4.pb.dart' as m4pb;

M4Provider get _m4 => GetIt.I.get<M4Provider>();
SidechainProvider get _sidechains => GetIt.I.get<SidechainProvider>();

Listenable get _sources => Listenable.merge([_m4, _sidechains, GetIt.I.get<FormatterProvider>()]);

bool _isPending(drivechainpb.WithdrawalBundle bundle) => bundle.status.toLowerCase() == 'pending';

String get _defaultVote => switch (_m4.votePolicy) {
  m4pb.VotePolicy.VOTE_POLICY_ABSTAIN => 'Abstain',
  m4pb.VotePolicy.VOTE_POLICY_UPVOTE_KNOWN => 'Upvote bundles from this node',
  m4pb.VotePolicy.VOTE_POLICY_UPVOTE_ALL => 'Upvote the first bundle',
  m4pb.VotePolicy.VOTE_POLICY_ALARM => 'Alarm',
  _ => '',
};

/// The Withdrawal Admin page: the vote on the withdrawal bundles of each sidechain, and the votes of the last blocks.
class ModernWithdrawalAdmin extends StatelessWidget {
  /// The sidechain that opens with the page.
  final int? initialSlot;

  const ModernWithdrawalAdmin({super.key, this.initialSlot});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sources,
    builder: (context, _) => ModernToolPage(
      title: 'Withdrawal Admin',
      actions: (context) => [
        ModernRoundButton(
          key: const ValueKey('m4_policy'),
          icon: SailSVGAsset.settings,
          tooltip: 'Default Vote for All Sidechains',
          onTap: () => ModernColumns.show(context, id: 'policy', (context, close) => _PolicyPanel(close: close)),
        ),
      ],
      children: (context) => [
        _Chains(initialSlot: initialSlot),
        ModernCard(
          title: 'Vote History',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_m4.modelError case final error?)
                ModernCardError('Error: $error')
              else if (_m4.isLoading && _m4.history.isEmpty)
                const ModernSkeletonRows(description: 'Loading the votes')
              else if (_m4.history.isEmpty)
                const ModernEmpty('No vote history available'),
              if (_m4.modelError == null)
                for (final entry in _m4.history) _BlockRow(entry: entry),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Chains extends StatefulWidget {
  final int? initialSlot;

  const _Chains({required this.initialSlot});

  @override
  State<_Chains> createState() => _ChainsState();
}

class _ChainsState extends State<_Chains> {
  @override
  void initState() {
    super.initState();
    if (widget.initialSlot case final slot?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _open(slot);
        }
      });
    }
  }

  Future<void> _open(int slot) => ModernColumns.show(
    context,
    id: 'chain:$slot',
    phonePage: true,
    (context, close) => ListenableBuilder(
      listenable: _sources,
      builder: (context, _) => ModernPanelStack(
        home: (context) => _ChainPanel(slot: slot, close: close),
      ),
    ),
  );

  String _pending(int slot) {
    final bundles = _m4.withdrawalBundlesBySidechain[slot];
    if (bundles == null) {
      return 'Slot $slot';
    }
    return switch (bundles.where(_isPending).length) {
      0 => 'No withdrawal bundles pending',
      1 => '1 bundle waits for votes',
      final count => '$count bundles wait for votes',
    };
  }

  String _vote(int slot) => _m4.upvotes[slot] != null
      ? 'Upvoted'
      : switch (_m4.votePolicy) {
          m4pb.VotePolicy.VOTE_POLICY_ABSTAIN => 'Abstain',
          m4pb.VotePolicy.VOTE_POLICY_UPVOTE_KNOWN => 'Upvote Own',
          m4pb.VotePolicy.VOTE_POLICY_UPVOTE_ALL => 'Upvote First',
          m4pb.VotePolicy.VOTE_POLICY_ALARM => 'Alarm',
          _ => '',
        };

  @override
  Widget build(BuildContext context) {
    final chains = moveChains();
    return ModernCard(
      title: 'Active Sidechains',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_sidechains.loaded)
            const ModernSkeletonRows(description: 'Loading the sidechains')
          else if (chains.isEmpty)
            const ModernEmpty('No active sidechains'),
          for (final chain in chains)
            ModernRow(
              key: ValueKey('m4_chain_${chain.slot}'),
              icon: slotIcon(chain.slot),
              title: moveChainLabel(chain),
              subtitle: _pending(chain.slot),
              subtitleLines: 2,
              trailing: ModernAmount(_vote(chain.slot), '', chevron: true),
              onTap: () => _open(chain.slot),
            ),
        ],
      ),
    );
  }
}

/// The default vote. It applies to each sidechain with no upvoted bundle.
class _PolicyPanel extends StatefulWidget {
  final Future<void> Function() close;

  const _PolicyPanel({required this.close});

  @override
  State<_PolicyPanel> createState() => _PolicyPanelState();
}

class _PolicyPanelState extends State<_PolicyPanel> {
  String? _error;

  Future<void> _select(m4pb.VotePolicy policy) async {
    setState(() => _error = null);
    try {
      await _m4.setVotePolicy(policy);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not set the default vote: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _m4,
    builder: (context, _) => ModernPanel(
      title: 'Default Vote',
      close: widget.close,
      children: [
        ModernText(
          'For all sidechains',
          size: 14,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        const SizedBox(height: 8),
        for (final (policy, label) in votePolicies)
          ModernChoiceRow(
            key: ValueKey('policy_${policy.name}'),
            icon: switch (policy) {
              m4pb.VotePolicy.VOTE_POLICY_UPVOTE_KNOWN => SailSVGAsset.check,
              m4pb.VotePolicy.VOTE_POLICY_UPVOTE_ALL => SailSVGAsset.arrowUp,
              m4pb.VotePolicy.VOTE_POLICY_ALARM => SailSVGAsset.triangleAlert,
              _ => SailSVGAsset.minus,
            },
            title: label,
            selected: _m4.votePolicy == policy,
            onTap: () => _select(policy),
          ),
        if (_error case final error?) ModernCardError(error),
      ],
    ),
  );
}

/// The bundles of one sidechain, and the votes for them in the last blocks. One bundle shows with its vote at once.
class _ChainPanel extends StatelessWidget {
  final int slot;
  final Future<void> Function() close;

  const _ChainPanel({required this.slot, required this.close});

  @override
  Widget build(BuildContext context) {
    final bundles = [..._m4.getWithdrawalBundles(slot)]..sort((a, b) => b.blockHeight.compareTo(a.blockHeight));
    final hasData = _m4.withdrawalBundlesBySidechain.isNotEmpty || _m4.history.isNotEmpty;
    final loading = _m4.isLoading && !hasData;
    return ModernPanel(
      key: const ValueKey('m4_chain_panel'),
      title: slotLabel(slot),
      close: close,
      children: [
        if (loading)
          const ModernSkeletonRows(description: 'Loading the withdrawal bundles')
        else if (_m4.modelError case final error?)
          ModernCardError('Error: $error')
        else ...[
          if (bundles.isEmpty)
            const ModernEmpty('No withdrawal bundles pending')
          else if (bundles.length == 1)
            _Bundle(slot: slot, bundle: bundles.single)
          else ...[
            const ModernGroupTitle('Pending Withdrawals'),
            for (final bundle in bundles) _BundleRow(slot: slot, bundle: bundle, close: close),
          ],
          const ModernGroupTitle('Vote History'),
          if (_m4.history.isEmpty) const ModernEmpty('No vote history available'),
          for (final entry in _m4.history) _ChainVoteRow(entry: entry, slot: slot),
        ],
      ],
    );
  }
}

String _statusLabel(drivechainpb.WithdrawalBundle bundle) => switch (bundle.status.toLowerCase()) {
  'pending' => 'Pending',
  'succeeded' => 'Succeeded',
  'failed' => 'Failed',
  _ => bundle.status,
};

String? _amount(drivechainpb.WithdrawalBundle bundle) {
  final payout = bundle.transactionHex.isEmpty ? null : payoutOf(bundle.transactionHex);
  return payout == null ? null : GetIt.I.get<FormatterProvider>().formatSats(payout.totalSats);
}

class _BundleRow extends StatelessWidget {
  final int slot;
  final drivechainpb.WithdrawalBundle bundle;
  final Future<void> Function() close;

  const _BundleRow({required this.slot, required this.bundle, required this.close});

  @override
  Widget build(BuildContext context) {
    final failed = bundle.status.toLowerCase() == 'failed';
    return ModernRow(
      key: ValueKey('m4_bundle_${bundle.m6id}'),
      icon: _isPending(bundle) ? SailSVGAsset.clock : (failed ? SailSVGAsset.x : SailSVGAsset.check),
      accent: _isPending(bundle),
      title: _amount(bundle) ?? 'Bundle ${shortId(txidOrder(bundle.m6id))}',
      subtitle: _isPending(bundle)
          ? '${formatWithThousandSpacers(bundle.blocksLeft)} blocks left'
          : 'Block ${formatWithThousandSpacers(bundle.blockHeight)}',
      trailing: ModernAmount(
        _m4.upvotes[slot] == bundle.m6id ? 'Upvoted' : _statusLabel(bundle),
        '',
        chevron: true,
      ),
      onTap: () async => ModernPanelStack.of(context).push(
        (context) => ModernPanel(
          title: slotLabel(slot),
          close: close,
          children: [
            _Bundle(
              slot: slot,
              bundle: _m4.getWithdrawalBundles(slot).firstWhere((b) => b.m6id == bundle.m6id, orElse: () => bundle),
            ),
          ],
        ),
      ),
    );
  }
}

/// One bundle with the vote for it.
class _Bundle extends StatefulWidget {
  final int slot;
  final drivechainpb.WithdrawalBundle bundle;

  const _Bundle({required this.slot, required this.bundle});

  @override
  State<_Bundle> createState() => _BundleState();
}

class _BundleState extends State<_Bundle> {
  String? _error;

  Future<void> _vote(String? m6id) async {
    setState(() => _error = null);
    try {
      await _m4.setBundleUpvote(sidechainSlot: widget.slot, m6id: m6id);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not set the upvote: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bundle = widget.bundle;
    final hash = txidOrder(bundle.m6id);
    final amount = _amount(bundle);
    final pending = _isPending(bundle);
    final upvote = _m4.upvotes[widget.slot];
    final history = withdrawalHistoryFor(widget.slot);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernBigValue(amount ?? _statusLabel(bundle)),
        ModernValueRow('Bundle', shortId(hash), onTap: () => copyValue(context, 'M6 Bundle Hash', hash)),
        if (amount != null) ModernValueRow('Status', _statusLabel(bundle)),
        if (pending) ...[
          ListenableBuilder(
            listenable: history,
            builder: (context, _) => switch (knownVotes(history, bundle.m6id)) {
              final votes? => ModernValueRow(
                'Votes',
                '${formatWithThousandSpacers(votes)} of ${formatWithThousandSpacers(history.voteThreshold)}',
              ),
              null => const SizedBox.shrink(),
            },
          ),
          ModernValueRow(
            'Age',
            '${formatWithThousandSpacers(bundle.age)} of ${formatWithThousandSpacers(bundle.maxAge)} blocks',
          ),
          ModernValueRow('Blocks Left', formatWithThousandSpacers(bundle.blocksLeft)),
          const ModernGroupTitle('Your Vote'),
          ModernChoiceRow(
            key: const ValueKey('m4_upvote'),
            icon: SailSVGAsset.arrowUp,
            title: 'Upvote',
            selected: upvote == bundle.m6id,
            onTap: () => _vote(bundle.m6id),
          ),
          ModernChoiceRow(
            key: const ValueKey('m4_default_vote'),
            icon: SailSVGAsset.ellipsis,
            title: 'Default Vote',
            subtitle: _defaultVote,
            selected: upvote == null,
            onTap: () async => upvote == null ? null : _vote(null),
          ),
          if (_error case final error?) ModernCardError(error),
        ] else
          ModernValueRow('Block', formatWithThousandSpacers(bundle.blockHeight)),
      ],
    );
  }
}

/// A block with its votes for all sidechains.
class _BlockRow extends StatelessWidget {
  final m4pb.M4HistoryEntry entry;

  const _BlockRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final votes = entry.votes;
    final title = 'Block ${formatWithThousandSpacers(entry.blockHeight)}';
    final vote = votes.length == 1 ? votes.single : null;
    return ModernRow(
      key: ValueKey('m4_block_${entry.blockHeight}'),
      icon: SailSVGAsset.layers,
      title: title,
      subtitle: vote != null
          ? [slotLabel(vote.sidechainSlot), if (vote.hasBundleHash()) shortId(vote.bundleHash)].join(' · ')
          : votes.isEmpty
          ? 'No withdrawal votes recorded'
          : votes.map((vote) => slotLabel(vote.sidechainSlot)).toSet().join(', '),
      trailing: votes.isEmpty
          ? null
          : ModernAmount(vote == null ? '${votes.length} votes' : voteLook(vote).$1, '', chevron: true),
      onTap: () => ModernColumns.show(
        context,
        id: 'block:${entry.blockHeight}',
        (context, close) => ModernPanel(
          title: title,
          close: close,
          children: [
            if (votes.isEmpty) const ModernEmpty('No withdrawal votes recorded in this block'),
            for (final vote in votes) _VoteRow(vote: vote, title: slotLabel(vote.sidechainSlot)),
          ],
        ),
      ),
    );
  }
}

/// The vote of one block for one sidechain.
class _ChainVoteRow extends StatelessWidget {
  final m4pb.M4HistoryEntry entry;
  final int slot;

  const _ChainVoteRow({required this.entry, required this.slot});

  @override
  Widget build(BuildContext context) {
    final votes = entry.votes.where((vote) => vote.sidechainSlot == slot);
    final title = 'Block ${formatWithThousandSpacers(entry.blockHeight)}';
    if (votes.isEmpty) {
      return ModernFactRow(icon: SailSVGAsset.layers, title: title, subtitle: 'No votes for this sidechain');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final vote in votes) _VoteRow(vote: vote, title: title)],
    );
  }
}

/// One vote. A tap copies its bundle hash.
class _VoteRow extends StatelessWidget {
  final m4pb.M4Vote vote;
  final String title;

  const _VoteRow({required this.vote, required this.title});

  @override
  Widget build(BuildContext context) {
    final (label, icon) = voteLook(vote);
    final color = icon == SailSVGAsset.triangleAlert ? SailTheme.of(context).colors.error : null;
    if (!vote.hasBundleHash()) {
      return ModernFactRow(icon: icon, title: title, subtitle: label);
    }
    return ModernRow(
      icon: icon,
      iconColor: color,
      title: title,
      subtitle: 'Bundle ${shortId(vote.bundleHash)}',
      trailing: ModernText(label, color: color),
      onTap: () => copyValue(context, 'Bundle hash', vote.bundleHash),
    );
  }
}
