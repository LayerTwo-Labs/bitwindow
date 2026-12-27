import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/market_creation.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/pages/market_creation_page.dart';
import 'package:truthcoin/widgets/modern/modern_option_fields.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';

const TextInputType _decimal = TextInputType.numberWithOptions(decimal: true);
const List<TextInputFormatter> _decimals = [AmountInputFormatter(BitcoinUnit.btc)];

/// The Create market page: the form, and a panel with the cost.
class CreationView extends StatefulWidget {
  final MarketCreationViewModel model;

  const CreationView({super.key, required this.model});

  @override
  State<CreationView> createState() => _CreationViewState();
}

class _CreationViewState extends State<CreationView> {
  bool _opened = false;

  /// The decision of the last editor panel.
  NewDecisionDraft? _edited;

  MarketCreationViewModel get _model => widget.model;

  void _openOnce(BuildContext context) {
    if (_opened) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && roomForPanel(context)) unawaited(_showPreview(context));
    });
  }

  Future<void> _showPreview(BuildContext context) => ModernColumns.show(
    context,
    (_, close) => _PreviewPanel(model: _model, page: this.context, close: close),
    id: 'preview',
    toggle: false,
    phonePage: true,
  );

  Future<void> _showDecision(BuildContext context, NewDecisionDraft draft, {bool adds = false}) {
    _edited = draft;
    return ModernColumns.show(
      context,
      (_, close) => _DecisionPanel(
        key: ObjectKey(draft),
        model: _model,
        draft: draft,
        adds: adds,
        close: close,
        onDone: () => roomForPanel(context) ? _showPreview(context) : close(),
      ),
      phonePage: true,
    );
  }

  void _remove(BuildContext context, NewDecisionDraft draft) {
    if (draft == _edited && roomForPanel(context)) unawaited(_showPreview(context));
    _model.removeNewDecision(draft);
  }

  @override
  Widget build(BuildContext context) => QtPage(
    child: ModernToolPage(
      title: 'Create a Market',
      onBack: () => AutoRouter.of(context).maybePop(),
      actions: (context) => [
        ModernRoundButton(
          key: const ValueKey('creation_preview'),
          icon: SailSVGAsset.eye,
          tooltip: 'Preview',
          onTap: () => _showPreview(context),
        ),
      ],
      children: (context) {
        _openOnce(context);
        return [
          _QuestionCard(model: _model),
          _DecisionsCard(
            model: _model,
            onAdd: () => _showDecision(context, _model.blankDecision(), adds: true),
            onEdit: (draft) => _showDecision(context, draft),
            onRemove: (draft) => _remove(context, draft),
          ),
          _LiquidityCard(model: _model),
          const _NextStepsCard(),
          if (!roomForPanel(context)) ModernButton('Preview', onPressed: () => _showPreview(context)),
        ];
      },
    ),
  );
}

class _QuestionCard extends StatelessWidget {
  final MarketCreationViewModel model;

  const _QuestionCard({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Question',
    child: ModernFields(
      children: [
        const ModernGreyText('A market needs a question, one or more decisions, and a liquidity subsidy.'),
        ModernField(
          key: const ValueKey('creation_title'),
          controller: model.titleController,
          label: 'Title',
          hint: questionHint,
          onChanged: (_) => model.onFormChanged(),
        ),
        ModernField(
          key: const ValueKey('creation_text'),
          controller: model.descriptionController,
          label: 'Resolution Text',
          hint: resolutionHint,
          lines: 3,
          onChanged: (_) => model.onFormChanged(),
        ),
      ],
    ),
  );
}

/// The decisions of the market, and the row that adds one.
class _DecisionsCard extends StatelessWidget {
  final MarketCreationViewModel model;
  final Future<void> Function() onAdd;
  final Future<void> Function(NewDecisionDraft draft) onEdit;
  final ValueChanged<NewDecisionDraft> onRemove;

