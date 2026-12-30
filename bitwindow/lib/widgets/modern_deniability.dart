import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/pages/wallet/denial_dialog.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// The sort columns of [compareDenials], with the label of each.
const _sortLabels = {
  'timestamp': 'Date',
  'amount': 'Amount',
  'status': 'Status',
  'hops': 'Hops',
  'next': 'Next Execution',
  'id': 'Denial ID',
  'txid': 'UTXO',
};

String _amount(int sats) => GetIt.I.get<FormatterProvider>().formatSats(sats);

String _hops(int count) => '$count ${count == 1 ? 'hop' : 'hops'}';

bool _runs(UnspentOutput utxo) => switch (denialStatus(utxo)) {
  DenialStatus.ongoing || DenialStatus.paused => true,
  _ => false,
};

String _statusOf(UnspentOutput utxo) => switch (denialStatus(utxo)) {
  DenialStatus.none => 'No deniability',
  DenialStatus.ongoing => 'Active',
  final status => status.label,
};

String? _nextHop(UnspentOutput utxo) =>
    denialStatus(utxo) == DenialStatus.ongoing ? denialNextExecutionLabel(utxo.denialInfo, DateTime.now()) : null;

/// Opens the panel that starts deniability on one UTXO, or on all of [utxos].
Future<void> _showDeny(BuildContext context, {UnspentOutput? utxo, List<UnspentOutput>? utxos}) => ModernColumns.show(
  context,
  id: 'deny_${utxo?.output ?? 'all'}',
  ofWallet: true,
  phonePage: true,
  (context, close) => ModernPanelStack(
    home: (context) => DenyPanel(output: utxo?.output, valueSats: utxo?.valueSats.toInt(), utxos: utxos, close: close),
  ),
);

Future<void> _showCoin(BuildContext context, DeniabilityViewModel model, UnspentOutput utxo, {bool toggle = true}) =>
    ModernColumns.show(
      context,
      id: utxo.output,
      toggle: toggle,
      ofWallet: true,
      phonePage: true,
      (context, close) => DenialPanel(model: model, output: utxo.output, close: close),
    );

/// The Deniability page of the L1 wallet.
class DeniabilityView extends StatefulWidget {
  /// Opens the page in a window of its own. Null leaves out the menu item.
  final SailWindow? newWindow;

  const DeniabilityView({super.key, required this.newWindow});

  @override
  State<DeniabilityView> createState() => _DeniabilityViewState();
}

class _DeniabilityViewState extends State<DeniabilityView> {
  final TextEditingController _query = TextEditingController();
  String _sort = 'timestamp';
  bool _ascending = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _sortBy(String column) => setState(() {
    _ascending = column != _sort || !_ascending;
    _sort = column;
  });

  bool _matches(UnspentOutput utxo, String query) =>
      utxo.output.toLowerCase().contains(query) ||
      _statusOf(utxo).toLowerCase().contains(query) ||
      '${utxo.denialInfo.id}' == query;

