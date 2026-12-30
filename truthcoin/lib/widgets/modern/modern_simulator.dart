import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/providers/simulator_provider.dart';
import 'package:truthcoin/widgets/modern/modern_option_fields.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/v2_parts.dart';
import 'package:truthcoin/widgets/voting_simulator_dialog.dart';

const double _nameWidth = 132;
const double _cellWidth = 116;
const double _minCellWidth = 80;
const double _cellHeight = 40;
const double _cellGap = 8;

/// Edits a made-up voting period, and shows what the node resolves it to.
class SimulatorView extends StatefulWidget {
  final Future<void> Function() onBack;

  const SimulatorView({super.key, required this.onBack});

  @override
  State<SimulatorView> createState() => _SimulatorViewState();
}

class _SimulatorViewState extends State<SimulatorView> {
  final SimulatorProvider _sim = GetIt.I.get<SimulatorProvider>();
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (_sim.result == null) unawaited(_sim.run());
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final problem = loadScenarioText(_sim, text);
    if (mounted) setState(() => _notice = problem);
  }

  List<SailMenuEntity> _menu(BuildContext context) => [
    menuItem('Load Period', () => unawaited(_showPeriods(context))),
    menuItem('Copy Scenario', () => unawaited(copyValue(context, 'Scenario', jsonEncode(_sim.scenario.toJson())))),
    menuItem('Paste Scenario', () => unawaited(_paste())),
    menuItem('Start Over', _sim.startOver),
  ];

  Future<void> _showPeriods(BuildContext context) => ModernColumns.show(
    context,
    id: 'sim_periods',
    toggle: false,
    (context, close) => _PeriodPanel(
      sim: _sim,
      close: close,
      onLoaded: (problem) {
        if (mounted) setState(() => _notice = problem);
      },
    ),
  );

  void _addVoter(BuildContext context) {
    final scenario = _sim.scenario;
    _sim.edit(scenario.addVoter(SimVoter('Voter ${scenario.voters.length + 1}', 10)));
    unawaited(_showVoter(context, _sim, scenario.voters.length));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sim,
    builder: (context, _) {
      final period = max(1, _sim.rounds.length);
      final resolved = _sim.result?.scores.length == _sim.scenario.voters.length;
      return ModernToolPage(
        title: 'Vote Simulator',
        onBack: widget.onBack,
        actions: (context) => [
          Builder(
            builder: (context) => ModernRoundButton(
              key: const ValueKey('sim_menu'),
              icon: SailSVGAsset.menu,
              tooltip: 'More Actions',
              onTap: () => openRowMenu(context, _menu(context)),
            ),
          ),
        ],
        children: (context) => [
          if (_sim.unsupported)
            const ModernCard(child: ModernEmpty('This node cannot simulate votes. Update the Truthcoin node.'))
          else ...[
            ModernCard(
              title: 'Period $period',
              trailing: _MenuLinks(sim: _sim),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ModernGreyText('Click a cell to change a vote. Nothing is sent to the chain.'),
                  if (_notice case final notice?) ModernCardError(notice),
                  if (_sim.error case final error?) ModernCardError(error),
                  _Matrix(sim: _sim),
                  if (simUnresolvedNote(_sim.scenario, _sim.result) case final note?) ModernGreyText(note),
                  const SizedBox(height: 8),
                  ModernRow(
                    key: const ValueKey('sim_add_voter'),
                    icon: SailSVGAsset.plus,
                    title: 'Add Voter',
                    onTap: () async => _addVoter(context),
                  ),
                  ModernRow(
                    key: const ValueKey('sim_add_decision'),
                    icon: SailSVGAsset.plus,
                    title: 'Add Decision',
                    onTap: () => _showDecision(context, _sim, null),
                  ),
                  const ModernNote('Submit keeps the new reputation for the next period.'),
                  const SizedBox(height: 8),
                  ModernFieldPair(
                    children: [
                      if (_sim.canGoBack)
                        ModernButton(
                          'Back to Period ${period - 1}',
                          secondary: true,
                          onPressed: () async => _sim.back(),
                        ),
                      ModernButton(
                        'Submit Period $period',
                        onPressed: resolved && _sim.hasVotes ? () async => _sim.nextPeriod() : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_sim.rounds.length > 1)
              ModernCard(
                title: 'Reputation at the Start of Each Period',
                child: SimRounds(scenario: _sim.scenario, rounds: _sim.rounds, titled: false),
              ),
          ],
        ],
      );
    },
  );
}

/// The links that fill the period with votes.
class _MenuLinks extends StatelessWidget {
  final SimulatorProvider sim;

  const _MenuLinks({required this.sim});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 16,
    children: [
      Builder(
        builder: (context) => ModernLink(
          'Presets',
          onTap: () => openRowMenu(context, [
            for (final (name, preset) in simPresets)
              menuItem(name, () => sim.load(preset([for (final voter in sim.scenario.voters) voter.name]))),
          ]),
        ),
      ),
      Builder(
        builder: (context) => ModernLink(
          'Fill',
          onTap: () => openRowMenu(context, [
            if (sim.lastVotes case final last?) menuItem('Same as Last Period', () => sim.fill(last)),
            for (final (name, rows) in simFills)
              menuItem(name, () => sim.fill(rows(sim.scenario.voters.length, Random()))),
            menuItem('Clear Votes', sim.clearVotes),
          ]),
        ),
      ),
    ],
  );
}

/// A row for each voter, a column for each decision, and the outcome below.
class _Matrix extends StatelessWidget {
  final SimulatorProvider sim;

  const _Matrix({required this.sim});

  @override
  Widget build(BuildContext context) {
    final scenario = sim.scenario;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = scenario.decisions.length + 1;
        final cellWidth = ((constraints.maxWidth - _nameWidth - columns * _cellGap) / columns).clamp(
          _minCellWidth,
          _cellWidth,
        );
        return _table(context, cellWidth);
      },
    );
  }

  Widget _table(BuildContext context, double cellWidth) {
    final colors = SailTheme.of(context).colors;
    final scenario = sim.scenario;
    final units = scenario.units;
    final result = sim.result;
    final outcomes = result != null && result.decisions.length == scenario.decisions.length ? result.decisions : null;
    final scores = result != null && result.scores.length == scenario.voters.length ? result.scores : null;
    final means = outcomes != null && outcomes.any((outcome) => outcome.weightedMean != null);

    Widget row(Widget name, List<Widget> cells, {Widget? end}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: _cellGap / 2),
      child: Row(
        spacing: _cellGap,
        children: [
          SizedBox(width: _nameWidth, child: name),
          for (final cell in cells) SizedBox(width: cellWidth, child: cell),
          SizedBox(width: cellWidth, child: end),
        ],
      ),
    );
    Widget value(String text, {bool bold = false}) => Center(
      child: ModernText(text, size: 14, bold: bold, color: bold ? null : colors.textSecondary),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(
            ModernText('Voter', size: 14, color: colors.textSecondary),
            [
              for (final (j, decision) in scenario.decisions.indexed)
                SailTooltip(
                  message: decision.question,
                  child: _TapCell(
                    key: ValueKey('sim_decision_$j'),
                    onTap: () => _showDecision(context, sim, j),
                    child: ModernText(decision.question, size: 14, bold: true, maxLines: 2, align: TextAlign.center),
                  ),
                ),
            ],
            end: ModernText('Reputation', size: 14, align: TextAlign.end, color: colors.textSecondary),
          ),
          for (final (i, voter) in scenario.voters.indexed)
            row(
              _TapCell(
                key: ValueKey('sim_voter_$i'),
                onTap: () => _showVoter(context, sim, i),
                child: Row(
                  children: [
                    Expanded(child: ModernText(voter.name)),
                    SailSVG.fromAsset(
                      SailSVGAsset.chevronRight,
                      width: 12,
                      height: 12,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
              [
                for (final (j, decision) in scenario.decisions.indexed)
                  _VoteCell(
                    key: ValueKey('vote-$i-$j'),
                    decision: decision,
                    value: scenario.votes[i][j],
                    outcome: outcomes?[j],
                    onChanged: (value) => sim.edit(scenario.withVote(i, j, value)),
                    onType: () => _showVoter(context, sim, i),
                  ),
              ],
              end: _Reputation(score: scores?[i] ?? (units[i], units[i])),
            ),
          row(
            const ModernText('Outcome', bold: true),
            [
              for (final (j, decision) in scenario.decisions.indexed)
                value(outcomes == null ? noValue : simOutcomeLabel(decision, outcomes[j]), bold: true),
            ],
            end: result == null
                ? null
                : SailTooltip(
                    message: 'Share of reputation that voted the outcome, averaged over the decisions.',
                    child: ModernText(
                      'Certainty ${(result.certainty * 100).toStringAsFixed(1)}%',
                      size: 13,
                      align: TextAlign.end,
                      color: colors.textSecondary,
                    ),
                  ),
          ),
          if (means)
            row(
              ModernText('Yes Share', size: 14, color: colors.textSecondary),
              [
                for (final (j, decision) in scenario.decisions.indexed) value(simYesShare(decision, outcomes[j])),
              ],
            ),
        ],
      ),
    );
  }
}

