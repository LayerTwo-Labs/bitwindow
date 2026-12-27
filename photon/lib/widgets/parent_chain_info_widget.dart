import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class ParentChainInfoWidget extends StatelessWidget {
  const ParentChainInfoWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<ParentChainInfoViewModel>.reactive(
      viewModelBuilder: () => ParentChainInfoViewModel(),
      builder: (context, model, child) {
        if (!SailTheme.of(context).isClassic) {
          return _ModernParentChainInfo(model: model);
        }
        final theme = SailTheme.of(context);

        return SailCard(
          title: 'Parent Chain Info',
          widgetHeaderEnd: SailButton(
            label: 'Refresh',
            variant: ButtonVariant.secondary,
            small: true,
            onPressed: model.refresh,
            loading: model.isRefreshing,
          ),
          child: model.errorMessage != null
              ? SailText.primary13(model.errorMessage!, color: theme.colors.error)
              : SailColumn(
                  spacing: SailStyleValues.padding08,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoRow(
                      label: 'Mainchain Tip Hash',
                      value: model.mainchainTipHash ?? '-',
                      loading: model.mainchainTipHash == null,
                      selectable: true,
                    ),
                    _InfoRow(
                      label: 'Mainchain Tip Height',
                      value: model.mainchainTipHeight?.toString() ?? '-',
                      loading: model.mainchainTipHeight == null,
                    ),
                    _InfoRow(
                      label: 'Sidechain Wealth',
                      value: model.sidechainWealthFormatted,
                      loading: model.sidechainWealth == null,
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _ModernParentChainInfo extends StatelessWidget {
  final ParentChainInfoViewModel model;

  const _ModernParentChainInfo({required this.model});

  @override
  Widget build(BuildContext context) {
    final hash = model.mainchainTipHash;
    final height = model.mainchainTipHeight;
    return ModernCard(
      title: 'Parent Chain Info',
      trailing: ModernRoundButton(
        icon: SailSVGAsset.refreshCw,
        tooltip: 'Refresh',
        onCard: true,
        onTap: model.refresh,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.errorMessage case final error?)
            ModernCardError(error)
          else ...[
            ModernSumRow(
              'Mainchain Tip Hash',
              hash == null ? '—' : shortId(hash),
              chevron: false,
              onTap: hash == null ? null : () => copyValue(context, 'Mainchain Tip Hash', hash),
            ),
            ModernSumRow('Mainchain Tip Height', height == null ? '—' : formatWithThousandSpacers(height)),
            ModernSumRow('Sidechain Wealth', model.sidechainWealth == null ? '—' : model.sidechainWealthFormatted),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool loading;
  final bool selectable;

  const _InfoRow({
    required this.label,
    required this.value,
    this.loading = false,
    this.selectable = false,
  });

  @override
  Widget build(BuildContext context) {
    return SailRow(
      spacing: SailStyleValues.padding08,
      children: [
        SailText.secondary13('$label:'),
        Expanded(
          child: SailSkeletonizer(
            enabled: loading,
            description: 'Loading...',
            child: selectable ? SailSelectableText(value, monospace: true) : SailText.primary13(value, monospace: true),
          ),
        ),
      ],
    );
  }
}

class ParentChainInfoViewModel extends BaseViewModel {
  PhotonRPC get _rpc => GetIt.I.get<PhotonRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  String? mainchainTipHash;
  int? mainchainTipHeight;
  double? sidechainWealth;
  String? errorMessage;
  bool isRefreshing = false;

  String get sidechainWealthFormatted {
    if (sidechainWealth == null) return '-';
    return GetIt.I.get<FormatterProvider>().formatBTC(sidechainWealth!);
  }

  ParentChainInfoViewModel() {
    _fetchInfo();
  }

  Future<void> _fetchInfo() async {
    try {
      errorMessage = null;

      final hashFuture = _rpc.getBestMainchainBlockHash();
      final wealthFuture = _rpc.getSidechainWealth();
      final blockchainInfoFuture = _orchestrator.getMainchainBlockchainInfo();

      final results = await Future.wait([hashFuture, wealthFuture, blockchainInfoFuture]);

      mainchainTipHash = results[0] as String?;
      sidechainWealth = results[1] as double?;
      mainchainTipHeight = (results[2] as GetMainchainBlockchainInfoResponse?)?.blocks;

      notifyListeners();
    } catch (e) {
      errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    isRefreshing = true;
    notifyListeners();

    try {
      await _fetchInfo();
    } finally {
      isRefreshing = false;
      notifyListeners();
    }
  }
}
