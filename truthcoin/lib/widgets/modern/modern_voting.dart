import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/pages/voting_dashboard_page.dart';
import 'package:truthcoin/widgets/modern/modern_simulator.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/send_votecoin_card.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// Opens the ballot beside the page, with the answer to [decisionId] on top of it.
Future<void> showBallotPanel(BuildContext context, VotingDashboardViewModel model, {String? decisionId}) =>
    ModernColumns.show(
      context,
      ofWallet: true,
      phonePage: true,
      (context, close) => ModernPanelStack(
        home: (context) => _BallotPanel(model: model, close: close),
        first: decisionId == null ? null : (context) => _AnswerPanel(model: model, first: decisionId),
      ),
    );

/// The Voting page: the decisions of the period, the past ones, and the ballot beside them.
class VotingView extends StatefulWidget {
  final VotingDashboardViewModel model;

  const VotingView({super.key, required this.model});

  @override
  State<VotingView> createState() => _VotingViewState();
}

class _VotingViewState extends State<VotingView> {
  bool _opened = false;
  bool _simulator = false;

  VotingDashboardViewModel get _model => widget.model;

  void _openOnce(BuildContext context) {
    if (_opened) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && roomForPanel(context)) unawaited(showBallotPanel(context, _model));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_simulator) {
      return QtPage(child: SimulatorView(onBack: () async => setState(() => _simulator = false)));
    }
    return QtPage(
      child: ModernToolPage(
        title: 'Voting',
        actions: (context) => [
          ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: _model.loadData),
        ],
        children: (context) {
          if (_model.isLoading && _model.currentPeriod == null) {
            return const [ModernCard(child: ModernSkeletonRows(description: 'Voting data loads'))];
          }
          _openOnce(context);
          return [
            if (_model.revealPeriod != null) _RevealRow(model: _model),
            _decisions(context, _model),
            _past(context, _model),
            _ownDecisions(context, _model),
            ModernCard(
              title: 'Other Actions',
              child: Column(
                children: [
                  ModernRow(
                    key: const ValueKey('voting_send'),
                    icon: SailSVGAsset.arrowUp,
                    title: 'Send Votecoin',
                    onTap: () => _showSendPanel(context, _model),
                  ),
                  ModernRow(
                    key: const ValueKey('voting_simulator'),
                    icon: SailSVGAsset.scale,
                    title: 'Vote Simulator',
                    onTap: () async => setState(() => _simulator = true),
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );
  }
}

/// The ballot of the closed period, which counts only after its reveal.
class _RevealRow extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _RevealRow({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    child: ModernRow(
      key: const ValueKey('voting_reveal'),
      icon: model.revealed ? SailSVGAsset.check : SailSVGAsset.eye,
      accent: model.canReveal,
      title: model.revealTitle,
      subtitle: 'Period ${model.revealPeriod!.periodId}',
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'reveal',
        toggle: false,
        (context, close) => _RevealPanel(model: model, close: close),
      ),
    ),
  );
}

class _RevealPanel extends StatelessWidget {
  final VotingDashboardViewModel model;
  final Future<void> Function() close;

  const _RevealPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => ModernPanel(
      key: const ValueKey('reveal_panel'),
      title: model.revealTitle,
      close: close,
      footer: model.revealed || model.revealPeriod == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (model.revealError case final error?) ModernFormError(error),
                if (model.canReveal) ...[
                  ModernNote('${model.revealWindow} An unrevealed ballot is lost.'),
                  const SizedBox(height: 8),
                ],
                ModernButton(
                  'Reveal Ballot',
                  loading: model.isRevealing,
                  onPressed: model.canReveal ? () => model.reveal(context) : null,
                ),
              ],
            ),
      children: [
        ModernText(
          model.revealPeriod == null ? 'The reveal window is closed.' : model.revealText,
          maxLines: 8,
        ),
      ],
    ),
  );
}

