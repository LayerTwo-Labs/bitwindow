import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The top of a Home page: the balance and its USD value, notes, and the round actions. A tap on the balance flips the two values.
class ModernHero extends StatefulWidget {
  /// In BTC. Null shows [placeholder] and no USD value.
  final double? balance;
  final String placeholder;
  final bool loading;
  final String loadingText;
  final String? error;

  /// The USD value of the balance, such as "$93.72". Null shows only the balance, with no flip.
  final String? usd;

  /// The parts of the line under the balance, such as "0.0600,0000 ECX unconfirmed".
  final List<String> notes;
  final Widget actions;

  /// Shows under the round actions.
  final Widget? footer;

  const ModernHero({
    super.key,
    required this.balance,
    this.placeholder = '-',
    this.loading = false,
    this.loadingText = 'Syncing wallet..',
    this.error,
    this.usd,
    this.notes = const [],
    required this.actions,
    this.footer,
  });

  @override
  State<ModernHero> createState() => _ModernHeroState();
}

class _ModernHeroState extends State<ModernHero> {
  bool _flipped = false;

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final grey = SailTheme.of(context).colors.textSecondary;
    final phone = SailStyleValues.phoneLayout(context);
    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) {
        final balance = switch (widget.balance) {
          final btc? => formatter.formatBTC(btc),
          null => null,
        };
        final usd = widget.usd;
        final flip = balance != null && usd != null;
        // The skeleton hides the zero.
        final big = flip
            ? (_flipped ? usd : balance)
            : balance ?? (widget.loading ? formatter.formatBTC(0) : widget.placeholder);
        final lines = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: phone ? 53 : 60,
              child: SailSkeletonizer(
                enabled: widget.loading,
                description: widget.loadingText,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ModernText(big, key: const ValueKey('home_balance'), size: phone ? 42 : 48, bold: true),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 20),
              child: flip
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(child: ModernText(_flipped ? balance : usd, color: grey)),
                        const SizedBox(width: 6),
                        RotatedBox(
                          quarterTurns: 1,
                          child: SailSVG.fromAsset(SailSVGAsset.arrowRightLeft, width: 12, height: 12, color: grey),
                        ),
                      ],
                    )
                  : null,
            ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: modernGap),
            SailTooltip(
              message: widget.error == null ? '' : 'Could not read the balance: ${widget.error}',
              child: flip
                  ? SelectionContainer.disabled(
                      child: SailTappable(
                        key: const ValueKey('home_flip'),
                        hoverColor: SailColorScheme.transparent,
                        onTap: () async => setState(() => _flipped = !_flipped),
                        child: lines,
                      ),
                    )
                  : lines,
            ),
            if (widget.notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final (i, note) in widget.notes.indexed)
                    ModernText(
                      i == widget.notes.length - 1 ? note : '$note  ·  ',
                      size: 14,
                      maxLines: 3,
                      align: TextAlign.center,
                      color: grey,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 28),
            widget.actions,
            SizedBox(height: widget.footer == null ? 28 - modernGap : 28),
            ?widget.footer,
          ],
        );
      },
    );
  }
}
