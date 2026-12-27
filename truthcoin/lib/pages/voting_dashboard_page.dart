import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/providers/voting_provider.dart';
import 'package:truthcoin/widgets/confirm_trade.dart';
import 'package:truthcoin/widgets/market_stat_tile.dart';
import 'package:truthcoin/widgets/modern/modern_voting.dart';
import 'package:truthcoin/widgets/send_votecoin_card.dart';
import 'package:truthcoin/widgets/v2_parts.dart';
import 'package:truthcoin/widgets/voting_simulator_dialog.dart';

const double _panelWidth = 360;

/// Below this width the side panel sits under the decisions.
const double _twoColumnWidth = 900;

/// Below this width the answer sits under the question.
const double _wideRowWidth = 600;

/// Height of a table on a page that scrolls as a whole.
const double _tableHeight = 320;

/// A category with more options than this answers from a dropdown.
const int _maxOptionSegments = 3;

const String votingHelp =
    'Votecoin holders answer the decisions of each period. Answers that match the consensus earn Votecoin.';
const String answerHelp = 'Answer what really happened. Pick Inconclusive when a question has no clear answer.';
const String noVoteWeight = 'This address holds no Votecoin, so its ballot has no weight.';

/// How a voter answers [decision].
String answerKind(DecisionSummary decision) => decision.isScaled
    ? 'number'
    : decision.isCategory
    ? 'choice'
    : 'yes or no';

/// What the main column shows.
enum VotingTab { vote, votes, decisions }

@RoutePage()
class VotingDashboardPage extends StatelessWidget {
  const VotingDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<VotingDashboardViewModel>.reactive(
      viewModelBuilder: () => VotingDashboardViewModel(),
      onViewModelReady: (model) => model.init(),
      builder: (context, model, child) {
        if (!context.sailTheme.isClassic) return VotingView(model: model);

        if (model.isLoading && model.currentPeriod == null) {
          return QtPage(
            child: Center(
              child: SailSkeletonizer(
                enabled: true,
                description: 'Voting data loads',
                child: SailText.primary15('Voting data loads'),
              ),
            ),
          );
        }

        final phone = SailStyleValues.phoneLayout(context);
        return QtPage(
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            children: [
              if (phone) ...[_Header(model: model), _StatTiles(model: model)] else _HeadCard(model: model),
              if (model.votingError != null) SailInlineError(model.votingError!),
              if (model.tabError case final error?) SailInlineError(error),
              if (model.saveError case final error?) SailInlineError(error),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final tabs = Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: SailStyleValues.padding08,
                      runSpacing: SailStyleValues.padding08,
                      children: [
                        Segments<VotingTab>(
                          items: [
                            (VotingTab.vote, model.decisionCount > 0 ? 'Vote · ${model.decisionCount}' : 'Vote'),
                            (VotingTab.votes, 'Your Votes'),
                            (VotingTab.decisions, 'Your Decisions'),
                          ],
                          value: model.tab,
                          onChanged: model.setTab,
                        ),
                        SailButton(
                          plainLabel: true,
                          label: 'Vote Simulator',
                          variant: ButtonVariant.secondary,
                          small: true,
                          onPressed: () => showVotingSimulator(context),
                        ),
                      ],
                    );
                    Widget content({required bool fill}) => switch (model.tab) {
                      VotingTab.vote => _DecisionsCard(model: model, fill: fill),
                      VotingTab.votes => _YourVotesCard(model: model, fill: fill),
                      VotingTab.decisions => _YourDecisionsCard(model: model, fill: fill),
                    };
                    final side = [
                      if (model.revealPeriod != null) _RevealCard(model: model),
                      _BallotCard(model: model),
                      if (model.votersError case final error?)
                        SailCard(title: 'Send Votecoin', error: error, child: const SizedBox.shrink())
                      else
                        SendVotecoinCard(holders: model.voters, onSent: model.loadData),
                    ];

                    if (constraints.maxWidth < _twoColumnWidth) {
                      return SingleChildScrollView(
                        child: SailColumn(
                          spacing: SailStyleValues.padding12,
                          children: [tabs, content(fill: false), ...side],
                        ),
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: SailStyleValues.padding12,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: SailStyleValues.padding12,
                            children: [
                              tabs,
                              Expanded(child: content(fill: true)),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: _panelWidth,
                          child: SingleChildScrollView(
                            child: SailColumn(spacing: SailStyleValues.padding12, children: side),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The head card: the title, the period pill and block count, the four key numbers, and a "…" with Refresh.
class _HeadCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _HeadCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final voter = model.currentVoter;
    final period = model.currentPeriod;

    return PageHeadCard(
      title: 'Oracle Voting',
      subtitle: votingHelp,
      extra: [
        if (period != null)
          Wrap(
            spacing: SailStyleValues.padding08,
            runSpacing: SailStyleValues.padding04,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SailStatusPill(
                label: 'Period ${period.periodId} · ${period.status}',
                tone: period.isActive ? SailStatusTone.success : SailStatusTone.neutral,
              ),
              if (model.closesIn case final closes?)
                SailText.secondary12(model.slotStatus?.isTestingMode == true ? '$closes · Test node' : closes),
            ],
          ),
      ],
      stats: [
        HeadStat(
          label: 'Your Votecoin',
          value: voter == null ? '0' : formatVotecoin(voter.votecoinBalance),
          caption: voter?.isRegistered == true ? 'registered voter' : 'not a registered voter',
        ),
        HeadStat(
          label: 'Reputation',
          value: voter?.reputationDisplay ?? '0%',
          caption: 'your share of all vote weight',
        ),
        HeadStat(
          label: 'Answers Counted',
          value: '${voter?.totalVotes ?? 0}',
          caption: 'in ${voter?.periodsActive ?? 0} period${voter?.periodsActive == 1 ? '' : 's'}',
        ),
        HeadStat(
          label: 'Period Turnout',
          value: period?.stats.participationPercent ?? '0%',
          caption: period == null
              ? 'no period data'
              : '${period.stats.activeVoters} of ${period.stats.totalVoters} voters',
        ),
      ],
      menuItems: () => [menuItem('Refresh', () => unawaited(model.loadData()))],
    );
  }
}

class _Header extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _Header({required this.model});

  @override
  Widget build(BuildContext context) {
    final period = model.currentPeriod;

    const subtitle = votingHelp;
    final badge = period == null
        ? null
        : SailBadge(
            'Period ${period.periodId} · ${period.status}',
            tone: period.isActive ? SailBadgeTone.success : SailBadgeTone.neutral,
          );
    final blocks = model.closesIn == null ? null : SailText.secondary13(model.closesIn!);
    final refresh = SailButton(
      plainLabel: true,
      label: 'Refresh',
      variant: ButtonVariant.secondary,
      small: true,
      loading: model.isLoading,
      onPressed: () async => model.loadData(),
    );

    if (SailStyleValues.phoneLayout(context)) {
      return SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailColumn(
            spacing: SailStyleValues.padding04,
            children: [SailText.primary20('Oracle Voting', bold: true), SailText.secondary13(subtitle)],
          ),
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              ?badge,
              Expanded(child: blocks ?? const SizedBox()),
              refresh,
            ],
          ),
        ],
      );
    }

    return Wrap(
      spacing: SailStyleValues.padding12,
      runSpacing: SailStyleValues.padding08,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SailColumn(
          spacing: SailStyleValues.padding04,
          children: [
            SailText.primary24('Oracle Voting', bold: true),
            SailText.secondary13(subtitle),
          ],
        ),
        ?badge,
        ?blocks,
        refresh,
      ],
    );
  }
}