/// The decisions of the open period. A tap answers one.
ModernListSliver _decisions(BuildContext context, VotingDashboardViewModel model) {
  final period = model.currentPeriod;
  final decisions = period?.decisions ?? const <DecisionSummary>[];
  return ModernListSliver(
    title: period == null ? 'Decisions' : 'Decisions in Period ${period.periodId}',
    trailing: decisions.isEmpty || model.sealed
        ? null
        : ModernText(
            '${model.pendingVotesCount} of ${decisions.length} answered',
            size: 14,
            color: SailTheme.of(context).colors.textSecondary,
          ),
    top: decisions.isNotEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ModernText(model.nothingToAnswer, maxLines: 4),
              const ModernGreyText(votingHelp),
            ],
          ),
    error: _errors([model.votingError, model.saveError]),
    emptyText: '',
    itemCount: (decisions.isEmpty ? model.upcoming.length : decisions.length) + 1,
    itemBuilder: (context, i) {
      if (decisions.isEmpty && i < model.upcoming.length) {
        final decision = model.upcoming[i];
        return ModernValueRow(decision.question, answerKind(decision));
      }
      if (decisions.isNotEmpty && i < decisions.length) {
        return _DecisionRow(model: model, decision: decisions[i]);
      }
      return ModernRow(
        key: const ValueKey('voting_ballot'),
        icon: SailSVGAsset.fileText,
        title: 'Your Ballot',
        subtitle: [?model.closesIn, if (model.slotStatus?.isTestingMode == true) 'Test node'].join(' · '),
        onTap: () => showBallotPanel(context, model),
      );
    },
  );
}

String? _errors(List<String?> errors) {
  final text = errors.nonNulls.join('\n');
  return text.isEmpty ? null : text;
}

/// The words of the answer to [decision], or null while it has none.
String? _answerOf(VotingDashboardViewModel model, DecisionSummary decision) => !model.hasAnswer(decision.slotIdHex)
    ? null
    : switch (model.getPendingVote(decision.slotIdHex)) {
        null => 'Inconclusive',
        final value => voteLabel(decision, value),
      };

class _DecisionRow extends StatelessWidget {
  final VotingDashboardViewModel model;
  final DecisionSummary decision;

  const _DecisionRow({required this.model, required this.decision});

  @override
  Widget build(BuildContext context) {
    final answer = _answerOf(model, decision);
    final waits = answer == null && !model.sealed;
    return ModernRow(
      key: ValueKey('decision_${decision.slotIdHex}'),
      icon: waits ? SailSVGAsset.badgeCheck : SailSVGAsset.check,
      accent: waits,
      title: decision.question,
      titleLines: 3,
      subtitle: model.sealed
          ? 'Ballot sealed'
          : waits
          ? 'Waits for your answer'
          : 'Your answer: $answer',
      onTap: () => showBallotPanel(context, model, decisionId: model.sealed ? null : decision.slotIdHex),
    );
  }
}

String _pastSummary(List<YourVote> votes) {
  final resolved = votes.where((vote) => vote.isResolved);
  final agreed = resolved.where((vote) => vote.yourVote == vote.consensus).length;
  return [
    plural(votes.length, 'answer'),
    resolved.isEmpty ? 'not resolved yet' : '$agreed ${agreed == 1 ? 'agrees' : 'agree'} with the consensus',
  ].join(' · ');
}

