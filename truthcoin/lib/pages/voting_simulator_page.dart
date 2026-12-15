import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/providers/simulator_provider.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

const double _nameWidth = 130;
const double _numberWidth = 76;
const double _cellWidth = 190;

/// The dropdown value that casts no vote.
const double _noVote = -1;

String _number(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : double.parse(value.toStringAsFixed(4)).toString();

String _percent(int units) => '${(units / votecoinTotal * 100).toStringAsFixed(2)}%';

/// Edits a made-up voting period and shows what the node resolves it to.
@RoutePage()
class VotingSimulatorPage extends StatefulWidget {
  const VotingSimulatorPage({super.key});

  @override
  State<VotingSimulatorPage> createState() => _VotingSimulatorPageState();
}

class _VotingSimulatorPageState extends State<VotingSimulatorPage> {
  final SimulatorProvider sim = GetIt.I.get<SimulatorProvider>();
  String? notice;

  @override
  void initState() {
    super.initState();
    if (sim.result == null) unawaited(sim.run());
  }

  Future<void> _loadPeriod() async {
    final period = await showThemedDialog<int>(context: context, builder: (context) => const _PeriodDialog());
    if (period == null) return;
    final problem = await sim.loadPeriod(period);
    if (mounted) setState(() => notice = problem);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    String? problem;
    try {
      sim.load(SimScenario.fromJson(jsonDecode(text) as Map<String, dynamic>));
    } on FormatException catch (e) {
      problem = 'The clipboard holds no scenario: ${e.message}';
    } on TypeError {
      problem = 'The clipboard holds no scenario';
    }
    if (mounted) setState(() => notice = problem);
  }

  Future<void> _editDecision([int? index]) async {
    final decision = await showThemedDialog<SimDecision>(
      context: context,
      builder: (context) => _DecisionDialog(decision: index == null ? null : sim.scenario.decisions[index]),
    );
    if (decision != null) sim.edit(sim.scenario.withDecision(decision, index));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: sim,
      builder: (context, _) {
        final scenario = sim.scenario;
        final result = sim.result;

        return QtPage(
          child: SingleChildScrollView(
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              children: [
                PageHeadCard(
                  title: 'Voting simulator',
                  subtitle: 'Make up a voting period and see how the node resolves it. Nothing is sent to the chain.',
                  stats: [
                    HeadStat(
                      label: 'Certainty',
                      value: result == null ? '–' : '${(result.certainty * 100).toStringAsFixed(1)}%',
                      caption: 'reputation behind the outcomes',
                    ),
                    HeadStat(label: 'Voters', value: '${scenario.voters.length}', caption: 'share all reputation'),
                    HeadStat(label: 'Decisions', value: '${scenario.decisions.length}', caption: 'in this period'),
                    HeadStat(
                      label: 'Round',
                      value: '${math.max(1, sim.rounds.length)}',
                      caption: 'reputation carries over',
                    ),
                  ],
                  menuItems: () => [
                    for (final (name, preset) in simPresets) menuItem(name, () => sim.load(preset)),
                    menuItem('Load a period…', () => unawaited(_loadPeriod())),
                    menuItem(
                      'Copy scenario',
                      () => unawaited(Clipboard.setData(ClipboardData(text: jsonEncode(scenario.toJson())))),
                    ),
                    menuItem('Paste scenario', () => unawaited(_paste())),
                  ],
                ),
                if (notice case final notice?) SailInlineError(notice),
                if (sim.unsupported)
                  const SailCard(
                    title: 'This node cannot simulate votes',
                    subtitle: 'Update the Truthcoin node to a version that has vote_simulate.',
                    child: SizedBox(),
                  )
                else ...[
                  _ScenarioCard(sim: sim, onEditDecision: _editDecision),
                  if (sim.error case final error?) SailInlineError(error),
                  if (result != null && result.decisions.length == scenario.decisions.length)
                    _OutcomesCard(scenario: scenario, result: result),
                  if (result != null && result.scores.length == scenario.voters.length)
                    _ReputationCard(scenario: scenario, result: result, onNext: sim.nextPeriod),
                  if (sim.rounds.length > 1) _RoundsCard(scenario: scenario, rounds: sim.rounds),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The grid: a row per voter and a column per decision.
class _ScenarioCard extends StatelessWidget {
  final SimulatorProvider sim;
  final void Function([int? index]) onEditDecision;

  const _ScenarioCard({required this.sim, required this.onEditDecision});

  @override
  Widget build(BuildContext context) {
    final scenario = sim.scenario;
    final units = scenario.units;

    Widget head(String label, double width) => SizedBox(width: width, child: SailText.secondary12(label));

    return SailCard(
      title: 'Scenario',
      subtitle: 'Weight sets the share of reputation. A lower reveal block reveals first. An empty cell casts no vote.',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: SailStyleValues.padding08,
              children: [
                head('Voter', _nameWidth),
                head('Weight', _numberWidth),
                head('Share', _numberWidth),
                head('Reveal', _numberWidth),
                for (final (j, decision) in scenario.decisions.indexed)
                  SizedBox(
                    width: _cellWidth,
                    child: Row(
                      children: [
                        Expanded(child: SailText.primary13(decision.question, bold: true)),
                        SailRowMenuButton(
                          items: () => [
                            menuItem('Edit', () => onEditDecision(j)),
                            if (scenario.decisions.length > 1)
                              menuItem('Remove', () => sim.edit(scenario.removeDecision(j))),
                          ],
                        ),
                      ],
                    ),
                  ),
                SailButton(
                  plainLabel: true,
                  label: 'Add decision',
                  variant: ButtonVariant.secondary,
                  small: true,
                  onPressed: () async => onEditDecision(),
                ),
              ],
            ),
            for (final (i, voter) in scenario.voters.indexed)
              Row(
                spacing: SailStyleValues.padding08,
                children: [
                  SizedBox(
                    width: _nameWidth,
                    child: _Field(
                      text: voter.name,
                      hint: 'Name',
                      onChanged: (name) => sim.edit(scenario.withVoter(i, voter.copyWith(name: name))),
                    ),
                  ),
                  SizedBox(
                    width: _numberWidth,
                    child: _Field(
                      text: _number(voter.weight),
                      hint: 'Weight',
                      number: true,
                      onChanged: (text) {
                        final weight = double.tryParse(text);
                        if (weight != null && weight > 0) {
                          sim.edit(scenario.withVoter(i, voter.copyWith(weight: weight)));
                        }
                      },
                    ),
                  ),
                  SizedBox(width: _numberWidth, child: SailText.secondary13(_percent(units[i]))),
                  SizedBox(
                    width: _numberWidth,
                    child: _Field(
                      text: '${voter.revealHeight}',
                      hint: 'Block',
                      number: true,
                      onChanged: (text) {
                        final height = int.tryParse(text);
                        if (height != null && height >= 0) {
                          sim.edit(scenario.withVoter(i, voter.copyWith(revealHeight: height)));
                        }
                      },
                    ),
                  ),
                  for (final (j, decision) in scenario.decisions.indexed)
                    SizedBox(
                      width: _cellWidth,
                      child: _VoteCell(
                        decision: decision,
                        value: scenario.votes[i][j],
                        onChanged: (value) => sim.edit(scenario.withVote(i, j, value)),
                      ),
                    ),
                  if (scenario.voters.length > 1)
                    SailButton(
                      plainLabel: true,
                      label: 'Remove',
                      variant: ButtonVariant.ghost,
                      small: true,
                      onPressed: () async => sim.edit(scenario.removeVoter(i)),
                    ),
                ],
              ),
            SailButton(
              plainLabel: true,
              label: 'Add voter',
              variant: ButtonVariant.secondary,
              small: true,
              onPressed: () async => sim.edit(scenario.addVoter(SimVoter('Voter ${scenario.voters.length + 1}', 10))),
            ),
          ],
        ),
      ),
    );
  }
}

/// The vote of one voter on one decision.
class _VoteCell extends StatelessWidget {
  final SimDecision decision;
  final double? value;
  final ValueChanged<double?> onChanged;

  const _VoteCell({required this.decision, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    switch (decision.kind) {
      case SimDecisionKind.binary:
        // A second tap on the picked answer takes it away.
        return Segments<double>(
          items: const [(1.0, 'Yes'), (0.0, 'No'), (0.5, 'Inconcl.')],
          value: value,
          onChanged: (answer) => onChanged(answer == value ? null : answer),
        );
      case SimDecisionKind.scaled:
        return _Field(
          text: value == null ? '' : _number(value!),
          hint: '${_number(decision.min)} to ${_number(decision.max)}',
          number: true,
          onChanged: (text) => onChanged(double.tryParse(text)),
        );
      case SimDecisionKind.category:
        return SailDropdownButton<double>(
          value: value ?? _noVote,
          items: [
            const SailDropdownItem<double>(value: _noVote, label: 'No vote'),
            for (final (index, label) in decision.options.indexed)
              SailDropdownItem<double>(value: index.toDouble(), label: label),
            SailDropdownItem<double>(value: decision.inconclusive, label: 'Inconclusive'),
          ],
          onChanged: (answer) => onChanged(answer == null || answer == _noVote ? null : answer),
        );
    }
  }
}

/// A small text field that follows the text it is given.
class _Field extends StatefulWidget {
  final String text;
  final String hint;
  final bool number;
  final ValueChanged<String> onChanged;

  const _Field({required this.text, required this.hint, required this.onChanged, this.number = false});

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late final TextEditingController controller = TextEditingController(text: widget.text);

  bool _same(String a, String b) => widget.number ? double.tryParse(a) == double.tryParse(b) : a == b;

  @override
  void didUpdateWidget(_Field old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text && !_same(widget.text, controller.text)) controller.text = widget.text;
  }

  @override
  Widget build(BuildContext context) {
    return SailTextField(
      controller: controller,
      hintText: widget.hint,
      size: TextFieldSize.small,
      textFieldType: widget.number ? TextFieldType.number : TextFieldType.text,
      onChanged: widget.onChanged,
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

String _outcomeLabel(SimDecision decision, SimOutcome outcome) {
  if (!outcome.hadVotes) return 'No votes';
  switch (decision.kind) {
    case SimDecisionKind.binary:
      return outcome.outcome == 1
          ? 'Yes'
          : outcome.outcome == 0
          ? 'No'
          : 'Unresolved';
    case SimDecisionKind.scaled:
      return _number(outcome.outcome);
    case SimDecisionKind.category:
      final winner = outcome.categoricalWinner;
      if (winner == null) return 'Tied';
      return winner < decision.options.length ? decision.options[winner] : 'Inconclusive';
  }
}

/// What each decision resolved to, with how the reputation voted.
class _OutcomesCard extends StatelessWidget {
  final SimScenario scenario;
  final SimResult result;

  const _OutcomesCard({required this.scenario, required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final units = scenario.units;
    final loadings = result.firstLoading.length == scenario.decisions.length ? result.firstLoading : null;

    return SailCard(
      title: 'Outcomes',
      subtitle: 'The bar splits all reputation by answer: yes, no, inconclusive, and no vote.',
      child: SailColumn(
        spacing: SailStyleValues.padding10,
        children: [
          for (final (j, decision) in scenario.decisions.indexed)
            Row(
              spacing: SailStyleValues.padding12,
              children: [
                Expanded(flex: 3, child: SailText.primary13(decision.question)),
                SizedBox(
                  width: 110,
                  child: SailText.primary13(_outcomeLabel(decision, result.decisions[j]), bold: true),
                ),
                Expanded(
                  flex: 4,
                  child: _SplitBar(
                    parts: decision.kind == SimDecisionKind.binary
                        ? [
                            (_weight(units, j, (vote) => vote == 1), theme.colors.success),
                            (_weight(units, j, (vote) => vote == 0), theme.colors.error),
                            (_weight(units, j, (vote) => vote == 0.5), theme.colors.warning),
                          ]
                        : [(_weight(units, j, (vote) => vote != null), theme.colors.primary)],
                  ),
                ),
                if (loadings != null)
                  SizedBox(
                    width: 110,
                    child: SailText.secondary12('loading ${loadings[j].toStringAsFixed(3)}'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Units of the voters whose vote on decision [j] passes [test].
  int _weight(List<int> units, int j, bool Function(double? vote) test) {
    var sum = 0;
    for (final (i, row) in scenario.votes.indexed) {
      if (test(row[j])) sum += units[i];
    }
    return sum;
  }
}

/// A bar of all Votecoin, with a coloured part per (units, colour).
class _SplitBar extends StatelessWidget {
  final List<(int, Color)> parts;

  const _SplitBar({required this.parts});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final rest = votecoinTotal - parts.fold<int>(0, (sum, part) => sum + part.$1);

    return ClipRRect(
      borderRadius: theme.chrome.radiusSmall,
      child: SizedBox(
        height: 10,
        child: Row(
          children: [
            for (final (units, color) in parts)
              if (units > 0)
                Expanded(
                  flex: units,
                  child: ColoredBox(color: color, child: const SizedBox.expand()),
                ),
            if (rest > 0)
              Expanded(
                flex: rest,
                child: ColoredBox(color: theme.colors.formField, child: const SizedBox.expand()),
              ),
          ],
        ),
      ),
    );
  }
}

/// The reputation of each voter before and after the period.
class _ReputationCard extends StatelessWidget {
  final SimScenario scenario;
  final SimResult result;
  final VoidCallback onNext;

  const _ReputationCard({required this.scenario, required this.result, required this.onNext});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return SailCard(
      title: 'Reputation',
      subtitle: 'Voters that matched the outcomes take reputation from those that did not.',
      widgetHeaderEnd: SailButton(
        plainLabel: true,
        label: 'Next period',
        variant: ButtonVariant.secondary,
        small: true,
        onPressed: () async => onNext(),
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding10,
        children: [
          for (final (i, voter) in scenario.voters.indexed)
            Builder(
              builder: (context) {
                final (before, after) = result.scores[i];
                final change = after - before;
                final color = change > 0
                    ? theme.colors.success
                    : change < 0
                    ? theme.colors.error
                    : theme.colors.textSecondary;

                return Row(
                  spacing: SailStyleValues.padding12,
                  children: [
                    SizedBox(width: _nameWidth, child: SailText.primary13(voter.name)),
                    SizedBox(
                      width: 150,
                      child: SailText.secondary13('${_percent(before)} → ${_percent(after)}'),
                    ),
                    SizedBox(
                      width: 80,
                      child: SailText.primary13(
                        '${change > 0 ? '+' : ''}${(change / votecoinTotal * 100).toStringAsFixed(2)}%',
                        color: color,
                        bold: true,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        spacing: 2,
                        children: [
                          _SplitBar(parts: [(before, theme.colors.textSecondary)]),
                          _SplitBar(parts: [(after, color)]),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Reputation of each voter at the start of each round.
class _RoundsCard extends StatelessWidget {
  final SimScenario scenario;
  final List<List<int>> rounds;

  const _RoundsCard({required this.scenario, required this.rounds});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final palette = [
      theme.colors.primary,
      theme.colors.success,
      theme.colors.error,
      theme.colors.orange,
      theme.colors.info,
      theme.colors.warning,
    ];
    Color colorOf(int i) => palette[i % palette.length];

    return SailCard(
      title: 'Reputation by round',
      subtitle: 'Each point is the reputation a voter starts a round with.',
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        children: [
          SizedBox(
            height: 160,
            width: double.infinity,
            child: CustomPaint(
              painter: _RoundsPainter(
                rounds: rounds,
                colors: [for (var i = 0; i < scenario.voters.length; i++) colorOf(i)],
                grid: theme.colors.divider,
              ),
            ),
          ),
          Wrap(
            spacing: SailStyleValues.padding16,
            children: [
              for (final (i, voter) in scenario.voters.indexed) SailText.primary12(voter.name, color: colorOf(i)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundsPainter extends CustomPainter {
  final List<List<int>> rounds;
  final List<Color> colors;
  final Color grid;

  _RoundsPainter({required this.rounds, required this.colors, required this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    final top = rounds.expand((round) => round).fold<int>(1, math.max).toDouble();
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = grid);

    for (final (i, color) in colors.indexed) {
      final path = Path();
      for (final (r, round) in rounds.indexed) {
        if (i >= round.length) continue;
        final x = size.width * r / (rounds.length - 1);
        final y = size.height * (1 - round[i] / top);
        r == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
        canvas.drawCircle(Offset(x, y), 3, Paint()..color = color);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_RoundsPainter old) => old.rounds != rounds || old.colors != colors;
}

/// Asks which voting period of the chain to load.
class _PeriodDialog extends StatefulWidget {
  const _PeriodDialog();

  @override
  State<_PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<_PeriodDialog> {
  final TextEditingController controller = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return SailDialog(
      title: 'Load a period',
      subtitle: 'Fills the scenario with the voters, decisions and revealed votes of a voting period.',
      maxWidth: 420,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(
          plainLabel: true,
          label: 'Load',
          onPressed: () async => Navigator.of(context).pop(int.tryParse(controller.text.trim())),
        ),
      ],
      child: SailTextField(
        controller: controller,
        label: 'Period',
        hintText: 'Period number',
        textFieldType: TextFieldType.number,
      ),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}

/// Adds a decision, or edits [decision].
class _DecisionDialog extends StatefulWidget {
  final SimDecision? decision;

  const _DecisionDialog({this.decision});

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  late final SimDecision? old = widget.decision;
  late SimDecisionKind kind = old?.kind ?? SimDecisionKind.binary;
  late final question = TextEditingController(text: old?.question ?? '');
  late final min = TextEditingController(text: _number(old?.min ?? 0));
  late final max = TextEditingController(text: _number(old?.kind == SimDecisionKind.scaled ? old!.max : 100));
  late final increment = TextEditingController(text: _number(old?.increment ?? 1));
  late final options = TextEditingController(text: old?.options.join(', ') ?? '');
  String? error;

  void _save() {
    final text = question.text.trim().isEmpty ? 'Decision' : question.text.trim();
    switch (kind) {
      case SimDecisionKind.binary:
        return Navigator.of(context).pop(SimDecision.binary(text));
      case SimDecisionKind.scaled:
        final low = double.tryParse(min.text);
        final high = double.tryParse(max.text);
        final step = double.tryParse(increment.text);
        if (low == null || high == null || step == null || low >= high || step <= 0) {
          return setState(() => error = 'The range needs a minimum below its maximum and a step above 0');
        }
        return Navigator.of(context).pop(SimDecision.scaled(text, min: low, max: high, increment: step));
      case SimDecisionKind.category:
        final labels = [
          for (final label in options.text.split(','))
            if (label.trim().isNotEmpty) label.trim(),
        ];
        if (labels.length < 2) return setState(() => error = 'A choice needs at least 2 options');
        return Navigator.of(context).pop(SimDecision.category(text, labels));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SailDialog(
      title: old == null ? 'Add a decision' : 'Edit the decision',
      subtitle: old == null ? null : 'The votes on this decision are cleared.',
      maxWidth: 480,
      error: error,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(plainLabel: true, label: 'Save', onPressed: () async => _save()),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(controller: question, label: 'Question', hintText: 'What is decided'),
          Segments<SimDecisionKind>(
            items: const [
              (SimDecisionKind.binary, 'Yes or no'),
              (SimDecisionKind.scaled, 'Number'),
              (SimDecisionKind.category, 'Choice'),
            ],
            value: kind,
            onChanged: (next) => setState(() => kind = next),
          ),
          if (kind == SimDecisionKind.scaled)
            Row(
              spacing: SailStyleValues.padding08,
              children: [
                for (final (label, controller) in [('Minimum', min), ('Maximum', max), ('Step', increment)])
                  Expanded(
                    child: SailTextField(
                      controller: controller,
                      label: label,
                      hintText: label,
                      textFieldType: TextFieldType.number,
                    ),
                  ),
              ],
            ),
          if (kind == SimDecisionKind.category)
            SailTextField(controller: options, label: 'Options', hintText: 'Red, Green, Blue'),
        ],
      ),
    );
  }

  @override
  void dispose() {
    for (final controller in [question, min, max, increment, options]) {
      controller.dispose();
    }
    super.dispose();
  }
}