class _StatTiles extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _StatTiles({required this.model});

  @override
  Widget build(BuildContext context) {
    final voter = model.currentVoter;
    final period = model.currentPeriod;

    return MarketStatTileRow(
      tiles: [
        MarketStatTile(
          label: 'Your Votecoin',
          value: voter == null ? '0' : formatVotecoin(voter.votecoinBalance),
          caption: voter?.isRegistered == true ? 'registered voter' : 'not a registered voter',
        ),
        MarketStatTile(
          label: 'Reputation',
          value: voter?.reputationDisplay ?? '0%',
          caption: 'your share of all vote weight',
        ),
        MarketStatTile(
          label: 'Answers Counted',
          value: '${voter?.totalVotes ?? 0}',
          caption: 'in ${voter?.periodsActive ?? 0} period${voter?.periodsActive == 1 ? '' : 's'}',
        ),
        MarketStatTile(
          label: 'Period Turnout',
          value: period?.stats.participationPercent ?? '0%',
          caption: period == null
              ? 'no period data'
              : '${period.stats.activeVoters} of ${period.stats.totalVoters} voters',
        ),
      ],
    );
  }
}

class _DecisionsCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  /// True when the card has a fixed height and scrolls its rows.
  final bool fill;

  const _DecisionsCard({required this.model, required this.fill});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final period = model.currentPeriod;
    final decisions = period?.decisions ?? [];
    final upcoming = model.upcoming;

    Widget row(DecisionSummary decision) => _DecisionRow(
      decision: decision,
      answered: model.hasAnswer(decision.slotIdHex),
      value: model.getPendingVote(decision.slotIdHex),
      onAnswer: (value) => model.setAnswer(decision.slotIdHex, value),
      onClear: () => model.clearAnswer(decision.slotIdHex),
    );
    final divider = Container(height: 1, color: theme.colors.divider);

    return SailCard(
      title: period == null ? 'Decisions' : 'Decisions in Period ${period.periodId}',
      subtitle: decisions.isNotEmpty ? answerHelp : model.nothingToAnswer,
      widgetHeaderEnd: decisions.isEmpty
          ? null
          : SailText.secondary13('${model.pendingVotesCount} of ${decisions.length} answered'),
      child: decisions.isEmpty
          ? SailDetailGroup(
              fill: SailDetailFill.canvas,
              children: [
                for (final decision in upcoming)
                  SailDetailLine(
                    wrap: true,
                    label: decision.question,
                    value: answerKind(decision),
                  ),
              ],
            )
          : fill
          ? ListView.separated(
              itemCount: decisions.length,
              itemBuilder: (context, index) => row(decisions[index]),
              separatorBuilder: (context, index) => divider,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, decision) in decisions.indexed) ...[if (index > 0) divider, row(decision)],
              ],
            ),
    );
  }
}