/// The revealed answers, one row for each period.
ModernListSliver _past(BuildContext context, VotingDashboardViewModel model) {
  final periods = <int, List<YourVote>>{};
  for (final vote in model.yourVotes) {
    periods.putIfAbsent(vote.periodId, () => []).add(vote);
  }
  final ids = periods.keys.toList()..sort((a, b) => b.compareTo(a));
  return ModernListSliver(
    title: 'Past Decisions',
    error: model.votesError,
    emptyText: model.votesError == null ? 'You sent no vote yet' : '',
    itemCount: ids.length,
    itemBuilder: (context, i) => ModernRow(
      key: ValueKey('past_${ids[i]}'),
      icon: SailSVGAsset.badgeCheck,
      title: 'Period ${ids[i]}',
      subtitle: _pastSummary(periods[ids[i]]!),
      onTap: () => ModernColumns.show(
        context,
        id: 'past_${ids[i]}',
        toggle: false,
        (context, close) => ModernPanel(
          key: const ValueKey('past_panel'),
          title: 'Period ${ids[i]}',
          close: close,
          children: [
            const ModernGreyText('Answers that you revealed, with the consensus after resolution.'),
            for (final vote in periods[ids[i]]!) ...[
              const SizedBox(height: 12),
              ModernText(vote.question, bold: true, maxLines: 4),
              ModernValueRow('Your Vote', vote.yourVote),
              ModernValueRow('Consensus', vote.consensus),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The decisions that the wallet claimed.
ModernListSliver _ownDecisions(BuildContext context, VotingDashboardViewModel model) {
  final slots = model.yourDecisions;
  return ModernListSliver(
    title: 'Your Decisions',
    error: model.decisionsError,
    emptyText: model.decisionsError == null ? 'You claimed no decision yet' : '',
    itemCount: slots.length,
    itemBuilder: (context, i) => ModernFactRow(
      icon: SailSVGAsset.fileText,
      title: model.slotLabel(slots[i]),
      subtitle: 'Voted in period ${slots[i].periodIndex + 1} · ${slots[i].state.displayName}',
    ),
  );
}

/// Who votes, how far the answers are, and the button that seals the ballot.
class _BallotPanel extends StatelessWidget {
  final VotingDashboardViewModel model;
  final Future<void> Function() close;

  const _BallotPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final voter = model.currentVoter;
      final period = model.currentPeriod;
      final address = model.voterAddress;
      final left = model.decisionCount - model.pendingVotesCount;
      return ModernPanel(
        key: const ValueKey('ballot_panel'),
        title: 'Your Ballot',
        close: close,
        locked: model.isSubmitting,
        menuItems: address == null
            ? null
            : () => [
                menuItem('Copy Voter Address', () => unawaited(copyValue(context, 'Voter Address', address))),
              ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (voter != null && !voter.isRegistered) const ModernFormError(noVoteWeight),
            if (model.sealed) ...[
              ModernNote(model.sealedText),
            ] else ...[
              ModernNote(
                left > 0 || model.decisionCount == 0
                    ? model.ballotNote
                    : '${model.ballotNote} An unrevealed ballot is lost.',
              ),
              ModernButton(
                'Submit Ballot',
                loading: model.isSubmitting,
                onPressed: model.canSubmit ? () => model.submitBallot(context) : null,
              ),
              ModernButton(
                'Rest Inconclusive',
                secondary: true,
                onPressed: left > 0 && model.pendingVotesCount > 0 ? () async => model.fillInconclusive() : null,
              ),
            ],
          ],
        ),
        children: [
          _VoterRow(model: model),
          if (model.voterAddressError case final error?) ModernCardError(error),
          if (model.votersError case final error?) ModernCardError(error),
          ModernValueRow('Reputation', voter?.reputationDisplay ?? '0%'),
          if (period != null) ModernValueRow('Period', '${period.periodId} · ${period.status}'),
          ModernValueRow(
            'Turnout',
            period == null
                ? 'no period data'
                : '${period.stats.participationPercent} · '
                      '${period.stats.activeVoters} of ${period.stats.totalVoters} voters',
          ),
          ModernValueRow(
            'Answers Counted',
            '${voter?.totalVotes ?? 0} in ${plural(voter?.periodsActive ?? 0, 'period')}',
          ),
          ModernValueRow(
            'Answered',
            model.sealed ? 'Ballot sealed' : '${model.pendingVotesCount} of ${model.decisionCount}',
          ),
          ModernSwitchRow(
            key: const ValueKey('auto_reveal'),
            icon: SailSVGAsset.eye,
            title: 'Auto Reveal',
            subtitle: 'Reveals the ballot when the period closes',
            subtitleLines: 2,
            value: model.autoReveal ?? false,
            onChanged: (value) => unawaited(model.setAutoReveal(value)),
          ),
          if (model.autoRevealReadError case final error?) ModernCardError(error),
          if (model.autoRevealError case final error?) ModernCardError(error),
        ],
      );
    },
  );
}

/// The address that votes. A tap picks another one where the wallet has more.
class _VoterRow extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _VoterRow({required this.model});

  @override
  Widget build(BuildContext context) {
    final address = model.voterAddress;
    final title = address == null ? 'No voter address yet' : 'Vote as ${model.short(address)}';
    final votecoin = '${formatVotecoin(model.currentVoter?.votecoinBalance ?? 0)} Votecoin';
    if (model.voters.length <= 1) {
      return ModernFactRow(icon: SailSVGAsset.atSign, title: title, subtitle: votecoin);
    }
    return ModernRow(
      key: const ValueKey('ballot_voter'),
      icon: SailSVGAsset.atSign,
      title: title,
      subtitle: votecoin,
      onTap: () => openRowMenu(context, [
        for (final (address, votecoin) in model.voters)
          menuItem(
            '${model.short(address)} · ${formatVotecoin(votecoin)}',
            () => unawaited(model.setVoter(address)),
          ),
      ]),
    );
  }
}

/// The answers to one decision, with a button to the next one.
class _AnswerPanel extends StatefulWidget {
  final VotingDashboardViewModel model;
  final String first;

  const _AnswerPanel({required this.model, required this.first});

  @override
  State<_AnswerPanel> createState() => _AnswerPanelState();
}

class _AnswerPanelState extends State<_AnswerPanel> {
  late String _id = widget.first;

  VotingDashboardViewModel get _model => widget.model;

  /// The next decision after this one that has no answer.
  DecisionSummary? _next(List<DecisionSummary> decisions, int index) => [
    ...decisions.skip(index + 1),
    ...decisions.take(index < 0 ? 0 : index),
  ].where((decision) => !_model.hasAnswer(decision.slotIdHex)).firstOrNull;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final pop = ModernPanelStack.of(context).pop;
      final decisions = _model.currentPeriod?.decisions ?? const <DecisionSummary>[];
      final index = decisions.indexWhere((decision) => decision.slotIdHex == _id);
      final next = _next(decisions, index);
      return ModernPanel(
        key: const ValueKey('answer_panel'),
        title: 'Your Answer',
        close: pop,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            const ModernNote(answerHelp),
            next == null
                ? ModernButton('Your Ballot', onPressed: pop)
                : ModernButton('Next Decision', onPressed: () async => setState(() => _id = next.slotIdHex)),
          ],
        ),
        children: index < 0
            ? const [ModernEmpty('This decision is not in the open period.')]
            : [
                ModernText(decisions[index].question, size: 18, bold: true, maxLines: 8),
                const SizedBox(height: 8),
                _Answers(key: ValueKey(_id), model: _model, decision: decisions[index]),
              ],
      );
    },
  );
}