  const _DecisionsCard({required this.model, required this.onAdd, required this.onEdit, required this.onRemove});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Decisions',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final slot in model.existingDecisions) _slotRow(slot),
        for (final draft in model.usedNewDecisions) _draftRow(draft),
        for (final error in [model.slotError, model.periodsError, model.outcomeError].nonNulls) ModernCardError(error),
        ModernRow(
          key: const ValueKey('add_decision'),
          icon: SailSVGAsset.plus,
          title: 'Add New Decision',
          subtitle: model.canAddDecision
              ? 'Existing or new, yes/no, options or a range'
              : 'A market holds at most $maxOutcomes outcomes',
          onTap: model.canAddDecision ? onAdd : null,
        ),
      ],
    ),
  );

  Widget _slotRow(SlotListItem slot) => ModernFactRow(
    icon: SailSVGAsset.badgeCheck,
    title: 'Slot ${slot.slotIdHex}',
    subtitle: 'Period ${slot.periodIndex} · ${model.slotLabel(slot)}',
    trailing: ModernFieldButton(
      key: ValueKey('remove_existing_decision_${slot.slotIdHex}'),
      icon: SailSVGAsset.x,
      tooltip: 'Remove',
      onTap: () async => model.removeExistingDecision(slot.slotIdHex),
    ),
  );

  Widget _draftRow(NewDecisionDraft draft) {
    final header = draft.header.text.trim();
    return ModernRow(
      key: ObjectKey(draft),
      icon: SailSVGAsset.badgeCheck,
      title: header.isEmpty ? 'New Decision' : header,
      titleLines: 2,
      subtitle: draft.error ?? '${draft.type.label} · Period ${draft.periodIndex}',
      trailing: ModernFieldButton(
        icon: SailSVGAsset.x,
        tooltip: 'Remove',
        onTap: () async => onRemove(draft),
      ),
      onTap: () => onEdit(draft),
    );
  }
}

class _LiquidityCard extends StatelessWidget {
  final MarketCreationViewModel model;

  const _LiquidityCard({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Liquidity and Fee',
    child: ModernFields(
      children: [
        ModernFieldPair(
          children: [
            model.liquidityMethod == LiquidityMethod.initialLiquidity
                ? ModernField(
                    key: const ValueKey('creation_liquidity'),
                    controller: model.liquidityController,
                    label: 'Initial Liquidity (${activeTicker.subunit})',
                    hint: '100000',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => model.onLiquidityInputChanged(),
                  )
                : ModernField(
                    key: const ValueKey('creation_beta'),
                    controller: model.betaController,
                    label: 'Liquidity β',
                    hint: '7.0',
                    keyboardType: _decimal,
                    inputFormatters: _decimals,
                    onChanged: (_) => model.onLiquidityInputChanged(),
                  ),
            ModernField(
              key: const ValueKey('creation_fee'),
              controller: model.tradingFeeController,
              label: 'Trading Fee (%)',
              hint: '0.5',
              keyboardType: _decimal,
              inputFormatters: _decimals,
              onChanged: (_) => model.onFormChanged(),
            ),
          ],
        ),
        (SailStyleValues.phoneLayout(context) ? ModernFields.new : ModernFieldPair.new)(
          children: [
            ModernSelect<LiquidityMethod>(
              key: const ValueKey('creation_method'),
              label: 'Method',
              options: {for (final method in LiquidityMethod.values) method: method.label},
              selected: model.liquidityMethod,
              onChanged: model.setLiquidityMethod,
            ),
            ModernSelect<double>(
              key: const ValueKey('creation_presets'),
              label: 'Fee Presets',
              options: {for (final preset in feePresets) preset: '$preset%'},
              selected: model.tradingFeePercent,
              onChanged: model.setTradingFee,
            ),
          ],
        ),
        ModernGreyText(model.liquidityMethod.help),
      ],
    ),
  );
}

class _NextStepsCard extends StatelessWidget {
  const _NextStepsCard();

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'What Happens Next',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final (i, step) in marketNextSteps.indexed)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              ModernText('${i + 1}', color: SailTheme.of(context).colors.textSecondary),
              Expanded(child: ModernText(step, maxLines: 3)),
            ],
          ),
      ],
    ),
  );
}

/// The market as the form gives it, its cost, and Create market. [page] is the page under the panel.
class _PreviewPanel extends StatelessWidget {
  final MarketCreationViewModel model;
  final BuildContext page;
  final Future<void> Function() close;