/// A question with its answer control beside it.
class _DecisionRow extends StatelessWidget {
  final DecisionSummary decision;

  /// False while the decision has no answer. A null [value] with an answer is Inconclusive.
  final bool answered;
  final double? value;
  final ValueChanged<double?> onAnswer;
  final VoidCallback onClear;

  const _DecisionRow({
    required this.decision,
    required this.answered,
    required this.value,
    required this.onAnswer,
    required this.onClear,
  });

  bool get _inconclusiveNow => answered && value == null;

  @override
  Widget build(BuildContext context) {
    final question = SailText.primary14(decision.question);

    // A second tap on the picked answer takes it away.
    void pick(double? answer) => answered && answer == value ? onClear() : onAnswer(answer);

    final options = decision.categoryOptions;
    final Widget vote;
    if (decision.isScaled) {
      vote = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: SailStyleValues.padding08,
        children: [
          SizedBox(
            width: 140,
            child: _ScaledVoteInput(value: value, inconclusive: _inconclusiveNow, onChanged: _onNumber),
          ),
          Flexible(
            child: Segments<bool>(
              items: const [(true, 'Inconclusive')],
              value: _inconclusiveNow ? true : null,
              onChanged: (_) => pick(null),
            ),
          ),
        ],
      );
    } else if (decision.isCategory && options.length > _maxOptionSegments) {
      vote = SizedBox(
        width: 240,
        child: SailDropdownButton<double>(
          value: answered ? value ?? _inconclusive : null,
          hint: 'Pick an answer',
          items: [
            for (final (index, label) in options.indexed)
              SailDropdownItem<double>(value: index.toDouble(), label: label),
            const SailDropdownItem<double>(value: _inconclusive, label: 'Inconclusive'),
          ],
          onChanged: (answer) {
            if (answer != null) onAnswer(answer == _inconclusive ? null : answer);
          },
        ),
      );
    } else {
      vote = _AnswerSegments(
        answers: decision.isCategory
            ? [for (final (index, label) in options.indexed) (index.toDouble(), label)]
            : const [(1.0, 'Yes'), (0.0, 'No')],
        answered: answered,
        value: value,
        onChanged: pick,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < _wideRowWidth) {
            return SailColumn(spacing: SailStyleValues.padding08, children: [question, vote]);
          }

          return Row(
            spacing: SailStyleValues.padding16,
            children: [
              Expanded(child: question),
              vote,
            ],
          );
        },
      ),
    );
  }

  /// A cleared number field takes the answer away.
  void _onNumber(double? number) => number == null ? onClear() : onAnswer(number);
}

/// Shown while the last period waits for its ballots to be opened.
class _RevealCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _RevealCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final revealed = model.revealed;
    final canReveal = model.canReveal;

    return SailCard(
      title: model.revealTitle,
      subtitle: model.revealText,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.revealError != null) SailInlineError(model.revealError!),
          if (!revealed)
            SailButton(
              plainLabel: true,
              label: 'Reveal Ballot',
              loading: model.isRevealing,
              disabled: !canReveal,
              onPressed: () async => model.reveal(context),
            ),
          if (!revealed && canReveal) SailText.secondary12('${model.revealWindow} An unrevealed ballot is lost.'),
        ],
      ),
    );
  }
}