class _Answers extends StatefulWidget {
  final VotingDashboardViewModel model;
  final DecisionSummary decision;

  const _Answers({super.key, required this.model, required this.decision});

  @override
  State<_Answers> createState() => _AnswersState();
}

class _AnswersState extends State<_Answers> {
  String get _id => widget.decision.slotIdHex;
  double? get _value => widget.model.getPendingVote(_id);
  bool get _answered => widget.model.hasAnswer(_id);
  late final TextEditingController _number = TextEditingController(
    text: _value == null ? '' : voteLabel(widget.decision, _value!),
  );

  /// A second tap on the picked answer takes it away.
  Future<void> _pick(double? answer) async {
    _number.clear();
    _answered && answer == _value ? widget.model.clearAnswer(_id) : widget.model.setAnswer(_id, answer);
  }

  void _onNumber(String text) {
    final number = double.tryParse(text);
    number == null ? widget.model.clearAnswer(_id) : widget.model.setAnswer(_id, number);
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Widget _choice(SailSVGAsset icon, String label, double? answer) => ModernChoiceRow(
    key: ValueKey('answer_$label'),
    icon: icon,
    title: label,
    selected: _answered && answer == _value,
    onTap: () => _pick(answer),
  );

  @override
  Widget build(BuildContext context) {
    final decision = widget.decision;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (decision.isScaled)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ModernField(
              key: const ValueKey('answer_number'),
              controller: _number,
              label: 'Number',
              hint: '0',
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              onChanged: _onNumber,
            ),
          )
        else if (decision.isCategory)
          for (final (index, label) in decision.categoryOptions.indexed)
            _choice(SailSVGAsset.circle, label, index.toDouble())
        else ...[
          _choice(SailSVGAsset.check, 'Yes', 1),
          _choice(SailSVGAsset.x, 'No', 0),
        ],
        _choice(SailSVGAsset.circleHelp, 'Inconclusive', null),
      ],
    );
  }
}