  List<SailMenuEntity> _menu() => [
    ...sortMenuItems(_sortLabels, selected: _sort, ascending: _ascending, onSelected: _sortBy),
    if (widget.newWindow case final window?) ...[
      const SailMenuItemDivider(),
      SailMenuItem(
        onSelected: () => GetIt.I.get<WindowProvider>().open(window),
        child: SailText.primary12('Open in a New Window'),
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => _Coins(
    builder: (context, model) {
      final query = _query.text.trim().toLowerCase();
      final coins = [
        for (final utxo in model.utxos)
          if (query.isEmpty || _matches(utxo, query)) utxo,
      ]..sort((a, b) => _ascending ? compareDenials(a, b, _sort) : compareDenials(b, a, _sort));
      final (running, rest) = (coins.where(_runs).toList(), coins.whereNot(_runs).toList());
      final state = model.denyAllState;
      return ModernToolPage(
        title: 'Deniability',
        search: ModernSearch(_query, 'Search output, status, denial ID'),
        menuItems: (context) => _menu(),
        children: (context) => [
          if (model.actionError case final error?) ModernCard(child: ModernCardError(error)),
          if (running.isNotEmpty)
            ModernListSliver(
              title: 'In Progress',
              emptyText: '',
              itemCount: running.length,
              itemBuilder: (context, i) => _CoinRow(utxo: running[i], model: model),
            ),
          ModernListSliver(
            title: 'Your UTXOs',
            trailing: ModernLink(
              'Deny All',
              key: const ValueKey('deny_all'),
              onTap: state.canDeny ? () => _showDeny(context, utxos: model.utxosWithoutDenial) : null,
            ),
            error: model.error('deniability') as String?,
            loadingText: state is DenyAllReading ? state.text : null,
            emptyText: query.isNotEmpty
                ? 'No UTXOs match'
                : state is DenyAllAllDenied
                ? state.text
                : 'No UTXOs available',
            itemCount: rest.length,
            itemBuilder: (context, i) => _CoinRow(utxo: rest[i], model: model),
          ),
        ],
      );
    },
  );
}

/// The Deniability page in a window of its own.
class DeniabilityWindow extends StatelessWidget {
  const DeniabilityWindow({super.key});

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? const DeniabilityTab(newWindowButton: null)
      : const DeniabilityView(newWindow: null);
}

/// The coins that deniability moves next, for the Home page.
class DeniabilityCard extends StatelessWidget {
  static const int maxRows = 4;

  const DeniabilityCard({super.key});

  @override
  Widget build(BuildContext context) => _Coins(
    builder: (context, model) {
      final coins = [...model.utxos.where(_runs), ...model.utxos.whereNot(_runs)];
      final state = model.denyAllState;
      final error = model.actionError ?? model.error('deniability') as String?;
      return ModernCard(
        title: 'Deniability',
        trailing: ModernLink.seeAll(onTap: () async => openWalletSubtab('Deniability')),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ModernCardError(error),
            if (state is DenyAllReading)
              ModernSkeletonRows(description: state.text)
            else if (coins.isEmpty)
              const ModernEmpty('No UTXOs available')
            else
              for (final utxo in coins.take(maxRows)) _CoinRow(utxo: utxo, model: model),
          ],
        ),
      );
    },
  );
}

/// Builds with the coins of the wallet, again when they, the unit or the minute change.
class _Coins extends StatelessWidget {
  final Widget Function(BuildContext context, DeniabilityViewModel model) builder;

  const _Coins({required this.builder});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<DeniabilityViewModel>.reactive(
    viewModelBuilder: DeniabilityViewModel.new,
    onViewModelReady: (model) => WidgetsBinding.instance.addPostFrameCallback((_) => model.postInit()),
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => EachMinute(builder: (context) => builder(context, model)),
    ),
  );
}

class _CoinRow extends StatelessWidget {
  final UnspentOutput utxo;
  final DeniabilityViewModel model;

  const _CoinRow({required this.utxo, required this.model});

  @override
  Widget build(BuildContext context) {
    final info = utxo.denialInfo;
    final status = denialStatus(utxo);
    final running = _runs(utxo);
    final next = _nextHop(utxo);
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(
        context,
        denialMenuItems(
          context,
          utxo,
          onDeny: (_, _) => _showDeny(context, utxo: utxo),
          onCancel: model.cancelDenial,
          onPause: model.pauseDenial,
          onResume: model.resumeDenial,
          onShowDetails: (utxo) => _showCoin(context, model, utxo, toggle: false),
        ),
      ),
      child: ModernRow(
        key: ValueKey('denial_${utxo.output}'),
        icon: running ? SailSVGAsset.eyeOff : SailSVGAsset.coins,
        title: _amount(utxo.valueSats.toInt()),
        subtitle: running
            ? [
                '${info.hopsCompleted} of ${_hops(info.numHops)}',
                if (next != null) 'Next $next',
              ].join(' · ')
            : [
                shortOutput(utxo.output),
                if (utxo.hasReceivedAt()) formatDay(utxo.receivedAt.toDateTime().toLocal()),
              ].join(' · '),
        trailing: switch (status) {
          DenialStatus.none => const ModernAmount('Deny', '', chevron: true),
          _ when running => ModernAmount(
            _statusOf(utxo),
            '${_hops(info.numHops - info.hopsCompleted)} left',
            chevron: true,
          ),
          _ => ModernAmount(_statusOf(utxo), _hops(info.hopsCompleted), chevron: true),
        },
        onTap: () => status == DenialStatus.none ? _showDeny(context, utxo: utxo) : _showCoin(context, model, utxo),
      ),
    );
  }
}

/// One coin with a denial: its state, its hops, and the buttons that control it.
class DenialPanel extends StatelessWidget {
  final DeniabilityViewModel model;
  final String output;
  final Future<void> Function() close;