/// The side card that sends the ballot: who votes, how far the answers are, and the buttons.
class _BallotCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  const _BallotCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final voter = model.currentVoter;
    final period = model.currentPeriod;
    final address = model.voterAddress;
    final total = model.decisionCount;
    final left = total - model.pendingVotesCount;

    return SailCard(
      title: 'Your Ballot',
      error: model.voterAddressError,
      widgetHeaderEnd: address == null
          ? null
          : SailRowMenuButton(
              items: () => [
                menuItem('Copy Voter Address', () => unawaited(Clipboard.setData(ClipboardData(text: address)))),
              ],
            ),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.voters.length > 1) ...[
            SailText.secondary12('Vote As'),
            SailDropdownButton<String>(
              value: model.voterAddress,
              items: [
                for (final (address, votecoin) in model.voters)
                  SailDropdownItem<String>(
                    value: address,
                    label: '${model.short(address)} · ${formatVotecoin(votecoin)}',
                  ),
              ],
              onChanged: (address) {
                if (address != null) unawaited(model.setVoter(address));
              },
            ),
          ],
          if (total > 0)
            Container(
              height: 4,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radiusSmall),
              child: FractionallySizedBox(
                widthFactor: model.sealed ? 1 : (model.pendingVotesCount / total).clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: theme.colors.success, borderRadius: theme.chrome.radiusSmall),
                ),
              ),
            ),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              if (period != null)
                SailDetailLine(
                  wrap: true,
                  label: 'Period ${period.periodId}',
                  value: model.closesIn ?? period.status.toLowerCase(),
                ),
              SailDetailLine(wrap: true, label: 'Answered', value: '${model.pendingVotesCount} of $total'),
              SailDetailLine(
                wrap: true,
                label: 'Vote Weight',
                value: '${formatVotecoin(voter?.votecoinBalance ?? 0)} Votecoin',
              ),
              if (model.voters.length <= 1)
                SailDetailLine(
                  wrap: true,
                  label: 'Voter Address',
                  value: address == null ? 'none yet' : model.short(address),
                ),
            ],
          ),
          if (voter != null && !voter.isRegistered)
            const SailAlert(
              variant: SailAlertVariant.warning,
              description: noVoteWeight,
            ),
          if (model.sealed)
            SailAlert(
              variant: SailAlertVariant.success,
              title: 'Ballot Sealed',
              description: model.sealedText,
            ),
          if (!model.sealed && left > 0 && model.pendingVotesCount > 0)
            SailButton(
              plainLabel: true,
              label: 'Rest Inconclusive',
              variant: ButtonVariant.secondary,
              onPressed: () async => model.fillInconclusive(),
            ),
          if (!model.sealed)
            SailButton(
              plainLabel: true,
              label: 'Submit Ballot',
              loading: model.isSubmitting,
              disabled: !model.canSubmit,
              onPressed: () async => model.submitBallot(context),
            ),
          SailCheckbox(
            label: 'Auto Reveal',
            value: model.autoReveal ?? false,
            onChanged: (value) => unawaited(model.setAutoReveal(value)),
          ),
          if (model.autoRevealReadError case final error?) SailInlineError(error),
          if (model.autoRevealError != null) SailInlineError(model.autoRevealError!),
          SailText.secondary12('Reveals each sealed ballot of this wallet once its period closes.'),
          if (!model.sealed) SailText.secondary12(model.ballotNote),
        ],
      ),
    );
  }
}

class _YourDecisionsCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  /// True when the card has a fixed height and scrolls its rows.
  final bool fill;

  const _YourDecisionsCard({required this.model, required this.fill});

  @override
  Widget build(BuildContext context) {
    final decisions = model.yourDecisions;

    return SailCard(
      subtitle: 'Decisions that you claimed. Voters answer each one in the period after its own.',
      bottomPadding: false,
      child: SizedBox(
        height: fill ? null : _tableHeight,
        child: SailTable(
          getRowId: (index) => decisions[index].slotIdHex,
          headerBuilder: (context) => const [
            SailTableHeaderCell(name: 'Question'),
            SailTableHeaderCell(name: 'Voted In'),
            SailTableHeaderCell(name: 'State'),
          ],
          rowBuilder: (context, row, selected) {
            final slot = decisions[row];
            return [
              SailTableCell(value: model.slotLabel(slot)),
              SailTableCell(value: 'Period ${slot.periodIndex + 1}'),
              SailTableCell(
                value: slot.state.displayName,
                child: StatusDotCell(
                  label: slot.state.displayName,
                  tone: slot.state == SlotState.ossified ? SailStatusTone.neutral : SailStatusTone.success,
                ),
              ),
            ];
          },
          rowCount: decisions.length,
          emptyPlaceholder: 'You claimed no decision yet',
        ),
      ),
    );
  }
}

class _YourVotesCard extends StatelessWidget {
  final VotingDashboardViewModel model;

