import 'package:bitassets/pages/tabs/amm_page.dart';
import 'package:bitassets/routing/router.dart';
import 'package:bitassets/widgets/asset_format.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';

String _number(String text) => switch (int.tryParse(text)) {
  final amount? => formatWithThousandSpacers(amount),
  null => text,
};

/// The panel that swaps one asset for another.
class SwapPanel extends StatelessWidget {
  final AmmSwapViewModel model;

  /// The page under the panel, which shows the result after the panel closes.
  final BuildContext page;
  final Future<void> Function() close;

  const SwapPanel({super.key, required this.model, required this.page, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, model.amountSpendController]),
    builder: (context, _) => ModernPanel(
      title: 'Swap',
      close: close,
      busy: model.swapLoading,
      menuItems: () => [
        SailMenuItem(onSelected: model.swapAssets, child: SailText.primary13('Swap Direction')),
        SailMenuItem(
          onSelected: () async {
            await ModernPage.leave(context, close);
            await GetIt.I.get<ChainNavigator>().openTab(const AmmTabRoute());
          },
          child: SailText.primary13('Liquidity Pools'),
        ),
      ],
      footer: SwapFooter(model: model, page: page),
      children: [SwapFields(model: model)],
    ),
  );
}

/// The error and the button of a swap.
class SwapFooter extends StatelessWidget {
  final AmmSwapViewModel model;
  final BuildContext page;

  const SwapFooter({super.key, required this.model, required this.page});

  @override
  Widget build(BuildContext context) {
    final noPool = model.priceInfo == noPoolText ? noPoolText : null;
    final error = noPool ?? model.priceError ?? model.swapError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ModernFormError(error),
        ModernButton(
          'Swap',
          loading: model.swapLoading,
          onPressed: model.canSwap ? () => model.executeSwap(page) : null,
        ),
      ],
    );
  }
}

/// What the user pays and receives, and the terms of the swap.
class SwapFields extends StatelessWidget {
  final AmmSwapViewModel model;

  const SwapFields({super.key, required this.model});

  List<SailMenuEntity> _assets(String selected, ValueChanged<String?> onSelected) => [
    for (final option in model.assetOptions)
      SailMenuItem(
        onSelected: () => onSelected(option.value),
        child: SailText.primary13(option.label ?? option.value, bold: option.value == selected),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final rate = model.rate;
    final fee = model.feeEstimate;
    final least = model.minimumReceived;
    final spend = assetUnit(model.assetSpend);
    final oneSpend = isNativeAsset(model.assetSpend) ? activeTicker.subunitSingular : spend;
    final receive = assetUnit(model.assetReceive);
    final estimate = model.amountReceiveController.text;
    final phone = SailStyleValues.phoneLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phone) ...[
          _BigAmount(
            controller: model.amountSpendController,
            unit: spend,
            menu: () => _assets(model.assetSpend, model.setAssetSpend),
          ),
          Builder(
            builder: (context) => ModernSumRow(
              'You Receive',
              estimate.isEmpty ? receive : '~${_number(estimate)} $receive',
              onTap: () => openRowMenu(context, _assets(model.assetReceive, model.setAssetReceive)),
            ),
          ),
        ] else ...[
          Stack(
            alignment: Alignment.center,
            children: [
              Column(
                spacing: 8,
                children: [
                  _SwapBox(
                    key: const ValueKey('swap_spend'),
                    asset: model.assetSpend,
                    caption: 'You Pay',
                    menu: () => _assets(model.assetSpend, model.setAssetSpend),
                    value: _AmountInput(controller: model.amountSpendController),
                  ),
                  _SwapBox(
                    key: const ValueKey('swap_receive'),
                    asset: model.assetReceive,
                    caption: 'You Receive',
                    menu: () => _assets(model.assetReceive, model.setAssetReceive),
                    value: ModernText(estimate.isEmpty ? '0' : '~${_number(estimate)}', align: TextAlign.end),
                  ),
                ],
              ),
              _TurnButton(onTap: model.swapAssets),
            ],
          ),
          const SizedBox(height: 8),
        ],
        ModernSumRow('Rate', rate == null ? '—' : '1 $oneSpend = ${rate.toStringAsFixed(6)} $receive'),
        ModernSumRow('Swap Fee', fee == null ? '0.3%' : '0.3% · ~${formatWithThousandSpacers(fee)} $spend'),
        ModernSumRow('Least You Receive', least == null ? '—' : '~${_number(least)} $receive'),
        Builder(
          builder: (context) => ModernSumRow(
            'Slippage',
            '${model.slippageTolerance}%',
            onTap: () => openRowMenu(context, [
              for (final choice in slippageChoices)
                SailMenuItem(
                  onSelected: () => model.setSlippage(choice),
                  child: SailText.primary13('$choice%', bold: choice == model.slippageTolerance),
                ),
            ]),
          ),
        ),
      ],
    );
  }
}