/// The reputation after the period, over how far it moved.
class _Reputation extends StatelessWidget {
  final (int, int) score;

  const _Reputation({required this.score});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final (before, after) = score;
    final change = after - before;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ModernText(simPercent(after), size: 14),
        ModernText(
          '${change > 0 ? '+' : ''}${simPercent(change)}',
          size: 13,
          color: change > 0
              ? colors.success
              : change < 0
              ? colors.error
              : colors.textSecondary,
        ),
      ],
    );
  }
}

class _TapCell extends StatelessWidget {
  final Future<void> Function() onTap;
  final Widget child;

  const _TapCell({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: SailTappable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: _cellHeight,
        child: Center(child: child),
      ),
    ),
  );
}

/// The vote of one voter on one decision. A vote against the outcome is red.
class _VoteCell extends StatelessWidget {
  final SimDecision decision;
  final double? value;
  final SimOutcome? outcome;
  final ValueChanged<double?> onChanged;

  /// Opens the field that a number needs.
  final Future<void> Function() onType;

  const _VoteCell({
    super.key,
    required this.decision,
    required this.value,
    required this.outcome,
    required this.onChanged,
    required this.onType,
  });

  Future<void> _tap(BuildContext context) async {
    switch (decision.kind) {
      case SimDecisionKind.binary:
        onChanged(simAnswers[(simAnswers.indexOf(value) + 1) % simAnswers.length]);
      case SimDecisionKind.scaled:
        await onType();
      case SimDecisionKind.category:
        await openRowMenu(context, [
          for (final MapEntry(:key, :value) in simVoteOptions(decision).entries)
            menuItem(value, () => onChanged(key == simNoVote ? null : key)),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final (value, outcome) = (this.value, this.outcome);
    final lost = value != null && outcome != null && decision.lostTo(value, outcome);
    return SelectionContainer.disabled(
      child: SailTappable(
        onTap: () => _tap(context),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: _cellHeight,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(10)),
          child: ModernText(
            simVoteLabel(decision, value),
            size: 14,
            bold: value != null,
            color: lost
                ? colors.error
                : value == null
                ? colors.textSecondary
                : null,
          ),
        ),
      ),
    );
  }
}

Future<void> _showVoter(BuildContext context, SimulatorProvider sim, int index) => ModernColumns.show(
  context,
  id: 'sim_voter_$index',
  toggle: false,
  (context, close) => _VoterPanel(sim: sim, index: index, close: close),
);

/// The name, the reputation, the reveal block and the votes of one voter.
class _VoterPanel extends StatefulWidget {
  final SimulatorProvider sim;
  final int index;
  final Future<void> Function() close;