  /// True when the card has a fixed height and scrolls its rows.
  final bool fill;

  const _YourVotesCard({required this.model, required this.fill});

  @override
  Widget build(BuildContext context) {
    final votes = model.yourVotes;

    return SailCard(
      subtitle: 'Answers that you revealed, with the consensus after resolution.',
      bottomPadding: false,
      child: SizedBox(
        height: fill ? null : _tableHeight,
        child: SailTable(
          getRowId: (index) => '${votes[index].decisionId}-${votes[index].periodId}',
          headerBuilder: (context) => const [
            SailTableHeaderCell(name: 'Question'),
            SailTableHeaderCell(name: 'Your Vote'),
            SailTableHeaderCell(name: 'Consensus'),
            SailTableHeaderCell(name: 'Period'),
          ],
          rowBuilder: (context, row, selected) {
            final vote = votes[row];
            return [
              SailTableCell(value: vote.question),
              SailTableCell(value: vote.yourVote),
              SailTableCell(value: vote.consensus),
              SailTableCell(value: 'Period ${vote.periodId}'),
            ];
          },
          rowCount: votes.length,
          emptyPlaceholder: 'You sent no vote yet',
        ),
      ),
    );
  }
}

/// The value that stands for Inconclusive in the answer segments.
const double _inconclusive = -1;

/// One segment per answer, and Inconclusive last.
class _AnswerSegments extends StatelessWidget {
  final List<(double, String)> answers;
  final bool answered;
  final double? value;
  final ValueChanged<double?> onChanged;

  const _AnswerSegments({
    required this.answers,
    required this.answered,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Segments<double>(
      items: [...answers, (_inconclusive, 'Inconclusive')],
      value: answered ? value ?? _inconclusive : null,
      onChanged: (answer) => onChanged(answer == _inconclusive ? null : answer),
    );
  }
}

class _ScaledVoteInput extends StatefulWidget {
  final double? value;
  final bool inconclusive;
  final ValueChanged<double?> onChanged;

  const _ScaledVoteInput({required this.value, required this.inconclusive, required this.onChanged});