  const DenialPanel({super.key, required this.model, required this.output, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => EachMinute(
      builder: (context) => ModernPanelStack(home: _home),
    ),
  );

  Widget _home(BuildContext context) {
    final utxo = model.utxos.firstWhereOrNull((utxo) => utxo.output == output);
    if (utxo == null) {
      return ModernPanel(title: 'UTXO', close: close, children: const [ModernEmpty('Not in this wallet')]);
    }
    final info = utxo.denialInfo;
    final txids = denialHopTxids(info);
    final next = _nextHop(utxo);
    final primary = denialPrimaryAction(
      utxo,
      onDeny: (output, valueSats) => ModernPanelStack.of(
        context,
      ).push((context) => DenyPanel(output: output, valueSats: valueSats, close: close)),
      onPause: model.pauseDenial,
      onResume: model.resumeDenial,
    );
    return ModernPanel(
      key: const ValueKey('denial_panel'),
      title: 'Deniability',
      close: close,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.actionError case final error? when ModernPage.of(context)) ModernFormError(error),
          ModernButton(primary.label, onPressed: primary.run),
        ],
      ),
      children: [
        ModernBigValue(_amount(utxo.valueSats.toInt()), detail: _statusOf(utxo)),
        ModernValueRow('Output', shortOutput(output), onTap: () => copyValue(context, 'Output', output)),
        if (utxo.hasReceivedAt()) ModernValueRow('Date', formatTime(utxo.receivedAt.toDateTime().toLocal())),
        if (info.id != 0) ModernValueRow('Denial ID', '${info.id}'),
        ModernValueRow('Completed Hops', '${info.hopsCompleted}'),
        ModernValueRow('Total Hops', '${info.numHops}'),
        if (denialHasScheduledNextExecution(info))
          ModernValueRow(
            'Next Execution',
            [formatTime(info.nextExecutionTime.toDateTime().toLocal()), ?next].join(' · '),
          ),
        if (info.hasCancelTime() && info.cancelReason.isNotEmpty) ModernValueRow('Cancel Reason', info.cancelReason),
        if (txids.isNotEmpty) ...[
          const ModernGroupTitle('Deniability Transactions'),
          for (final txid in txids)
            ModernRow(
              key: ValueKey('hop_$txid'),
              icon: SailSVGAsset.arrowRightLeft,
              title: shortId(txid),
              onTap: () => showTransactionDetails(context, txid),
            ),
        ],
        if (denialCanControl(utxo)) ...[
          const ModernGroupTitle('Other Actions'),
          ModernRow(
            key: const ValueKey('denial_cancel'),
            icon: SailSVGAsset.circleX,
            title: 'Cancel',
            onTap: () => model.cancelDenial(info.id),
          ),
        ],
      ],
    );
  }
}

/// Starts deniability on one UTXO, or on all of [utxos]. It opens its steps on the panel stack around it.
class DenyPanel extends StatefulWidget {
  final String? output;
  final int? valueSats;
  final List<UnspentOutput>? utxos;
  final Future<void> Function() close;

  const DenyPanel({super.key, this.output, this.valueSats, this.utxos, required this.close});

  @override
  State<DenyPanel> createState() => _DenyPanelState();
}

class _DenyPanelState extends State<DenyPanel> {
  late final DenialModel _model = DenialModel(
    output: widget.output,
    valueSats: widget.valueSats,
    utxos: widget.utxos,
  );

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final started = await _model.start();
    if (mounted) {
      return started ? (ModernPanelStack.backOf(context) ?? widget.close)() : null;
    }
    if (_model.errorMessage case final error?) {
      GetIt.I.get<NotificationProvider>().add(
        title: 'Deniability Did Not Start',
        content: error,
        dialogType: DialogType.error,
      );
    }
  }

  Future<void> _open(Widget Function() panel) async => ModernPanelStack.of(context).push(
    (context) => ListenableBuilder(listenable: _model, builder: (context, _) => panel()),
  );

  String get _sizesText {
    final sizes = _model.targetSizes;
    return switch (sizes.length) {
      0 => 'Add',
      1 => _amount(sizes.single),
      final count => '$count sizes',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => ModernPanel(
      key: const ValueKey('deny_panel'),
      title: _model.isBatch ? 'Deny All UTXOs' : 'Deny',
      close: widget.close,
      busy: _model.isProcessing,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_model.errorMessage case final error?) ModernFormError(error),
          ModernButton(_model.actionLabel, onPressed: _model.isProcessing ? null : _start),
        ],
      ),
      children: [
        if (_model.isBatch)
          ModernNote(_model.batchText)
        else
          ModernFactRow(
            icon: SailSVGAsset.coins,
            title: _amount(widget.valueSats!),
            subtitle: shortOutput(widget.output!),
          ),
        const ModernGroupTitle('Send Coins to Yourself'),
        ModernSumRow(
          'Random Delay Up To',
          key: const ValueKey('deny_delay'),
          _delayText(_model.daysController.text, _model.hoursController.text, _model.minutesController.text),
          onTap: () => _open(() => _DelayPanel(model: _model, close: widget.close)),
        ),
        ModernSumRow(
          'Stop After',
          key: const ValueKey('deny_hops'),
          _hops(_model.hops),
          onTap: () => _open(() => _HopsPanel(model: _model, close: widget.close)),
        ),
        ModernSumRow(
          'Target Sizes',
          key: const ValueKey('deny_sizes'),
          _sizesText,
          onTap: () => _open(() => _SizesPanel(model: _model, close: widget.close)),
        ),
        ModernSumRow('Fee per Hop', _amount(DenialDialog.feePerHopSats)),
        ModernSumRow('Total Fee', _amount(_model.totalFeeSats)),
        const ModernGroupTitle('Defaults'),
        ModernChoiceRow(
          key: const ValueKey('deny_normal'),
          icon: SailSVGAsset.clock,
          title: 'Normal',
          subtitle: _defaultText(
            DenialDialog.defaultHops,
            DenialDialog.defaultDays,
            DenialDialog.defaultHours,
            DenialDialog.defaultMinutes,
          ),
          selected: _model.isNormal,
          onTap: _model.setNormalDefaults,
        ),
        ModernChoiceRow(
          key: const ValueKey('deny_paranoid'),
          icon: SailSVGAsset.shield,
          title: 'Paranoid',
          subtitle: _defaultText(
            DenialDialog.paranoidHops,
            DenialDialog.paranoidDays,
            DenialDialog.paranoidHours,
            DenialDialog.paranoidMinutes,
          ),
          selected: _model.isParanoid,
          onTap: _model.setParanoidDefaults,
        ),
      ],
    ),
  );
}

