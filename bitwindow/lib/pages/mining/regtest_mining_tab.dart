import 'dart:async';

import 'package:bitwindow/pages/mining/mining_parts.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/widgets/modern_mining.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Regtest mining: the user is the only miner.
class RegtestMiningTab extends StatefulWidget {
  const RegtestMiningTab({super.key});

  @override
  State<RegtestMiningTab> createState() => _RegtestMiningTabState();
}

class _RegtestMiningTabState extends State<RegtestMiningTab> {
  RegtestMiningProvider get _miner => GetIt.I.get<RegtestMiningProvider>();
  late final AutoMineInterval _interval = AutoMineInterval(_miner);

  @override
  void dispose() {
    _interval.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return const RegtestMiningView();
    }
    return ListenableBuilder(
      listenable: _miner,
      builder: (context, _) {
        final miner = _miner;
        return SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailStrip(
              lead: const MiningStripLead(
                title: 'Regtest',
                subtitle: 'You are in regtest mode, so you are the only miner.',
              ),
              stats: [MiningStat(label: 'Blocks Found', value: '${miner.blocksFound}')],
              actions: [
                SailButton(
                  label: 'Find Next Block',
                  loading: miner.mining,
                  loadingLabel: 'Mining',
                  disabled: !miner.ready,
                  onPressed: miner.mineOne,
                ),
              ],
            ),
            _Flash(
              pointed: miner.autoMinePointed,
              onPointed: _interval.show,
              child: SailRow(
                spacing: SailStyleValues.padding08,
                children: [
                  SailCheckbox(
                    value: miner.autoMine,
                    onChanged: (on) {
                      _interval.apply();
                      miner.setAutoMine(on);
                    },
                    label: 'Automatically Find a New Block Every',
                  ),
                  SizedBox(
                    width: 64,
                    child: SailTextField(
                      controller: _interval.text,
                      hintText: '60',
                      dense: true,
                      textFieldType: TextFieldType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: _interval.changed,
                      onSubmitted: (_) {
                        _interval.apply();
                        _interval.show();
                      },
                    ),
                  ),
                  SailText.primary13('seconds'),
                ],
              ),
            ),
            if (!miner.ready) SailText.secondary12('Waiting for the enforcer'),
            if (miner.error case final error?) SailInlineError(error),
          ],
        );
      },
    );
  }
}

/// The field with the seconds between two automatic blocks.
class AutoMineInterval {
  final RegtestMiningProvider _miner;
  final TextEditingController text;
  Timer? _debounce;

  AutoMineInterval(this._miner) : text = TextEditingController(text: '${_miner.intervalSeconds}');

  void dispose() {
    _debounce?.cancel();
    text.dispose();
  }

  // Waits for typing to pause, so a half-typed '120' never runs a 1 s timer.
  void changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), apply);
  }

  /// The typed seconds that the miner did not get yet.
  int? get waiting => _debounce?.isActive ?? false ? int.tryParse(text.text) : null;

  /// Gives the typed seconds to the miner.
  void apply() {
    _debounce?.cancel();
    final seconds = int.tryParse(text.text);
    if (seconds != null) {
      _miner.setInterval(seconds);
    }
  }

  /// Shows the seconds that the miner uses.
  void show() => text.text = '${_miner.intervalSeconds}';
}

/// Blinks [child] a few times each time [pointed] grows.
class _Flash extends StatefulWidget {
  final int pointed;
  final VoidCallback onPointed;
  final Widget child;

  const _Flash({required this.pointed, required this.onPointed, required this.child});

  @override
  State<_Flash> createState() => _FlashState();
}

class _FlashState extends State<_Flash> with SingleTickerProviderStateMixin {
  // Survives the tab being built anew, so a request flashes once.
  static int _shown = 0;
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
  int _blinks = 0;

  @override
  void initState() {
    super.initState();
    _blink.addStatusListener(_next);
    _check();
  }

  @override
  void didUpdateWidget(_Flash old) {
    super.didUpdateWidget(old);
    _check();
  }

  void _check() {
    if (widget.pointed <= _shown) {
      return;
    }
    _shown = widget.pointed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      widget.onPointed();
      _blinks = 0;
      _blink.forward(from: 0);
    });
  }

  void _next(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _blink.reverse();
    } else if (status == AnimationStatus.dismissed && ++_blinks < 4) {
      _blink.forward();
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final highlight = context.sailTheme.chrome.navIndicator ?? context.sailTheme.colors.primary;
    return AnimatedBuilder(
      animation: _blink,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: highlight.withValues(alpha: 0.35 * _blink.value),
          border: Border.all(color: highlight.withValues(alpha: _blink.value)),
        ),
        child: Padding(padding: const EdgeInsets.all(4), child: child),
      ),
      child: widget.child,
    );
  }
}