  @override
  State<_ScaledVoteInput> createState() => _ScaledVoteInputState();
}

class _ScaledVoteInputState extends State<_ScaledVoteInput> {
  late TextEditingController controller;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.value?.toStringAsFixed(2) ?? '');
  }

  @override
  void didUpdateWidget(_ScaledVoteInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != double.tryParse(controller.text)) {
      controller.text = widget.value?.toStringAsFixed(2) ?? '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return SailTextField(
      controller: controller,
      hintText: widget.inconclusive ? 'Inconclusive' : 'Number',
      textFieldType: TextFieldType.bitcoin,
      onChanged: (text) => widget.onChanged(double.tryParse(text)),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

class VotingDashboardViewModel extends BaseViewModel {
  final VotingProvider _votingProvider = GetIt.I.get<VotingProvider>();
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();

  SlotStatus? get slotStatus => _votingProvider.slotStatus;
  VotingPeriodFull? get currentPeriod => _votingProvider.currentPeriod;
  VoterInfoFull? get currentVoter => _votingProvider.currentVoter;
  bool get isLoading => _votingProvider.isLoading;
  String? get votingError => _votingProvider.error;

  VotingTab tab = VotingTab.vote;

  /// What failed to load for the open tab.
  String? get tabError => switch (tab) {
    VotingTab.vote => null,
    VotingTab.votes => votesError,
    VotingTab.decisions => decisionsError,
  };

  void setTab(VotingTab next) {
    tab = next;
    notifyListeners();
  }

  int get pendingVotesCount => _votingProvider.pendingVotes.length;
  int get decisionCount => currentPeriod?.decisions.length ?? 0;
  bool isSubmitting = false;

  /// True once this wallet sealed its ballot of the current period.
  bool get sealed => _votingProvider.sealedBallots.contains((currentPeriod?.periodId, voterAddress));

  /// A ballot answers every decision of its period, and a period takes one ballot.
  bool get canSubmit => !sealed && decisionCount > 0 && pendingVotesCount >= decisionCount;

  /// How long a closed period takes reveals, on a test node.
  String get revealWindow {
    final blocks = slotStatus?.blocksPerPeriod;
    if (slotStatus?.isTestingMode != true || blocks == null) return 'The reveal window is short.';
    final window = blocks ~/ 13 < 1 ? 1 : blocks ~/ 13;
    return 'The reveal window lasts $window block${window == 1 ? '' : 's'}.';
  }

  /// Wallet addresses that hold Votecoin, with their balance.
  List<(String, int)> voters = [];
  String? votersError;

  /// The period before the current one, while its ballots can be revealed.
  VotingPeriodFull? revealPeriod;
  String? revealError;

  (int, String?)? get _revealBallot => revealPeriod == null ? null : (revealPeriod!.periodId, voterAddress);

  /// True when this wallet sealed a ballot in [revealPeriod] that still waits.
  bool get canReveal => _votingProvider.sealedBallots.contains(_revealBallot);
  bool get revealed => _votingProvider.revealedBallots.contains(_revealBallot);
  bool get isRevealing => revealPeriod != null && _votingProvider.isRevealing(revealPeriod!.periodId, voterAddress);

  String get revealTitle => revealed ? 'Ballot Revealed' : 'Reveal Your Ballot';

  /// What the closed period waits for.
  String get revealText {
    final id = revealPeriod?.periodId;
    if (revealed) return 'Your answers for period $id now count.';
    if (!canReveal) {
      return 'Period $id has closed. This wallet sealed no ballot in it, so there is nothing to reveal.';
    }
    return autoReveal == true
        ? 'Period $id has closed. Your ballot is revealed for you shortly, or reveal it now.'
        : 'Period $id has closed. A sealed ballot counts only after you reveal it.';
  }

  /// The decisions of the next period, while the current one has none.
  List<DecisionSummary> get upcoming => decisionCount > 0 ? const [] : nextPeriod?.decisions ?? const [];

  String get nothingToAnswer {
    final count = upcoming.length;
    if (count == 0) return 'Nothing to answer in this period.';
    return 'Nothing to answer in this period. Voting on the $count '
        'decision${count == 1 ? '' : 's'} of period ${nextPeriod!.periodId} '
        '${opensIn ?? 'opens when this period ends'}.';
  }

  String get sealedText => autoReveal == true
      ? 'This period has your ballot. It is revealed for you when the period ends.'
      : 'This period has your ballot. Come back when the period ends to reveal it, or it does not count.';

  /// What the ballot still waits for.
  String get ballotNote {
    final left = decisionCount - pendingVotesCount;
    if (decisionCount == 0) return 'Nothing to answer in this period.';
    return left > 0
        ? 'A ballot answers every decision of the period. $left to go.'
        : 'The ballot stays sealed until the period ends. It counts once it is revealed.';
  }

  bool? get autoReveal => _votingProvider.autoReveal;
  String? get autoRevealReadError => _votingProvider.autoRevealReadError;
  String? get saveError => _votingProvider.saveError;
  String? autoRevealError;

  Future<void> setAutoReveal(bool value) async {
    autoRevealError = await _votingProvider.setAutoReveal(value);
    notifyListeners();
  }

  Timer? _tipPoll;

  /// Sidechain tip height. A new block reads the page again.
  int? tipHeight;

  /// The period after the current one. Its decisions are the next to answer.
  VotingPeriodFull? nextPeriod;

  /// When voting on [nextPeriod] opens: "opens in 6 blocks".
  String? get opensIn => closesIn?.replaceFirst('Closes', 'opens');

  /// How long the current period stays open: "Closes in 2d 4h". A test node counts periods in blocks.
  String? get closesIn {
    final period = currentPeriod;
    if (period == null || period.endTime <= 0) return null;
    if (slotStatus?.isTestingMode == true) {
      final tip = tipHeight;
      if (tip == null) return null;
      final blocks = period.endTime - tip;
      if (blocks <= 0) return 'Voting has closed';
      return 'Closes in $blocks block${blocks == 1 ? '' : 's'}';
    }
    final left = DateTime.fromMillisecondsSinceEpoch(period.endTime * 1000).difference(DateTime.now());
    if (left.isNegative) return 'Voting has closed';
    if (left.inDays > 0) return 'Closes in ${left.inDays}d ${left.inHours % 24}h';
    if (left.inHours > 0) return 'Closes in ${left.inHours}h ${left.inMinutes % 60}m';
    return 'Closes in ${left.inMinutes + 1}m';
  }

  /// One line per decision for the confirm step.
  List<(String, String)> get ballotSummary => [
    for (final decision in currentPeriod?.decisions ?? <DecisionSummary>[])
      if (hasAnswer(decision.slotIdHex))
        (
          decision.question,
          switch (getPendingVote(decision.slotIdHex)) {
            null => 'Inconclusive',
            final value => voteLabel(decision, value),
          },
        ),
  ];

  String? userAddress;
  List<String> walletAddresses = [];

  String? voterAddress;
  String? voterAddressError;
  String? decisionsError;

  List<YourVote> yourVotes = [];
  String? votesError;

  String get shortAddress {
    final address = userAddress ?? '';
    if (address.length <= 16) return address;
    return '${address.substring(0, 8)}…${address.substring(address.length - 6)}';
  }

  String short(String address) {
    if (address.length <= 16) return address;
    return '${address.substring(0, 8)}…${address.substring(address.length - 4)}';
  }

  /// Decisions that a wallet address claimed.
  List<SlotListItem> get yourDecisions {
    final hashes = walletAddresses.map(addressPubkeyHashHex).whereType<String>().toSet();
    return _votingProvider.slots.where((slot) {
      final maker = slot.decision?.marketMakerPubkeyHash.toLowerCase();
      return maker != null && hashes.contains(maker);
    }).toList();
  }

  String slotLabel(SlotListItem slot) {
    final decision = slot.decision;
    if (decision == null) return '';
    final kind = decision.isScaled
        ? 'scaled'
        : decision.isCategory
        ? 'category'
        : 'binary';
    return '${decision.question} ($kind)';
  }

  void init() {
    _votingProvider.addListener(_onProviderChange);
    _tipPoll = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_onTick()));
    loadData();
  }

  Future<void> _onTick() async {
    if (_reading) return;
    try {
      if (await _rpc.getBlockCount() != tipHeight) await loadData();
    } catch (_) {}
  }

  bool _reading = false;

  void _onProviderChange() {
    notifyListeners();
  }

  Future<void> loadData() async {
    if (_reading) return;
    _reading = true;
    try {
      await _read();
    } finally {
      _reading = false;
    }
  }

  Future<void> _read() async {
    try {
      tipHeight = await _rpc.getBlockCount();
    } catch (_) {}

    try {
      final addresses = await _rpc.getWalletAddresses();
      walletAddresses = addresses;
      if (addresses.isNotEmpty) {
        userAddress = addresses.first;
      }
    } catch (e) {
      walletAddresses = [];
      userAddress = null;
    }

    try {
      final holders = await _rpc.voterAddresses();
      voters = [
        for (final holder in holders) (holder['address'] as String, ((holder['votecoin_balance'] ?? 0) as num).toInt()),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      votersError = null;
    } catch (e) {
      votersError = 'Failed to read the Votecoin addresses: ${extractConnectException(e)}';
    }

    // A picked voter stays. Else the largest holder votes, else the node default.
    if (!voters.any((v) => v.$1 == voterAddress) && (votersError == null || voterAddress == null)) {
      try {
        voterAddress = voters.firstOrNull?.$1 ?? await _rpc.getVoterAddress();
        voterAddressError = null;
      } catch (e) {
        voterAddress = null;
        voterAddressError = 'Failed to read the voter address: ${extractConnectException(e)}';
      }
    }

    await _votingProvider.loadSlots();
    decisionsError = _votingProvider.error;
    await _votingProvider.loadDashboardData(voterAddress ?? userAddress);
    await _loadRevealPeriod();
    await loadYourVotes();
  }

  /// Reads the last period. Closed and not yet resolved means its reveal window is open.
  Future<void> _loadRevealPeriod() async {
    final current = slotStatus?.currentPeriod;
    VotingPeriodFull? last;
    if (current != null && current > 0) {
      try {
        final response = await _rpc.votePeriod(periodId: current - 1);
        if (response != null) last = VotingPeriodFull.fromJson(response);
      } catch (_) {}
    }
    VotingPeriodFull? next;
    if (current != null) {
      try {
        final response = await _rpc.votePeriod(periodId: current + 1);
        if (response != null) next = VotingPeriodFull.fromJson(response);
      } catch (_) {}
    }
    nextPeriod = next;
    final open = last != null && last.status.toLowerCase() == 'closed' && last.decisions.isNotEmpty;
    if (revealPeriod?.periodId != last?.periodId) revealError = null;
    revealPeriod = open ? last : null;
    notifyListeners();
    final hadRevealed = _votingProvider.revealedBallots.length;
    if (current != null) {
      await _votingProvider.forgetBefore(current - 1);
    }
    if (last != null) await _votingProvider.readRevealed(last.periodId, voterAddress);
    if (_votingProvider.revealedBallots.length != hadRevealed) await loadYourVotes();
  }

  /// Votes as [address] from now on.
  Future<void> setVoter(String address) async {
    voterAddress = address;
    revealError = null;
    notifyListeners();
    await _votingProvider.loadVoterInfo(address);
    await loadYourVotes();
  }

  /// Opens the sealed ballot of the last period, so that it counts.
  Future<void> reveal(BuildContext context) async {
    final period = revealPeriod;
    if (period == null || !canReveal) return;

    revealError = await _votingProvider.revealBallot(period.periodId, voterAddress);
    notifyListeners();
    if (!revealed) return;
    if (context.mounted) showSailToast(context, 'Ballot revealed', variant: SailToastVariant.success);
    await loadYourVotes();
  }

  bool hasAnswer(String decisionId) => _votingProvider.hasVotedOn(decisionId);

  void setAnswer(String decisionId, double? value) => _votingProvider.addPendingVote(decisionId, value);

  void clearAnswer(String decisionId) => _votingProvider.removePendingVote(decisionId);

  /// Answers Inconclusive on every decision that has no answer yet.
  void fillInconclusive() {
    for (final decision in currentPeriod?.decisions ?? <DecisionSummary>[]) {
      if (!hasAnswer(decision.slotIdHex)) _votingProvider.addPendingVote(decision.slotIdHex, null);
    }
  }

  /// The votes of the voter address, with the consensus of each period.
  Future<void> loadYourVotes() async {
    final voter = voterAddress;
    if (voter == null) {
      yourVotes = [];
      notifyListeners();
      return;
    }

    try {
      final votes = (await _rpc.voteList(voter: voter)).map(VoteInfo.fromJson).toList();
      final periods = <int, VotingPeriodFull?>{};
      for (final periodId in votes.map((vote) => vote.periodId).toSet()) {
        final response = await _rpc.votePeriod(periodId: periodId);
        periods[periodId] = response == null ? null : VotingPeriodFull.fromJson(response);
      }
      yourVotes = [for (final vote in votes) YourVote.from(vote, periods[vote.periodId])];
      votesError = null;
    } catch (e) {
      yourVotes = [];
      votesError = 'Failed to load your votes: ${extractConnectException(e)}';
    }
    notifyListeners();
  }

  double? getPendingVote(String decisionId) {
    return _votingProvider.getPendingVote(decisionId);
  }

  /// Shows the answers for a last check, then sends the ballot.
  Future<void> submitBallot(BuildContext context) async {
    final confirmed = await confirmTrade(
      context,
      title: 'Submit Ballot',
      action: 'Submit',
      rows: ballotSummary,
      note: 'Check your answers before you send the ballot to the chain.',
    );
    if (confirmed && context.mounted) await submitVotes(context);
  }

  Future<void> submitVotes(BuildContext context) async {
    if (!canSubmit) return;

    isSubmitting = true;
    notifyListeners();

    final txid = await _votingProvider.submitVotes(voter: voters.length > 1 ? voterAddress : null, owner: voterAddress);
    if (txid != null) await loadYourVotes();

    isSubmitting = false;
    notifyListeners();

    if (!context.mounted) return;

    if (txid != null) {
      showSailToast(
        context,
        _votingProvider.autoReveal == true
            ? 'Ballot sealed. The app reveals it when the period ends.'
            : 'Ballot sealed. Reveal it by hand when the period ends.',
        variant: SailToastVariant.success,
      );
    } else {
      showSailToast(
        context,
        _votingProvider.error ?? 'The ballot failed',
        variant: SailToastVariant.destructive,
      );
    }
  }

  @override
  void dispose() {
    _votingProvider.removeListener(_onProviderChange);
    _tipPoll?.cancel();
    super.dispose();
  }
}

