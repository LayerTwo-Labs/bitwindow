import 'package:bitwindow/utils/second_clock.dart';
import 'package:flutter/widgets.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

/// "Last block: N ago" with the block tooltip. It ticks each second on its own,
/// so the status bar around it does not rebuild.
class LastBlockAge extends StatefulWidget {
  final Timestamp? lastBlockAt;
  final String? blockInfo;
  final bool compact;

  /// Words the age, "3s" by default.
  final String Function(Duration age) format;

  /// Draws the age in place of the status bar text.
  final Widget Function(BuildContext context, String age)? builder;

  const LastBlockAge({
    super.key,
    required this.lastBlockAt,
    required this.blockInfo,
    required this.compact,
    this.format = compactDuration,
    this.builder,
  });

  @override
  State<LastBlockAge> createState() => _LastBlockAgeState();
}

class _LastBlockAgeState extends State<LastBlockAge> {
  bool _ticking = false;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(LastBlockAge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  // An unknown block time shows no clock, so nothing ticks.
  void _syncTimer() {
    final ticking = widget.lastBlockAt != null;
    if (ticking == _ticking) {
      return;
    }
    _ticking = ticking;
    if (ticking) {
      SecondClock.shared.addListener(_tick);
    } else {
      SecondClock.shared.removeListener(_tick);
    }
  }

  void _tick() => setState(() {});

  String _timeSinceLastBlock() {
    final lastBlockAt = widget.lastBlockAt;
    if (lastBlockAt == null) {
      return 'Unknown';
    }

    return '${widget.format(DateTime.now().difference(lastBlockAt.toDateTime()))} ago';
  }

  @override
  void dispose() {
    if (_ticking) {
      SecondClock.shared.removeListener(_tick);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final age = _timeSinceLastBlock();
    if (widget.builder case final builder?) {
      return builder(context, age);
    }
    final lastBlock = 'Last Block: $age';
    if (!widget.compact) {
      return SailTooltip(message: widget.blockInfo ?? '', child: SailText.secondary12(lastBlock));
    }
    return SailTooltip(
      message: [lastBlock, ?widget.blockInfo].join('\n'),
      child: SailRow(
        spacing: SailStyleValues.padding04,
        children: [
          SailSVG.icon(SailSVGAsset.clock, width: 12, color: context.sailTheme.colors.textSecondary),
          SailText.secondary12(age),
        ],
      ),
    );
  }
}

String formatTimeDifference(int value, String unit) {
  if (value < 0) {
    value = 0;
  }
  return '$value $unit${value == 1 ? '' : 's'}';
}

/// An age in whole long units, as the Qt wallet words it: "3 seconds", "2 hours", "1 year and 4 weeks".
String niceTimeOffset(Duration age) {
  const hour = 3600, day = 24 * hour, week = 7 * day, year = 31556952;
  final secs = age.inSeconds < 0 ? 0 : age.inSeconds;
  if (secs < 60) {
    return formatTimeDifference(secs, 'second');
  }
  if (secs < 2 * hour) {
    return formatTimeDifference(secs ~/ 60, 'minute');
  }
  if (secs < 2 * day) {
    return formatTimeDifference(secs ~/ hour, 'hour');
  }
  if (secs < 2 * week) {
    return formatTimeDifference(secs ~/ day, 'day');
  }
  if (secs < year) {
    return formatTimeDifference(secs ~/ week, 'week');
  }
  return '${formatTimeDifference(secs ~/ year, 'year')} and ${formatTimeDifference(secs % year ~/ week, 'week')}';
}
