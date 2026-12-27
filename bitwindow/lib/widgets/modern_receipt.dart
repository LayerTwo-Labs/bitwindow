import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// The clock time of today, else the day.
String shortTime(DateTime time) {
  final local = time.toLocal();
  return DateUtils.isSameDay(local, DateTime.now()) ? formatClock(local) : formatDay(local);
}

/// The age of a row on the day it happened, then "Yesterday", then "9 December".
String eventTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final at = now ?? DateTime.now();
  final age = at.difference(local);
  if (age.inMinutes < 60) {
    return '${niceTimeOffset(age)} ago';
  }
  return switch (activityGroup(local, at)) {
    'Today' => formatClock(local),
    'Yesterday' => 'Yesterday',
    _ => DateFormat(local.year == at.year ? 'd MMMM' : 'd MMMM yyyy').format(local),
  };
}

/// The time that [blocks] mainchain blocks take, in its largest unit, such as (6, "week").
(int, String) _blockTime(int blocks) {
  final minutes = blocks * 10;
  return switch (minutes) {
    < 120 => (minutes, 'minute'),
    < 2880 => ((minutes / 60).round(), 'hour'),
    < 20160 => ((minutes / 1440).round(), 'day'),
    _ => ((minutes / 10080).round(), 'week'),
  };
}

/// The time a bundle takes to get more than [threshold] votes, one for each block, before it ends.
String withdrawalDuration(int threshold) {
  final (low, lowUnit) = _blockTime(threshold + 1);
  final (high, highUnit) = _blockTime(threshold * 2);
  return lowUnit == highUnit ? '$low to $high ${highUnit}s' : '$low ${lowUnit}s to $high ${highUnit}s';
}

/// "In 5 weeks or more", from the votes that a bundle still needs.
String payoutEstimate(int votes, int threshold) {
  final left = threshold + 1 - votes;
  if (left <= 0) {
    return 'In the next blocks';
  }
  final (count, unit) = _blockTime(left);
  return 'In $count $unit${count == 1 ? '' : 's'} or more';
}

/// The done part of a vote that passes with more than [threshold] of the [votes], from 0 to 1.
double? voteProgress(int votes, int threshold) =>
    threshold <= 0 ? null : (votes / (threshold + 1)).clamp(0, 1).toDouble();

/// The history of a deposit or a withdrawal, from what the chains tell.
List<ReceiptStep> moveReceiptSteps(ActivityItem item, {DateTime? now}) {
  final time = item.time;
  final at = time == null ? '' : receiptTime(time, now: now);
  final w = item.withdrawal;
  final l1 = activeTicker.name;
  if (item.dropped) {
    return [
      ReceiptStep('Deposit Created', at, ReceiptStepState.done),
      ReceiptStep(item.status, item.statusDetail, ReceiptStepState.failed),
    ];
  }
  if (w == null) {
    final confirmed = item.confirmations > 0;
    final credit = item.creditConfirmations ?? 0;
    final chain = item.toAccountName;
    return [
      ReceiptStep('Deposit Created', at, ReceiptStepState.done),
      ReceiptStep(
        'Confirmed on $l1',
        confirmationsText(item.confirmations),
        confirmed ? ReceiptStepState.done : ReceiptStepState.current,
      ),
      ReceiptStep(
        'Paid Out on $chain',
        credit > 0
            ? blocksText(credit)
            : confirmed && !item.pending
            ? 'BitWindow cannot see this wallet on $chain'
            : 'After the next $chain block',
        credit > 0
            ? ReceiptStepState.done
            : confirmed
            ? ReceiptStepState.current
            : ReceiptStepState.next,
      ),
    ];
  }

  final threshold = w.voteThreshold;
  final votes = w.votes ?? 0;
  final bundle = w.bundleId;
  final failed = w.bundleStatus == BundleStatus.failed;
  final height = w.bundleHeight;
  final created = ReceiptStep(
    'Withdrawal Created',
    at,
    item.status == unconfirmedStatus ? ReceiptStepState.current : ReceiptStepState.done,
  );
  final duration = threshold > 0 ? withdrawalDuration(threshold) : null;
  if (failed) {
    return [
      created,
      const ReceiptStep('Put in a Bundle', '', ReceiptStepState.done),
      ReceiptStep(
        'The Bundle Failed',
        threshold > 0 ? 'Too few votes in ${blocksText(threshold * 2)}' : 'Too few votes',
        ReceiptStepState.failed,
      ),
      const ReceiptStep('Put in a New Bundle', 'Waits for the next bundle', ReceiptStepState.current),
      const ReceiptStep('Miners Vote', 'The votes start from 0', ReceiptStepState.next),
      ReceiptStep(
        'Paid Out on $l1',
        duration == null ? '' : '$duration after the new bundle',
        ReceiptStepState.next,
      ),
    ];
  }
  final bundled = bundle != null;
  return [
    created,
    ReceiptStep(
      'Put in a Bundle',
      !bundled
          ? 'Waits for the next bundle'
          : height == null
          ? 'Bundle ${shortId(bundle)}'
          : '$l1 block ${formatWithThousandSpacers(height)}',
      bundled
          ? ReceiptStepState.done
          : created.state == ReceiptStepState.done
          ? ReceiptStepState.current
          : ReceiptStepState.next,
    ),
    ReceiptStep(
      'Miners Vote',
      threshold <= 0 || w.paidOut
          ? ''
          : '${formatWithThousandSpacers(votes)} of ${formatWithThousandSpacers(threshold)} votes',
      w.paidOut
          ? ReceiptStepState.done
          : bundled
          ? ReceiptStepState.current
          : ReceiptStepState.next,
      progress: bundled && !w.paidOut ? voteProgress(votes, threshold) : null,
    ),
    ReceiptStep(
      'Paid Out on $l1',
      w.paidOut
          ? (w.paidHeight == null ? '' : '$l1 block ${formatWithThousandSpacers(w.paidHeight!)}')
          : threshold <= 0
          ? ''
          : bundled
          ? payoutEstimate(votes, threshold)
          : '$duration after the bundle',
      w.paidOut ? ReceiptStepState.done : ReceiptStepState.next,
    ),
  ];
}

/// The text under the history of [item], or null.
String? moveReceiptNote(ActivityItem item) {
  final w = item.withdrawal;
  if (item.dropped) {
    return item.pending ? notInMempoolHint : abandonedHint;
  }
  if (w == null) {
    return item.pending && item.confirmations > 0 ? 'You cannot cancel a deposit.' : null;
  }
  if (w.bundleStatus == BundleStatus.failed) {
    return 'Your coins go in the next bundle automatically. You do not have to do anything.';
  }
  return item.pending ? 'You cannot cancel a withdrawal.' : null;
}