  const _PreviewPanel({required this.model, required this.page, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(
    home: (context) {
      final formatter = GetIt.I.get<FormatterProvider>();
      return ListenableBuilder(
        listenable: Listenable.merge([model, formatter]),
        builder: (context, _) {
          final title = model.titleController.text.trim();
          final beta = model.liquidityMethod == LiquidityMethod.beta;
          final preview = model.liquidityPreview;
          final needsCost = beta && preview == null;
          String sats(int? value) => value == null ? noValue : formatter.formatSats(value);
          return ModernPanel(
            key: const ValueKey('preview_panel'),
            title: 'Preview',
            close: close,
            locked: model.isCreating,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (model.createError case final error?) ModernFormError(error),
                if (needsCost) ...[
                  const ModernNote(calculateFirst),
                  const SizedBox(height: 8),
                  ModernButton(
                    'Calculate Cost',
                    onPressed: model.hasDimensions ? model.calculateLiquidityPreview : null,
                  ),
                ] else
                  ModernButton(
                    'Create Market',
                    loading: model.isCreating,
                    onPressed: model.canCreate
                        ? () => model.create(
                            context,
                            page: page,
                            closePanel: () async {
                              if (context.mounted) await close();
                            },
                          )
                        : null,
                  ),
              ],
            ),
            children: [
              ModernFactRow(
                icon: SailSVGAsset.scale,
                title: title.isEmpty ? noQuestion : title,
                titleLines: 4,
                subtitle: model.previewMeta,
              ),
              ModernValueRow('Liquidity Subsidy', sats(model.subsidySats)),
              if (beta) ModernValueRow('Locked in the Market', sats(preview?.minTreasurySats)),
              ModernValueRow('Outcomes', model.hasDimensions ? '${model.outcomeCount}' : noValue),
              ModernValueRow('Decision Listing', sats(model.listingFeeSats)),
              ModernValueRow('Network Fee', model.networkFeeRate),
              ModernValueRow('Total Before Network Fee', sats(model.totalCostSats)),
            ],
          );
        },
      );
    },
  );
}

/// The form of one new decision. [adds] offers the claimed decisions too.
class _DecisionPanel extends StatelessWidget {
  final MarketCreationViewModel model;
  final NewDecisionDraft draft;
  final bool adds;
  final Future<void> Function() close;
  final Future<void> Function() onDone;

  const _DecisionPanel({
    super.key,
    required this.model,
    required this.draft,
    required this.adds,
    required this.close,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final error = draft.isBlank ? null : draft.error;
      return ModernPanel(
        key: const ValueKey('decision_panel'),
        title: adds ? 'Add Decision' : 'New Decision',
        close: close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ModernFormError(error),
            ModernButton('Done', onPressed: draft.isBlank || error != null ? null : onDone),
          ],
        ),
        children: [
          if (adds) ...[_existing(), const ModernGroupTitle('New Decision')],
          ModernFields(
            children: [
              ModernSelect<int>(
                key: const ValueKey('decision_period'),
                label: 'Period',
                options: {for (final period in model.periods) period.periodIndex: period.label},
                selected: draft.periodIndex,
                hint: model.isLoadingPeriods ? 'Periods load' : 'Pick a period',
                error: model.periodsError,
                onChanged: model.periods.isEmpty ? null : (period) => model.setDecisionPeriod(draft, period),
              ),
              ModernSelect<NewDecisionType>(
                key: const ValueKey('decision_type'),
                label: 'Type',
                options: {for (final type in NewDecisionType.values) type: type.label},
                selected: draft.type,
                onChanged: (type) => model.setDecisionType(draft, type),
              ),
              _field('Header', draft.header, 'Decision-specific question'),
              ...switch (draft.type) {
                NewDecisionType.binary => [
                  _field('Option 0 Label', draft.option0Label, 'No / False'),
                  _field('Option 1 Label', draft.option1Label, 'Yes / True'),
                ],
                NewDecisionType.scaled => [
                  ModernFieldPair(
                    children: [_field('Min', draft.min, '0'), _field('Max', draft.max, '1')],
                  ),
                  _field('Increment', draft.increment, '1'),
                ],
                NewDecisionType.category => [
                  ModernLabelled(
                    label: 'Option Labels',
                    child: ModernOptionFields(
                      controllers: draft.optionLabels,
                      onAdd: () => model.addOptionLabel(draft),
                      onRemove: (label) => model.removeOptionLabel(draft, label),
                      onChanged: model.onDecisionChanged,
                    ),
                  ),
                ],
              },
            ],
          ),
        ],
      );
    },
  );

  Widget _existing() => ModernSelect<String>(
    key: const ValueKey('existing_decision'),
    label: 'Add Existing Decision',
    options: {for (final slot in model.addableSlots) slot.slotIdHex: '${slot.slotIdHex} · ${model.slotLabel(slot)}'},
    selected: null,
    hint: model.isLoadingSlots ? 'Decisions load' : 'Select',
    onChanged: model.canAddDecision && model.addableSlots.isNotEmpty
        ? (id) {
            model.addExistingDecision(id);
            unawaited(onDone());
          }
        : null,
  );

  Widget _field(String label, TextEditingController controller, String hint) => ModernField(
    key: ValueKey('decision_$label'),
    controller: controller,
    label: label,
    hint: hint,
    onChanged: (_) => model.onDecisionChanged(),
  );
}