  const _VoterPanel({required this.sim, required this.index, required this.close});

  @override
  State<_VoterPanel> createState() => _VoterPanelState();
}

class _VoterPanelState extends State<_VoterPanel> {
  SimulatorProvider get _sim => widget.sim;
  int get _index => widget.index;

  void _onWeight(String text) {
    final weight = double.tryParse(text);
    if (weight == null || weight <= 0) return;
    _sim.edit(withShownWeight(_sim.scenario, _index, weight));
  }

  void _onReveal(String text) {
    final height = int.tryParse(text);
    if (height == null || height < 0) return;
    final scenario = _sim.scenario;
    _sim.edit(scenario.withVoter(_index, scenario.voters[_index].copyWith(revealHeight: height)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sim,
    builder: (context, _) {
      final scenario = _sim.scenario;
      if (_index >= scenario.voters.length) {
        return ModernPanel(
          title: 'Voter',
          close: widget.close,
          children: const [ModernEmpty('This voter is no longer in the period.')],
        );
      }
      final voter = scenario.voters[_index];
      final scores = _sim.result?.firstScores;
      return ModernPanel(
        key: const ValueKey('sim_voter_panel'),
        title: voter.name,
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A sheet covers the error of the page.
            if (_sim.error case final error? when !roomForPanel(context)) ModernFormError(error),
            if (scenario.voters.length > 1)
              ModernButton(
                'Remove Voter',
                secondary: true,
                onPressed: () async {
                  _sim.edit(scenario.removeVoter(_index));
                  await widget.close();
                },
              ),
          ],
        ),
        children: [
          ModernFields(
            children: [
              _SimField(
                key: const ValueKey('sim_name'),
                label: 'Name',
                text: voter.name,
                onChanged: (name) =>
                    _sim.edit(_sim.scenario.withVoter(_index, _sim.scenario.voters[_index].copyWith(name: name))),
              ),
              ModernFieldPair(
                children: [
                  _SimField(
                    key: const ValueKey('sim_weight'),
                    label: 'Reputation %',
                    text: simNumber(double.parse(simShownWeight(scenario, voter).toStringAsFixed(2))),
                    number: true,
                    onChanged: _onWeight,
                  ),
                  _SimField(
                    key: const ValueKey('sim_reveal'),
                    label: 'Reveal Block',
                    text: '${voter.revealHeight}',
                    number: true,
                    onChanged: _onReveal,
                  ),
                ],
              ),
              for (final (j, decision) in scenario.decisions.indexed)
                decision.kind == SimDecisionKind.scaled
                    ? _SimField(
                        key: ValueKey('sim_vote_$j'),
                        label: '${decision.question} (${simNumber(decision.min)} to ${simNumber(decision.max)})',
                        text: scenario.votes[_index][j] == null ? '' : simNumber(scenario.votes[_index][j]!),
                        number: true,
                        onChanged: (text) => _sim.edit(_sim.scenario.withVote(_index, j, double.tryParse(text))),
                      )
                    : ModernSelect<double>(
                        key: ValueKey('sim_vote_$j'),
                        label: decision.question,
                        options: simVoteOptions(decision),
                        selected: scenario.votes[_index][j] ?? simNoVote,
                        onChanged: (value) =>
                            _sim.edit(_sim.scenario.withVote(_index, j, value == simNoVote ? null : value)),
                      ),
            ],
          ),
          if (scores != null && scores.length == scenario.voters.length) ...[
            const SizedBox(height: 8),
            ModernValueRow('Score', scores[_index].toStringAsFixed(3)),
            const ModernGreyText(
              'Where the voter sits on the main axis of disagreement. Voters far apart voted against each other.',
            ),
          ],
        ],
      );
    },
  );
}

/// A field that follows the text it is given.
class _SimField extends StatefulWidget {
  final String label;
  final String text;
  final bool number;
  final ValueChanged<String> onChanged;