/// One row of the Your votes table.
class YourVote {
  final String decisionId;
  final String question;
  final String yourVote;
  final String consensus;
  final int periodId;

  /// The consensus of the decision is known.
  final bool isResolved;

  YourVote({
    required this.decisionId,
    required this.question,
    required this.yourVote,
    required this.consensus,
    required this.periodId,
    this.isResolved = false,
  });

  factory YourVote.from(VoteInfo vote, VotingPeriodFull? period) {
    final match = period?.decisions.where((d) => d.slotIdHex == vote.decisionId) ?? const <DecisionSummary>[];
    final decision = match.isEmpty ? null : match.first;
    final outcome = period?.consensus?.outcomes[vote.decisionId];

    return YourVote(
      decisionId: vote.decisionId,
      question: decision?.question ?? '',
      yourVote: voteLabel(decision, vote.voteValue),
      consensus: outcome == null ? 'not resolved yet' : voteLabel(decision, outcome),
      periodId: vote.periodId,
      isResolved: outcome != null,
    );
  }
}

/// The words for a vote of [value] on [decision].
String voteLabel(DecisionSummary? decision, double value) {
  if (decision != null && decision.isCategory) {
    final index = value.round();
    if (index == value && index >= 0 && index < decision.categoryOptions.length) {
      return decision.categoryOptions[index];
    }
  }
  if (decision != null && decision.isBinary) {
    if (value == 1) return 'Yes';
    if (value == 0) return 'No';
  }
  return value == value.roundToDouble() ? value.toInt().toString() : value.toString();
}