String _defaultText(String hops, String days, String hours, String minutes) =>
    '${_hops(int.parse(hops))}, up to ${_delayText(days, hours, minutes)}';

/// A delay as "2 days 3 hr", with no zero parts.
String _delayText(String days, String hours, String minutes) {
  final [d, h, m] = [
    for (final text in [days, hours, minutes]) int.tryParse(text) ?? 0,
  ];
  final parts = [
    if (d > 0) '$d ${d == 1 ? 'day' : 'days'}',
    if (h > 0) '$h hr',
    if (m > 0) '$m min',
  ];
  return parts.isEmpty ? '0 min' : parts.join(' ');
}

/// One step of [DenyPanel], with a Done button that goes back.
class _StepPanel extends StatelessWidget {
  final String title;
  final Future<void> Function() close;
  final List<Widget> children;

  const _StepPanel({required this.title, required this.close, required this.children});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: title,
    close: close,
    footer: ModernButton('Done', onPressed: ModernPanelStack.of(context).pop),
    children: [ModernFields(children: children)],
  );
}

class _NumberField extends StatelessWidget {
  final String label;
  final TextEditingController controller;

  const _NumberField(this.label, this.controller);

  @override
  Widget build(BuildContext context) => ModernField(
    key: ValueKey('deny_$label'),
    label: label,
    controller: controller,
    hint: '0',
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
  );
}

class _DelayPanel extends StatelessWidget {
  final DenialModel model;
  final Future<void> Function() close;

  const _DelayPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => _StepPanel(
    title: 'Random Delay Up To',
    close: close,
    children: [
      _NumberField('Days', model.daysController),
      _NumberField('Hours', model.hoursController),
      _NumberField('Minutes', model.minutesController),
    ],
  );
}

class _HopsPanel extends StatelessWidget {
  final DenialModel model;
  final Future<void> Function() close;

  const _HopsPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => _StepPanel(
    title: 'Stop After',
    close: close,
    children: [_NumberField('Hops', model.hopsController)],
  );
}

class _SizesPanel extends StatelessWidget {
  final DenialModel model;
  final Future<void> Function() close;

  const _SizesPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => _StepPanel(
    title: 'Target Sizes',
    close: close,
    children: [
      const ModernNote('With at least one UTXO of size:'),
      for (final (i, size) in model.activeTargetSizeControllers.indexed)
        ModernField(
          key: ObjectKey(size),
          label: 'Size ${i + 1}, ${size.unit.symbol}',
          controller: size.text,
          hint: '0',
          keyboardType: TextInputType.numberWithOptions(decimal: size.unit == BitcoinUnit.btc),
          inputFormatters: [AmountInputFormatter(size.unit)],
          trailing: ModernFieldButton(
            icon: SailSVGAsset.x,
            tooltip: 'Remove',
            onTap: () async => model.removeTargetSize(size),
          ),
        ),
      if (model.canAddTargetSize)
        ModernRow(
          key: const ValueKey('deny_add_size'),
          icon: SailSVGAsset.plus,
          title: 'Add Target Size',
          onTap: () async => model.addTargetSize(),
        ),
    ],
  );
}
