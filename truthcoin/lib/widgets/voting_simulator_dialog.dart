import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/simulation.dart';
import 'package:truthcoin/providers/simulator_provider.dart';
import 'package:truthcoin/widgets/option_label_fields.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

const double _nameWidth = 130;
const double _numberWidth = 92;
const double _cellWidth = 112;

/// A category column is wider, for its dropdown.
double _widthOf(SimDecision decision) => decision.kind == SimDecisionKind.category ? 170 : _cellWidth;

/// The dropdown value that casts no vote.
const double simNoVote = -1;

/// [value] with no decimals that say nothing.
String simNumber(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : double.parse(value.toStringAsFixed(4)).toString();

/// A share of all Votecoin, such as "12.50%".
String simPercent(int units) => '${(units / votecoinTotal * 100).toStringAsFixed(2)}%';

/// Reputation kept from a submitted period is in units; it shows as a percentage.
double simShownWeight(SimScenario scenario, SimVoter voter) =>
    scenario.voters.fold<double>(0, (sum, voter) => sum + voter.weight) == votecoinTotal
    ? voter.weight / votecoinTotal * 100
    : voter.weight;

/// [scenario] with [weight] for the voter at [index], in the numbers of [simShownWeight].
SimScenario withShownWeight(SimScenario scenario, int index, double weight) => SimScenario(
  voters: [
    for (final (k, other) in scenario.voters.indexed)
      other.copyWith(weight: k == index ? weight : simShownWeight(scenario, other)),
  ],
  decisions: scenario.decisions,
  votes: scenario.votes,
);

/// The answers of a menu to [decision]: Yes, No and 0.5, or the options of a category.
Map<double, String> simVoteOptions(SimDecision decision) => {
  simNoVote: '–',
  if (decision.kind == SimDecisionKind.category) ...{
    for (final (index, label) in decision.options.indexed) index.toDouble(): label,
    decision.inconclusive: 'Inconclusive',
  } else ...{
    for (final answer in simAnswers.nonNulls) answer: simNumber(answer),
  },
};

/// The words of [vote] on [decision].
String simVoteLabel(SimDecision decision, double? vote) => vote == null
    ? '–'
    : decision.kind == SimDecisionKind.category
    ? simVoteOptions(decision)[vote] ?? simNumber(vote)
    : simNumber(vote);

/// Loads the scenario of [text] in [sim]. Returns why [text] holds none, or null.
String? loadScenarioText(SimulatorProvider sim, String text) {
  try {
    sim.load(SimScenario.fromJson(jsonDecode(text) as Map<String, dynamic>));
    return null;
  } on FormatException catch (e) {
    return 'The clipboard holds no scenario: ${e.message}';
  } on TypeError {
    return 'The clipboard holds no scenario';
  }
}

/// The name of [period] in a list.
String simPeriodLabel(SimPeriod period) =>
    'Period ${period.id} · ${period.status} · ${period.decisions} decision${period.decisions == 1 ? '' : 's'}';

Future<void> showVotingSimulator(BuildContext context) =>
    showThemedDialog<void>(context: context, builder: (context) => const VotingSimulatorDialog());

/// Edits a made-up voting period and shows what the node resolves it to.
class VotingSimulatorDialog extends StatefulWidget {
  const VotingSimulatorDialog({super.key});

  @override
  State<VotingSimulatorDialog> createState() => _VotingSimulatorDialogState();
}

class _VotingSimulatorDialogState extends State<VotingSimulatorDialog> {
  final SimulatorProvider sim = GetIt.I.get<SimulatorProvider>();
  String? notice;
  bool revealShown = false;

  @override
  void initState() {
    super.initState();
    if (sim.result == null) unawaited(sim.run());
  }

  Future<void> _loadPeriod() async {
    final period = await showThemedDialog<int>(
      context: context,
      builder: (context) => _PeriodDialog(sim: sim),
    );
    if (period == null) return;
    final problem = await sim.loadPeriod(period);
    if (mounted) setState(() => notice = problem);
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final problem = loadScenarioText(sim, text);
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

        final period = math.max(1, sim.rounds.length);
        final resolved = sim.result?.scores.length == scenario.voters.length;

        return SailDialog(
          title: 'Vote Simulator · Period $period',
          actions: [
            if (sim.canGoBack)
              SailButton(
                plainLabel: true,
                label: 'Back to Period ${period - 1}',
                variant: ButtonVariant.secondary,
                onPressed: () async => sim.back(),
              ),
            if (!sim.unsupported)
              SailButton(
                plainLabel: true,
                label: 'Submit Period $period',
                disabled: !resolved || !sim.hasVotes,
                onPressed: () async => sim.nextPeriod(),
              ),
          ],
          subtitle: 'Click a cell to change a vote. Submit keeps the new reputation for the next period. Nothing is sent to the chain.',
          maxWidth: 1160,
          maxHeight: 760,
          withCloseButton: true,
          child: SingleChildScrollView(
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (notice case final notice?) SailInlineError(notice),
                if (sim.unsupported)
                  SailText.primary13('This node cannot simulate votes. Update the Truthcoin node.')
                else ...[
                  _Matrix(
                    sim: sim,
                    onEditDecision: _editDecision,
                    onLoadPeriod: _loadPeriod,
                    showReveal: revealShown,
                    menuItems: () => [
                      if (!revealShown && scenario.voters.every((voter) => voter.revealHeight == 1))
                        menuItem('Set Reveal Blocks', () => setState(() => revealShown = true)),
                      menuItem(
                        'Copy Scenario',
                        () => unawaited(Clipboard.setData(ClipboardData(text: jsonEncode(scenario.toJson())))),
                      ),
                      menuItem('Paste Scenario', () => unawaited(_paste())),
                      menuItem('Start Over', sim.startOver),
                    ],
                  ),
                  if (sim.error case final error?) SailInlineError(error),
                  if (simUnresolvedNote(scenario, sim.result) case final note?) SailText.secondary12(note),
                  if (sim.rounds.length > 1) SimRounds(scenario: scenario, rounds: sim.rounds),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The vote matrix: a row per voter, a column per decision, and the outcome below.
class _Matrix extends StatelessWidget {
  final SimulatorProvider sim;
  final void Function([int? index]) onEditDecision;
  final Future<void> Function() onLoadPeriod;
  final bool showReveal;
  final List<SailMenuEntity> Function() menuItems;

  const _Matrix({
    required this.sim,
    required this.onEditDecision,
    required this.onLoadPeriod,
    required this.showReveal,
    required this.menuItems,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final scenario = sim.scenario;
    final units = scenario.units;
    final result = sim.result;
    final outcomes = result != null && result.decisions.length == scenario.decisions.length ? result.decisions : null;
    final scores = result != null && result.scores.length == scenario.voters.length ? result.scores : null;
    final reveal = showReveal || scenario.voters.any((voter) => voter.revealHeight != 1);
    final firstScores = result != null && result.firstScores.length == scenario.voters.length
        ? result.firstScores
        : null;
    final means = outcomes != null && outcomes.any((outcome) => outcome.weightedMean != null);

    Widget head(String label, double width) => SizedBox(width: width, child: SailText.secondary12(label));

    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: SailStyleValues.padding08,
          children: [
            SailButton(
              plainLabel: true,
              label: 'Add Voter',
              variant: ButtonVariant.secondary,
              small: true,
              onPressed: () async => sim.edit(scenario.addVoter(SimVoter('Voter ${scenario.voters.length + 1}', 10))),
            ),
            SailButton(
              plainLabel: true,
              label: 'Add Decision',
              variant: ButtonVariant.secondary,
              small: true,
              onPressed: () async => onEditDecision(),
            ),
            _MenuButton(
              label: 'Presets',
              items: () => [
                for (final (name, preset) in simPresets)
                  menuItem(name, () => sim.load(preset([for (final voter in scenario.voters) voter.name]))),
              ],
            ),
            _MenuButton(
              label: 'Fill',
              items: () => [
                if (sim.lastVotes case final last?) menuItem('Same as Last Period', () => sim.fill(last)),
                for (final (name, rows) in simFills)
                  menuItem(name, () => sim.fill(rows(scenario.voters.length, math.Random()))),
                menuItem('Clear Votes', sim.clearVotes),
              ],
            ),
            SailButton(
              plainLabel: true,
              label: 'Load Period',
              variant: ButtonVariant.secondary,
              small: true,
              onPressed: onLoadPeriod,
            ),
            SailRowMenuButton(items: menuItems),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SailColumn(
            spacing: SailStyleValues.padding08,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: SailStyleValues.padding08,
                children: [
                  head('Voter', _nameWidth),
                  head('Reputation %', _numberWidth),
                  if (reveal) head('Reveal Block', _numberWidth),
                  for (final (j, decision) in scenario.decisions.indexed)
                    SizedBox(
                      width: _widthOf(decision),
                      child: Row(
                        children: [
                          Expanded(
                            child: SailTooltip(
                              message: decision.question,
                              child: SailText.primary12(decision.question, bold: true),
                            ),
                          ),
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
                  head('After', _numberWidth),
                  head('Change', _numberWidth),
                  if (firstScores != null)
                    SizedBox(
                      width: _numberWidth,
                      child: SailTooltip(
                        message: 'Where the voter sits on the main axis of disagreement. Voters far apart voted against each other.',
                        child: SailText.secondary12('Score'),
                      ),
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
                        text: simNumber(double.parse(simShownWeight(scenario, voter).toStringAsFixed(2))),
                        hint: 'Share',
                        number: true,
                        onChanged: (text) {
                          final weight = double.tryParse(text);
                          if (weight == null || weight <= 0) return;
                          sim.edit(withShownWeight(scenario, i, weight));
                        },
                      ),
                    ),
                    if (reveal)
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
                        width: _widthOf(decision),
                        child: _VoteCell(
                          key: ValueKey('vote-$i-$j'),
                          decision: decision,
                          value: scenario.votes[i][j],
                          outcome: outcomes?[j],
                          onChanged: (value) => sim.edit(scenario.withVote(i, j, value)),
                        ),
                      ),
                    if (scores case final scores?)
                      ..._change(theme, scores[i])
                    else
                      ..._change(theme, (units[i], units[i])),
                    if (firstScores != null)
                      SizedBox(width: _numberWidth, child: SailText.secondary12(firstScores[i].toStringAsFixed(3))),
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
              Row(
                spacing: SailStyleValues.padding08,
                children: [
                  SizedBox(
                    width: _nameWidth + (reveal ? 2 : 1) * (_numberWidth + SailStyleValues.padding08),
                    child: SailText.primary13('Outcome', bold: true),
                  ),
                  for (final (j, decision) in scenario.decisions.indexed)
                    SizedBox(
                      width: _widthOf(decision),
                      child: Center(
                        child: SailText.primary13(
                          outcomes == null ? '–' : simOutcomeLabel(decision, outcomes[j]),
                          bold: true,
                        ),
                      ),
                    ),
                  if (result != null)
                    SailTooltip(
                      message: 'Share of reputation that voted the outcome, averaged over the decisions.',
                      child: SailText.secondary12('Certainty ${(result.certainty * 100).toStringAsFixed(1)}%'),
                    ),
                ],
              ),
              if (outcomes != null && means)
                Row(
                  spacing: SailStyleValues.padding08,
                  children: [
                    SizedBox(
                      width: _nameWidth + (reveal ? 2 : 1) * (_numberWidth + SailStyleValues.padding08),
                      child: SailText.secondary12('Yes Share, by New Reputation'),
                    ),
                    for (final (j, decision) in scenario.decisions.indexed)
                      SizedBox(
                        width: _widthOf(decision),
                        child: Center(child: SailText.secondary12(simYesShare(decision, outcomes[j]))),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The reputation after the period and how far it moved.
  List<Widget> _change(SailThemeData theme, (int, int) score) {
    final (before, after) = score;
    final change = after - before;
    return [
      SizedBox(width: _numberWidth, child: SailText.primary13(simPercent(after))),
      SizedBox(
        width: _numberWidth,
        child: SailText.primary13(
          '${change > 0 ? '+' : ''}${(change / votecoinTotal * 100).toStringAsFixed(2)}%',
          color: change > 0
              ? theme.colors.success
              : change < 0
              ? theme.colors.error
              : theme.colors.textSecondary,
          bold: true,
        ),
      ),
    ];
  }
}

/// A button that opens a menu under itself.
class _MenuButton extends StatelessWidget {
  final String label;
  final List<SailMenuEntity> Function() items;

  const _MenuButton({required this.label, required this.items});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      plainLabel: true,
      label: label,
      variant: ButtonVariant.secondary,
      small: true,
      onPressed: () async {
        final box = context.findRenderObject()! as RenderBox;
        final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
        // Not awaited: the button would spin for as long as the menu is open.
        unawaited(
          showSailMenu(
            context: context,
            preferredAnchorPoint: box.localToGlobal(box.size.bottomLeft(const Offset(0, 4)), ancestor: overlay),
            menu: SailMenu(items: items()),
          ),
        );
      },
    );
  }
}

/// The answers a click on a binary cell steps through; null casts no vote.
const simAnswers = <double?>[1, 0, 0.5, null];

/// The vote of one voter on one decision.
class _VoteCell extends StatelessWidget {
  final SimDecision decision;
  final double? value;
  final SimOutcome? outcome;
  final ValueChanged<double?> onChanged;

  const _VoteCell({
    super.key,
    required this.decision,
    required this.value,
    required this.outcome,
    required this.onChanged,
  });

  bool get _lost {
    final (value, outcome) = (this.value, this.outcome);
    return value != null && outcome != null && decision.lostTo(value, outcome);
  }

  @override
  Widget build(BuildContext context) {
    if (decision.kind == SimDecisionKind.scaled) {
      return _Field(
        text: value == null ? '' : simNumber(value!),
        hint: '${simNumber(decision.min)} to ${simNumber(decision.max)}',
        number: true,
        onChanged: (text) => onChanged(double.tryParse(text)),
      );
    }

    if (decision.kind == SimDecisionKind.category) {
      return SailDropdownButton<double>(
        value: value ?? simNoVote,
        items: [
          for (final MapEntry(key: answer, value: label) in simVoteOptions(decision).entries)
            SailDropdownItem<double>(value: answer, label: label),
        ],
        onChanged: (answer) => onChanged(answer == null || answer == simNoVote ? null : answer),
      );
    }

    final theme = SailTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(simAnswers[(simAnswers.indexOf(value) + 1) % simAnswers.length]),
        child: Container(
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colors.formField,
            border: Border.all(color: theme.colors.divider),
            borderRadius: theme.chrome.radiusSmall,
          ),
          child: SailText.primary13(
            simVoteLabel(decision, value),
            bold: true,
            color: _lost
                ? theme.colors.error
                : value == null
                ? theme.colors.textSecondary
                : null,
          ),
        ),
      ),
    );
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

/// The share of reputation behind Yes on a binary decision.
String simYesShare(SimDecision decision, SimOutcome outcome) {
  final mean = outcome.weightedMean;
  if (decision.kind != SimDecisionKind.binary || mean == null || !outcome.hadVotes) return '';
  return '${(mean * 100).toStringAsFixed(1)}%';
}

/// Says why a binary decision came out at 0.5, when one did.
String? simUnresolvedNote(SimScenario scenario, SimResult? result) {
  if (result == null || result.decisions.length != scenario.decisions.length) return null;
  final unresolved = [
    for (final (j, outcome) in result.decisions.indexed)
      if (scenario.decisions[j].kind == SimDecisionKind.binary && outcome.hadVotes && outcome.outcome == 0.5) j,
  ];
  if (unresolved.isEmpty) return null;
  final low = (50 - result.catchTolerance * 50).round();
  return 'A Yes/No decision resolves to 0.5 while $low% to ${100 - low}% of reputation votes Yes. '
      'When the voters split both ways inside that range, the decision moves no reputation.';
}

/// What a decision resolved to, in one word.
String simOutcomeLabel(SimDecision decision, SimOutcome outcome) {
  if (!outcome.hadVotes) return 'No votes';
  switch (decision.kind) {
    case SimDecisionKind.binary:
    case SimDecisionKind.scaled:
      return simNumber(outcome.outcome);
    case SimDecisionKind.category:
      final winner = outcome.categoricalWinner;
      if (winner == null) return 'Tied';
      return winner < decision.options.length ? decision.options[winner] : 'Inconcl.';
  }
}

/// Reputation of each voter at the start of each round.
class SimRounds extends StatelessWidget {
  final SimScenario scenario;
  final List<List<int>> rounds;

  /// Shows the title over the chart.
  final bool titled;

  const SimRounds({super.key, required this.scenario, required this.rounds, this.titled = true});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final palette = theme.colors.chartPalette;
    Color colorOf(int i) => palette[i % palette.length];

    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (titled) SailText.primary13('Reputation at the Start of Each Period', bold: true),
        SizedBox(
          height: 160,
          width: double.infinity,
          child: CustomPaint(
            painter: _RoundsPainter(
              rounds: rounds,
              colors: [for (var i = 0; i < scenario.voters.length; i++) colorOf(i)],
              grid: theme.colors.divider,
              label: SailStyleValues.twelve.copyWith(color: theme.colors.textSecondary),
            ),
          ),
        ),
        Wrap(
          spacing: SailStyleValues.padding16,
          children: [
            for (final (i, voter) in scenario.voters.indexed)
              SailText.primary12(
                i < rounds.last.length ? '${voter.name} ${simPercent(rounds.last[i])}' : voter.name,
                color: colorOf(i),
              ),
          ],
        ),
      ],
    );
  }
}

class _RoundsPainter extends CustomPainter {
  final List<List<int>> rounds;
  final List<Color> colors;
  final Color grid;
  final TextStyle label;

  _RoundsPainter({required this.rounds, required this.colors, required this.grid, required this.label});

  void _text(Canvas canvas, String text, Offset Function(Size size) at) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at(painter.size));
  }

  @override
  void paint(Canvas canvas, Size full) {
    const left = 44.0;
    const bottom = 20.0;
    final size = Size(full.width - left - 12, full.height - bottom - 8);
    final top = rounds.expand((round) => round).fold<int>(1, math.max).toDouble();

    canvas.translate(left, 8);
    for (final share in [0.0, 0.5, 1.0]) {
      final y = size.height * (1 - share);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = grid);
      _text(
        canvas,
        '${(top * share / votecoinTotal * 100).round()}%',
        (text) => Offset(-text.width - 8, y - text.height / 2),
      );
    }
    for (var r = 0; r < rounds.length; r++) {
      final x = size.width * r / (rounds.length - 1);
      _text(canvas, '${r + 1}', (text) => Offset(x - text.width / 2, size.height + 6));
    }

    for (final (i, color) in colors.indexed) {
      final path = Path();
      for (final (r, round) in rounds.indexed) {
        if (i >= round.length) continue;
        final x = size.width * r / (rounds.length - 1);
        // Equal reputations would hide each other, so each line sits a little apart.
        final y = size.height * (1 - round[i] / top) + (i - (colors.length - 1) / 2) * 4;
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
  final SimulatorProvider sim;

  const _PeriodDialog({required this.sim});

  @override
  State<_PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<_PeriodDialog> {
  List<SimPeriod>? periods;
  String? error;
  int? picked;

  @override
  void initState() {
    super.initState();
    unawaited(_list());
  }

  Future<void> _list() async {
    try {
      final found = await widget.sim.periods();
      if (!mounted) return;
      setState(() {
        periods = found;
        picked = found.firstOrNull?.id;
      });
    } catch (e) {
      if (mounted) setState(() => error = extractConnectException(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final periods = this.periods;

    return SailDialog(
      title: 'Load a Period',
      subtitle: 'Fills the scenario with the voters, decisions and revealed votes of a voting period.',
      maxWidth: 420,
      error: error,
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
          disabled: picked == null,
          onPressed: () async => Navigator.of(context).pop(picked),
        ),
      ],
      child: periods == null
          ? SailText.secondary13(error == null ? 'Reading the periods…' : '')
          : periods.isEmpty
          ? SailText.secondary13('No period has decisions yet.')
          : SailDropdownButton<int>(
              value: picked,
              items: [
                for (final period in periods)
                  SailDropdownItem<int>(
                    value: period.id,
                    label: simPeriodLabel(period),
                  ),
              ],
              onChanged: (id) => setState(() => picked = id),
            ),
    );
  }
}

/// The form of a decision: a new one, or an edit of [old].
class SimDecisionDraft {
  final SimDecision? old;

  SimDecisionDraft(this.old);

  late SimDecisionKind kind = old?.kind ?? SimDecisionKind.binary;
  late final question = TextEditingController(text: old?.question ?? '');
  late final min = TextEditingController(text: simNumber(old?.min ?? 0));
  late final max = TextEditingController(text: simNumber(old?.kind == SimDecisionKind.scaled ? old!.max : 100));
  late final increment = TextEditingController(text: simNumber(old?.increment ?? 1));
  late final options = [
    for (final label in old?.options ?? const <String>[]) TextEditingController(text: label),
    for (var i = old?.options.length ?? 0; i < 2; i++) TextEditingController(),
  ];
  String? error;

  /// The decision of the form, or null with [error] set.
  SimDecision? read() {
    error = null;
    final text = question.text.trim().isEmpty ? 'Decision' : question.text.trim();
    switch (kind) {
      case SimDecisionKind.binary:
        return SimDecision.binary(text);
      case SimDecisionKind.scaled:
        final low = double.tryParse(min.text);
        final high = double.tryParse(max.text);
        final step = double.tryParse(increment.text);
        if (low == null || high == null || step == null || low >= high || step <= 0) {
          error = 'The range needs a minimum below its maximum and a step above 0';
          return null;
        }
        return SimDecision.scaled(text, min: low, max: high, increment: step);
      case SimDecisionKind.category:
        final labels = optionLabelsOf(options);
        if (labels.length < 2) {
          error = 'A categorical decision needs at least 2 options';
          return null;
        }
        return SimDecision.category(text, labels);
    }
  }

  void dispose() {
    for (final controller in [question, min, max, increment, ...options]) {
      controller.dispose();
    }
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
  late final draft = SimDecisionDraft(old);

  void _save() {
    final decision = draft.read();
    if (decision == null) return setState(() {});
    Navigator.of(context).pop(decision);
  }

  @override
  Widget build(BuildContext context) {
    return SailDialog(
      title: old == null ? 'Add a Decision' : 'Edit the Decision',
      subtitle: old == null ? null : 'The votes on this decision are cleared.',
      maxWidth: 480,
      error: draft.error,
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
          SailTextField(controller: draft.question, label: 'Question', hintText: 'What is decided'),
          Segments<SimDecisionKind>(
            items: const [
              (SimDecisionKind.binary, 'Binary'),
              (SimDecisionKind.scaled, 'Scaled'),
              (SimDecisionKind.category, 'Categorical'),
            ],
            value: draft.kind,
            onChanged: (next) => setState(() => draft.kind = next),
          ),
          // Sized to the tallest kind, so the dialog keeps its height.
          IndexedStack(
            index: draft.kind.index,
            children: [
              const SizedBox.shrink(),
              Row(
                spacing: SailStyleValues.padding08,
                children: [
                  for (final (label, controller) in [
                    ('Minimum', draft.min),
                    ('Maximum', draft.max),
                    ('Step', draft.increment),
                  ])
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
              OptionLabelFields(
                controllers: draft.options,
                onAdd: () => setState(() => draft.options.add(TextEditingController())),
                onRemove: (label) {
                  setState(() => draft.options.remove(label));
                  WidgetsBinding.instance.addPostFrameCallback((_) => label.dispose());
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }
}