Future<void> _showSendPanel(BuildContext context, VotingDashboardViewModel model) => ModernColumns.show(
  context,
  ofWallet: true,
  id: 'send_votecoin',
  toggle: false,
  phonePage: true,
  (context, close) => ModernPanelStack(
    home: (context) => _SendVotecoinPanel(model: model, close: close),
  ),
);

/// Sends Votecoin to another holder.
class _SendVotecoinPanel extends StatefulWidget {
  final VotingDashboardViewModel model;
  final Future<void> Function() close;

  const _SendVotecoinPanel({required this.model, required this.close});

  @override
  State<_SendVotecoinPanel> createState() => _SendVotecoinPanelState();
}

class _SendVotecoinPanelState extends State<_SendVotecoinPanel> {
  final SendVotecoinModel _send = SendVotecoinModel();

  @override
  void dispose() {
    _send.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, _send]),
    builder: (context, _) {
      _send.holders = widget.model.voters;
      final holders = _send.holders;
      return ModernPanel(
        key: const ValueKey('send_votecoin_panel'),
        title: 'Send Votecoin',
        close: widget.close,
        locked: _send.sending,
        footer: holders.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_send.tooMuch case final error?) ModernFormError(error),
                  if (_send.error case final error?) ModernFormError(error),
                  const ModernNote(sendVotecoinHelp),
                  const SizedBox(height: 8),
                  ModernButton(
                    'Send Votecoin',
                    loading: _send.sending,
                    onPressed: _send.canSend
                        ? () async {
                            if (await _send.send(context, widget.model.loadData) && _send.error == null && mounted) {
                              await widget.close();
                            }
                          }
                        : null,
                  ),
                ],
              ),
        children: [
          if (widget.model.votersError case final error?)
            ModernCardError(error)
          else if (holders.isEmpty)
            const ModernEmpty(noVotecoin),
          if (holders.isNotEmpty) ...[
            ModernCountField(
              controller: _send.amount,
              unit: 'Votecoin',
              detail: 'Balance ${formatVotecoin(_send.sendable)}',
              onMax: () async => _send.fillMax(),
            ),
            ModernFieldRow(
              key: const ValueKey('votecoin_to'),
              icon: SailSVGAsset.atSign,
              label: 'To Address',
              hint: 'Truthcoin address',
              controller: _send.dest,
            ),
            if (holders.length > 1)
              ModernSelect<String>(
                label: 'From',
                options: {
                  for (final (address, votecoin) in holders)
                    address: '${widget.model.short(address)} · ${formatVotecoin(votecoin)}',
                },
                selected: _send.sender,
                onChanged: _send.pick,
              ),
          ],
        ],
      );
    },
  );
}