  const _SimField({
    super.key,
    required this.label,
    required this.text,
    required this.onChanged,
    this.number = false,
  });

  @override
  State<_SimField> createState() => _SimFieldState();
}

class _SimFieldState extends State<_SimField> {
  late final TextEditingController _controller = TextEditingController(text: widget.text);

  bool _same(String a, String b) => widget.number ? double.tryParse(a) == double.tryParse(b) : a == b;

  @override
  void didUpdateWidget(_SimField old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text && !_same(widget.text, _controller.text)) _controller.text = widget.text;
  }

  @override
  Widget build(BuildContext context) => ModernField(
    controller: _controller,
    label: widget.label,
    keyboardType: widget.number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
    onChanged: widget.onChanged,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

Future<void> _showDecision(BuildContext context, SimulatorProvider sim, int? index) => ModernColumns.show(
  context,
  id: 'sim_decision_$index',
  toggle: false,
  (context, close) => _DecisionPanel(sim: sim, index: index, close: close),
);

/// Adds a decision, or edits the one at [index].
class _DecisionPanel extends StatefulWidget {
  final SimulatorProvider sim;
  final int? index;
  final Future<void> Function() close;

  const _DecisionPanel({required this.sim, required this.index, required this.close});

  @override
  State<_DecisionPanel> createState() => _DecisionPanelState();
}

class _DecisionPanelState extends State<_DecisionPanel> {
  late final SimDecisionDraft _draft = SimDecisionDraft(
    widget.index == null ? null : widget.sim.scenario.decisions[widget.index!],
  );

  Future<void> _save() async {
    final decision = _draft.read();
    if (decision == null) return setState(() {});
    widget.sim.edit(widget.sim.scenario.withDecision(decision, widget.index));
    await widget.close();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.sim, builder: (context, _) => _panel());

  Widget _panel() {
    final index = widget.index;
    final scenario = widget.sim.scenario;
    if (index != null && index >= scenario.decisions.length) {
      return ModernPanel(
        title: 'Edit the Decision',
        close: widget.close,
        children: const [ModernEmpty('This decision is no longer in the period.')],
      );
    }
    return ModernPanel(
      key: const ValueKey('sim_decision_panel'),
      title: index == null ? 'Add a Decision' : 'Edit the Decision',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (_draft.error case final error?) ModernFormError(error),
          if (index != null) const ModernNote('The votes on this decision are cleared.'),
          ModernButton('Save', onPressed: _save),
          if (index != null && scenario.decisions.length > 1)
            ModernButton(
              'Remove Decision',
              secondary: true,
              onPressed: () async {
                widget.sim.edit(widget.sim.scenario.removeDecision(index));
                await widget.close();
              },
            ),
        ],
      ),
      children: [
        ModernField(controller: _draft.question, label: 'Question', hint: 'What is decided'),
        const SizedBox(height: 12),
        ModernPillTabs(
          labels: const ['Binary', 'Scaled', 'Categorical'],
          selected: _draft.kind.index,
          onChanged: (kind) => setState(() => _draft.kind = SimDecisionKind.values[kind]),
        ),
        const SizedBox(height: 12),
        IndexedStack(
          index: _draft.kind.index,
          children: [
            const SizedBox.shrink(),
            ModernFields(
              children: [
                for (final (label, controller) in [
                  ('Minimum', _draft.min),
                  ('Maximum', _draft.max),
                  ('Step', _draft.increment),
                ])
                  ModernField(
                    controller: controller,
                    label: label,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  ),
              ],
            ),
            ModernOptionFields(
              controllers: _draft.options,
              onAdd: () => setState(() => _draft.options.add(TextEditingController())),
              onRemove: (option) {
                setState(() => _draft.options.remove(option));
                WidgetsBinding.instance.addPostFrameCallback((_) => option.dispose());
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks which voting period of the chain to load.
class _PeriodPanel extends StatefulWidget {
  final SimulatorProvider sim;
  final Future<void> Function() close;

  /// Gets what went wrong with the load, or null.
  final ValueChanged<String?> onLoaded;

  const _PeriodPanel({required this.sim, required this.close, required this.onLoaded});

  @override
  State<_PeriodPanel> createState() => _PeriodPanelState();
}

class _PeriodPanelState extends State<_PeriodPanel> {
  List<SimPeriod>? _periods;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_list());
  }

  Future<void> _list() async {
    try {
      final periods = await widget.sim.periods();
      if (mounted) setState(() => _periods = periods);
    } catch (e) {
      if (mounted) setState(() => _error = extractConnectException(e));
    }
  }

  Future<void> _load(SimPeriod period) async {
    widget.onLoaded(await widget.sim.loadPeriod(period.id));
    if (mounted) await widget.close();
  }

  @override
  Widget build(BuildContext context) {
    final periods = _periods;
    return ModernPanel(
      key: const ValueKey('sim_period_panel'),
      title: 'Load a Period',
      close: widget.close,
      children: [
        const ModernGreyText('Fills the scenario with the voters, decisions and revealed votes of a voting period.'),
        if (_error case final error?)
          ModernCardError(error)
        else if (periods == null)
          const ModernSkeletonRows(description: 'Reading the periods…')
        else if (periods.isEmpty)
          const ModernEmpty('No period has decisions yet.')
        else
          for (final period in periods)
            ModernRow(
              key: ValueKey('sim_period_${period.id}'),
              icon: SailSVGAsset.calendar,
              title: 'Period ${period.id}',
              subtitle: '${period.status} · ${plural(period.decisions, 'decision')}',
              onTap: () => _load(period),
            ),
      ],
    );
  }
}