/// One side of a swap: its asset, which a tap changes, and its amount.
class _SwapBox extends StatelessWidget {
  final String asset;
  final String caption;
  final List<SailMenuEntity> Function() menu;
  final Widget value;

  const _SwapBox({
    super.key,
    required this.asset,
    required this.caption,
    required this.menu,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final native = isNativeAsset(asset);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(14)),
      child: Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: SailTappable(
                onTap: () => openRowMenu(context, menu()),
                borderRadius: BorderRadius.circular(12),
                child: Row(
                  spacing: 12,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: colors.backgroundSecondary),
                      child: SailSVG.fromAsset(assetIcon(asset), width: 18, height: 18, color: colors.text),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ModernText(assetName(asset)),
                          ModernText(
                            native ? '$caption · ${assetUnit(asset)}' : caption,
                            size: 14,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 96, child: value),
            SailTappable(
              onTap: () => openRowMenu(context, menu()),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SailSVG.fromAsset(
                  SailSVGAsset.chevronDown,
                  width: 14,
                  height: 14,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The amount of the paid asset, in a box or as the large value of a phone.
class _AmountInput extends StatelessWidget {
  final TextEditingController controller;
  final bool big;

  const _AmountInput({required this.controller, this.big = false});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(Color color) => TextStyle(
      fontSize: big ? 34 : 16,
      height: 1.25,
      fontWeight: big ? SailStyleValues.boldWeight : null,
      color: color,
      fontFamily: theme.chrome.textFamily(),
    );
    return TextField(
      key: const ValueKey('swap_amount'),
      controller: controller,
      textAlign: big ? TextAlign.center : TextAlign.end,
      keyboardType: TextInputType.number,
      cursorColor: theme.colors.text,
      style: style(theme.colors.text),
      decoration: InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        hintText: '0',
        hintStyle: style(theme.colors.textSecondary),
      ),
    );
  }
}

class _BigAmount extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final List<SailMenuEntity> Function() menu;

  const _BigAmount({required this.controller, required this.unit, required this.menu});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        spacing: 6,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                IntrinsicWidth(child: _AmountInput(controller: controller, big: true)),
                Builder(
                  builder: (context) => SailTappable(
                    key: const ValueKey('swap_spend'),
                    onTap: () => openRowMenu(context, menu()),
                    borderRadius: BorderRadius.circular(12),
                    child: Row(
                      spacing: 8,
                      children: [
                        ModernText(unit, size: 34, bold: true),
                        SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 16, height: 16, color: colors.textSecondary),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          ModernText('You Pay', color: colors.textSecondary),
        ],
      ),
    );
  }
}

class _TurnButton extends StatelessWidget {
  final VoidCallback onTap;

  const _TurnButton({required this.onTap});

  @override
  Widget build(BuildContext context) => ModernRoundButton(
    key: const ValueKey('swap_turn'),
    icon: SailSVGAsset.arrowDownUp,
    tooltip: 'Swap Direction',
    size: 32,
    iconSize: 14,
    onTap: () async => onTap(),
  );
}
