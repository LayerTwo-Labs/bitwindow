import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show confirmTrade, shortAddress;
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/widgets/market_card.dart' show formatChance;
import 'package:truthcoin/widgets/open_channel_dialog.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

const double _panelWidth = 400;

/// Below this width the panel sits under the channel list.
const double _twoColumnWidth = 980;

@RoutePage()
class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<ChannelsViewModel>.reactive(
      viewModelBuilder: () => ChannelsViewModel(),
      onViewModelReady: (model) => model.init(),
      builder: (context, model, child) => QtPage(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final list = [_Head(model: model), _ChannelList(model: model)];
            final side = [
              _MessagesCard(model: model),
              if (model.selected case final channel?) _ChannelPanel(model: model, channel: channel),
            ];

            if (constraints.maxWidth < _twoColumnWidth) {
              return SingleChildScrollView(
                child: SailColumn(spacing: SailStyleValues.padding12, children: [...list, ...side]),
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: SailColumn(spacing: SailStyleValues.padding12, children: list),
                  ),
                ),
                const SizedBox(width: SailStyleValues.padding12),
                SizedBox(
                  width: _panelWidth,
                  child: SingleChildScrollView(
                    child: SailColumn(spacing: SailStyleValues.padding12, children: side),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  final ChannelsViewModel model;

  const _Head({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, _) => PageHeadCard(
        title: 'Channels',
        subtitle: 'Trade the shares of one market with one other party. Only the open and the close go on chain.',
        extra: [
          SailButton(
            plainLabel: true,
            label: 'Open channel',
            small: true,
            onPressed: () async => model.openChannel(context),
          ),
        ],
        stats: [
          HeadStat(label: 'Open', value: '${model.openCount}', caption: 'channels'),
          HeadStat(
            label: 'Your side',
            value: formatter.formatSats(model.mySats),
            caption: 'sats you hold in channels',
          ),
          HeadStat(label: 'Closing', value: '${model.closingCount}', caption: 'wait out their window'),
        ],
        menuItems: () => [
          menuItem('Refresh', () => unawaited(model.load())),
          menuItem('Back up records', () => unawaited(model.backUp(context))),
          menuItem('Restore records', () => unawaited(model.restore(context))),
        ],
      ),
    );
  }
}

class _ChannelList extends StatelessWidget {
  final ChannelsViewModel model;

  const _ChannelList({required this.model});

  @override
  Widget build(BuildContext context) {
    if (model.loadError != null) {
      return SailCard(
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          children: [
            SailInlineError(model.loadError!),
            SailButton(plainLabel: true, label: 'Try again', small: true, onPressed: () async => model.load()),
          ],
        ),
      );
    }

    if (model.channels.isEmpty) {
      return SailCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding32),
          child: Center(
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SailText.primary15(model.isLoading ? 'Channels load' : 'No channel yet'),
                if (!model.isLoading) ...[
                  SailText.secondary13('Open one with a trading partner, or paste the message they sent you.'),
                  SailButton(
                    plainLabel: true,
                    label: 'Open channel',
                    onPressed: () async => model.openChannel(context),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SailAlert(
          variant: SailAlertVariant.warning,
          title: 'Keep the app running and back up after each trade',
          description: 'Nothing answers a stale close while the node is stopped, and the seed phrase does not hold channel records.',
        ),
        for (final channel in model.channels)
          _ChannelCard(
            model: model,
            channel: channel,
            selected: channel.channelId == model.selected?.channelId,
          ),
      ],
    );
  }
}

SailStatusTone _tone(ChannelStatus status) => switch (status) {
  ChannelStatus.open => SailStatusTone.success,
  ChannelStatus.closing || ChannelStatus.opening || ChannelStatus.unconfirmed => SailStatusTone.warning,
  ChannelStatus.ended => SailStatusTone.neutral,
};

class _ChannelCard extends StatelessWidget {
  final ChannelsViewModel model;
  final OwnChannel channel;
  final bool selected;

  const _ChannelCard({required this.model, required this.channel, required this.selected});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final other = channel.otherParty;

    return SailTappable(
      onTap: () async => model.select(channel.channelId),
      borderRadius: theme.chrome.radiusLarge,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: theme.chrome.radiusLarge,
          border: Border.all(color: selected ? theme.colors.primary : theme.colors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(SailStyleValues.padding16),
          child: SailColumn(
            spacing: SailStyleValues.padding10,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SailColumn(
                      spacing: SailStyleValues.padding04,
                      children: [
                        SailText.primary15(model.marketTitle(channel), bold: true),
                        SailText.secondary12(
                          other == null ? 'channel ${shortAddress(channel.channelId)}' : 'with ${shortAddress(other)}',
                        ),
                      ],
                    ),
                  ),
                  SailStatusPill(label: channel.status.label, tone: _tone(channel.status)),
                ],
              ),
              if (channel.mine case final mine?)
                Row(
                  children: [
                    Expanded(
                      child: _Side(label: 'You', text: model.describe(channel, mine)),
                    ),
                    const SizedBox(width: SailStyleValues.padding12),
                    Expanded(
                      child: _Side(label: 'Them', text: model.describe(channel, channel.theirs!)),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  final String label;
  final String text;

  const _Side({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: 2,
      children: [SailText.secondary12(label), SailText.primary13(text)],
    );
  }
}

/// The message to send, and the box for the message that came back.
class _MessagesCard extends StatelessWidget {
  final ChannelsViewModel model;

  const _MessagesCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final outbox = model.outbox;
    final review = model.review;

    return SailCard(
      title: 'Messages',
      subtitle: 'The two of you pass each step as text, over any chat you trust.',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (outbox != null) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colors.success.withValues(alpha: 0.10),
                borderRadius: theme.chrome.radius,
              ),
              child: Padding(
                padding: const EdgeInsets.all(SailStyleValues.padding12),
                child: SailColumn(
                  spacing: SailStyleValues.padding08,
                  children: [
                    SailText.primary13(model.outboxHint ?? 'Send this message to the other party.', bold: true),
                    SailText.secondary12(outbox, monospace: true, maxLines: 2, overflow: TextOverflow.ellipsis),
                    Row(
                      children: [
                        SailButton(
                          plainLabel: true,
                          label: 'Copy message',
                          small: true,
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: outbox));
                            if (context.mounted) showSailToast(context, 'Message copied');
                          },
                        ),
                        const SizedBox(width: SailStyleValues.padding08),
                        SailButton(
                          plainLabel: true,
                          label: 'Done',
                          small: true,
                          variant: ButtonVariant.ghost,
                          onPressed: () async => model.clearOutbox(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          SailTextField(
            controller: model.inboxController,
            hintText: 'Paste a message from the other party',
            monospace: true,
            maxLines: 3,
            minLines: 1,
            suffixWidget: PasteButton(
              onPaste: (text) {
                model.inboxController.text = text.trim();
                model.onInboxChanged();
              },
            ),
            onChanged: (_) => model.onInboxChanged(),
          ),
          if (model.addressError != null) SailInlineError(model.addressError!),
          if (model.inboxError != null) SailInlineError(model.inboxError!),
          if (review != null) ...[
            SailText.primary13(review.title, bold: true),
            SailDetailGroup(
              children: [
                for (final (label, value) in review.rows) SailDetailLine(wrap: true, label: label, value: value),
              ],
            ),
            if (review.warning != null) SailAlert(variant: SailAlertVariant.warning, description: review.warning),
            SailButton(
              plainLabel: true,
              label: review.action,
              loading: model.working,
              onPressed: () async => model.acceptMessage(context),
            ),
          ],
        ],
      ),
    );
  }
}

/// The selected channel: its terms, a trade form, and the ways out.
class _ChannelPanel extends StatelessWidget {
  final ChannelsViewModel model;
  final OwnChannel channel;

  const _ChannelPanel({required this.model, required this.channel});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final status = channel.status;
    final other = channel.otherParty;

    return SailCard(
      title: model.marketTitle(channel),
      subtitle: other == null ? null : 'Channel with ${shortAddress(other)}',
      error: model.actionError,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailDetailGroup(
            children: [
              SailDetailLine(wrap: true, label: 'Status', value: status.label),
              if (channel.mine case final mine?)
                SailDetailLine(wrap: true, label: 'You hold', value: model.describe(channel, mine)),
              if (channel.theirs case final theirs?)
                SailDetailLine(wrap: true, label: 'They hold', value: model.describe(channel, theirs)),
              if (channel.channel != null) ...[
                SailDetailLine(wrap: true, label: 'Trades so far', value: '${(channel.stateNumber - 1) ~/ 2}'),
                SailDetailLine(
                  wrap: true,
                  label: 'Reserve each',
                  value: formatter.formatSats(channel.reserveSats),
                  info: 'The least each party keeps. A party that cheats loses everything above it.',
                ),
                SailDetailLine(
                  wrap: true,
                  label: 'Fee per trade',
                  value: formatter.formatSats(channel.stepFeeSats * 2),
                ),
                SailDetailLine(
                  wrap: true,
                  label: 'Close window',
                  value: '${channel.window} blocks',
                  info: 'How long a close by one party waits, so the other can answer it.',
                ),
              ],
            ],
          ),
          if (status == ChannelStatus.opening) ...[
            const SailAlert(
              variant: SailAlertVariant.info,
              description: 'The other party puts shares in, so they sign the opening. Send them the message.',
            ),
            SailButton(
              plainLabel: true,
              label: 'Forget this opening',
              variant: ButtonVariant.secondary,
              loading: model.working,
              onPressed: () async => model.forget(context, channel),
            ),
          ],
          if (status == ChannelStatus.unconfirmed)
            const SailAlert(
              variant: SailAlertVariant.info,
              description: 'The opening waits for its block.',
            ),
          if (channel.restored)
            const SailAlert(
              variant: SailAlertVariant.info,
              title: 'Restored record',
              description:
                  'This wallet no longer knows what it signed, so it cannot trade here. '
                  'Ask the other party for a signed close, or accept their close.',
            ),
          if (channel.hasEvidence)
            const SailAlert(
              variant: SailAlertVariant.warning,
              title: 'The other party broke the rules',
              description: 'The wallet holds the proof. The node claims the channel by itself while it runs.',
            ),
          if (status == ChannelStatus.closing) ...[
            SailAlert(
              variant: SailAlertVariant.info,
              title: channel.postedByMe ? 'You closed alone' : 'The other party closed alone',
              description: channel.windowEnd == null
                  ? 'The close waits out its window.'
                  : 'It pays out from block ${channel.windowEnd}. Keep the app running until then.',
            ),
            if (!channel.postedByMe && !channel.hasEvidence)
              SailButton(
                plainLabel: true,
                label: 'Accept and pay out now',
                loading: model.working,
                onPressed: () async => model.acceptPost(context, channel),
              ),
          ],
          if (channel.canSign) ...[
            _TradeForm(model: model, channel: channel),
            const SailDetailHeading('Close'),
            SailButton(
              plainLabel: true,
              label: 'Close together',
              variant: ButtonVariant.secondary,
              loading: model.working,
              onPressed: () async => model.closeTogether(channel),
            ),
            SailButton(
              plainLabel: true,
              label: 'Close alone',
              variant: ButtonVariant.ghost,
              loading: model.working,
              onPressed: () async => model.closeAlone(context, channel),
            ),
            SailText.secondary12(
              'Together pays out at once: you sign, they put it on chain. '
              'Alone waits ${channel.window} blocks.',
            ),
          ],
        ],
      ),
    );
  }
}

class _TradeForm extends StatelessWidget {
  final ChannelsViewModel model;
  final OwnChannel channel;

  const _TradeForm({required this.model, required this.channel});

  @override
  Widget build(BuildContext context) {
    final labels = model.outcomeLabels(channel);

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SailDetailHeading('Trade'),
        Segments<bool>(
          expand: true,
          items: const [(true, 'Buy shares'), (false, 'Sell shares')],
          value: model.buying,
          onChanged: model.setBuying,
        ),
        SailDropdownButton<int>(
          value: model.outcomeIndex < labels.length ? model.outcomeIndex : 0,
          items: [
            for (final (index, label) in labels.indexed) SailDropdownItem<int>(value: index, label: label),
          ],
          onChanged: (index) {
            if (index != null) model.setOutcome(index);
          },
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SailTextField(
                controller: model.sharesController,
                label: 'Shares',
                hintText: '100',
                textFieldType: TextFieldType.number,
                onChanged: (_) => model.onTradeChanged(),
              ),
            ),
            const SizedBox(width: SailStyleValues.padding08),
            Expanded(
              child: SailTextField(
                controller: model.satsController,
                label: model.buying ? 'You pay (sats)' : 'You receive (sats)',
                hintText: '62',
                textFieldType: TextFieldType.number,
                onChanged: (_) => model.onTradeChanged(),
              ),
            ),
          ],
        ),
        Segments<bool>(
          expand: true,
          items: const [(true, 'I pay the fee'), (false, 'They pay the fee')],
          value: model.feeOnMe,
          onChanged: model.setFeeOnMe,
        ),
        if (model.tradePrice case final price?)
          SailText.secondary12('A share pays 1 sat if it wins. You price it at $price.'),
        if (model.overpriced)
          const SailAlert(
            variant: SailAlertVariant.warning,
            description: 'This pays more than the shares can ever be worth.',
          ),
        SailButton(
          plainLabel: true,
          label: 'Propose trade',
          loading: model.working,
          disabled: !model.canPropose,
          onPressed: () async => model.propose(context, channel),
        ),
      ],
    );
  }
}

/// What a pasted message asks for, in words, before the wallet signs anything.
class MessageReview {
  final String title;
  final List<(String, String)> rows;
  final String action;
  final String? warning;

  const MessageReview({required this.title, required this.rows, required this.action, this.warning});
}

class ChannelsViewModel extends BaseViewModel {
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();
  final MarketProvider _markets = GetIt.I.get<MarketProvider>();

  List<OwnChannel> channels = [];
  List<String> addresses = [];
  String? addressError;
  bool isLoading = false;
  String? loadError;

  String? _selectedId;
  OwnChannel? get selected =>
      channels.where((channel) => channel.channelId == _selectedId).firstOrNull ?? channels.firstOrNull;

  bool working = false;
  String? actionError;

  /// The message to send to the other party, with one line on what it is.
  String? outbox;
  String? outboxHint;

  final TextEditingController inboxController = TextEditingController();
  ChannelMessage? incoming;
  MessageReview? review;
  String? inboxError;

  /// The openings this wallet built in this session, by channel id.
  final Map<String, OpenedChannel> _openings = {};

  bool buying = true;
  int outcomeIndex = 0;
  bool feeOnMe = true;
  final TextEditingController sharesController = TextEditingController();
  final TextEditingController satsController = TextEditingController();

  int get openCount => channels.where((c) => c.status == ChannelStatus.open).length;
  int get closingCount => channels.where((c) => c.status == ChannelStatus.closing).length;
  int get mySats => channels
      .where((c) => c.status == ChannelStatus.open || c.status == ChannelStatus.closing)
      .fold(0, (sum, c) => sum + (c.mine?.sats ?? 0));

  int get _shares => int.tryParse(sharesController.text) ?? 0;
  int get _sats => int.tryParse(satsController.text) ?? 0;
  bool get canPropose => _shares > 0 && _sats >= 0 && satsController.text.isNotEmpty;

  /// The price of the trade as a chance: sats per share.
  String? get tradePrice => canPropose ? formatChance(_sats / _shares) : null;

  /// A share never pays more than 1 sat.
  bool get overpriced => canPropose && _sats > _shares;

  void init() {
    _markets.addListener(notifyListeners);
    unawaited(load());
  }

  Future<void> load() async {
    isLoading = true;
    loadError = null;
    notifyListeners();

    try {
      channels = OwnChannel.listFromJson(await _rpc.channelListMine());
    } catch (e) {
      loadError = 'Failed to load the channels: ${extractConnectException(e)}';
    }
    try {
      addresses = await _rpc.getWalletAddresses();
      addressError = null;
    } catch (e) {
      addressError = 'Failed to read the wallet addresses: ${extractConnectException(e)}';
    }
    isLoading = false;
    notifyListeners();

    if (_markets.markets.isEmpty) await _markets.loadMarkets();
    // The outcome names of a channel come with the market detail.
    if (channels.any((c) => c.marketId != null && _markets.marketDetails[c.marketId] == null)) {
      await _markets.loadMarketPrices();
    }
  }

  void select(String channelId) {
    _selectedId = channelId;
    actionError = null;
    notifyListeners();
  }

  String marketTitle(OwnChannel channel) {
    final id = channel.marketId;
    if (id == null) return 'Channel ${shortAddress(channel.channelId)}';
    return _markets.marketDetails[id]?.title ??
        _markets.markets.where((m) => m.marketId == id).firstOrNull?.title ??
        'Market ${shortAddress(id)}';
  }

  /// One name per share slot of the channel.
  List<String> outcomeLabels(OwnChannel channel) {
    final count = channel.mine?.shares.length ?? 0;
    final outcomes = _markets.marketDetails[channel.marketId]?.outcomes ?? [];
    return [for (var i = 0; i < count; i++) i < outcomes.length ? outcomes[i].label : 'Outcome ${i + 1}'];
  }

  /// A balance in words: "12,000 sats · 400 Yes".
  String describe(OwnChannel channel, ChannelBalance balance) => describeBalance(balance, outcomeLabels(channel));

  List<String> _marketLabels(String marketId) => [
    for (final outcome in _markets.marketDetails[marketId]?.outcomes ?? []) outcome.label as String,
  ];

  void setBuying(bool value) {
    buying = value;
    notifyListeners();
  }

  void setOutcome(int index) {
    outcomeIndex = index;
    notifyListeners();
  }

  void setFeeOnMe(bool value) {
    feeOnMe = value;
    notifyListeners();
  }

  void onTradeChanged() => notifyListeners();

  void clearOutbox() {
    outbox = null;
    outboxHint = null;
    notifyListeners();
  }

  void _send(ChannelMessage message, String hint) {
    outbox = message.encode();
    outboxHint = hint;
  }

  /// Runs [action] with the busy flag set. An error lands in [actionError].
  Future<bool> _run(Future<void> Function() action) async {
    working = true;
    actionError = null;
    notifyListeners();
    var ok = true;
    try {
      await action();
    } catch (e) {
      actionError = extractConnectException(e);
      ok = false;
    }
    working = false;
    notifyListeners();
    return ok;
  }

  /// Builds a trade, asks the user, signs its update, and writes the message that offers it.
  Future<void> propose(BuildContext context, OwnChannel channel) async {
    if (!canPropose) return;
    final other = channel.otherParty;
    if (other == null) return;
    final shares = _shares;
    final sats = _sats;
    final buy = buying;
    final fee = '${formatCount(channel.stepFeeSats * 2)} sats, paid by ${feeOnMe ? 'you' : 'them'}';
    final warning = overpriced ? 'This pays more than the shares can ever be worth.' : null;
    final labels = outcomeLabels(channel);
    final outcome = outcomeIndex < labels.length ? labels[outcomeIndex] : 'shares';

    late ChannelStateData update;
    late Object? lockIn;
    final built = await _run(() async {
      final proposal = await _rpc.channelPropose(
        channelId: channel.channelId,
        party: channel.party,
        trade: {
          'outcome_index': outcomeIndex,
          'shares': buy ? shares : -shares,
          'sats': buy ? sats : -sats,
          'fee_payer': feeOnMe ? channel.party : other,
        },
      );
      update = ChannelStateData.parse(proposal['update']);
      lockIn = proposal['lock_in'];
    });
    if (!built || !context.mounted) return;

    final confirmed = await _confirmStep(
      context,
      title: 'Propose trade',
      action: 'Propose',
      rows: [
        ('Trade', '${buy ? 'Buy' : 'Sell'} ${formatCount(shares)} $outcome'),
        (buy ? 'You pay' : 'You receive', '${formatCount(sats)} sats'),
        ('Price', formatChance(sats / shares)),
        ('Fee', fee),
        ('You then hold', describe(channel, update.balances[channel.myIndex])),
        ('They then hold', describe(channel, update.balances[1 - channel.myIndex])),
      ],
      warning: warning,
    );
    if (!confirmed) return;

    final ok = await _run(() async {
      final signed = await _rpc.channelSign(state: update.raw, signer: channel.party);
      _send(
        ChannelMessage(ChannelMessageKind.propose, channel.channelId, {'update': signed, 'lock_in': lockIn}),
        'Trade offer ready. Send it, then paste their answer below.',
      );
    });
    if (ok) {
      sharesController.clear();
      satsController.clear();
      await load();
    }
  }

  /// Signs a close of the latest state. The other party puts it on chain.
  Future<void> closeTogether(OwnChannel channel) async {
    final ok = await _run(() async {
      final close = await _rpc.channelSign(state: channel.closeState, signer: channel.party);
      _send(
        ChannelMessage(ChannelMessageKind.close, channel.channelId, {'state': close}),
        'Signed close ready. The channel pays out when they accept it.',
      );
    });
    if (ok) await load();
  }

  /// Posts the highest state the other party signed, which starts the window.
  Future<void> closeAlone(BuildContext context, OwnChannel channel) async {
    final state = channel.postable;
    if (state == null && channel.stateNumber > 1) {
      actionError = 'The wallet holds no state the other party signed. Ask them to close together.';
      notifyListeners();
      return;
    }
    final confirmed = await confirmTrade(
      context,
      title: 'Close alone',
      action: 'Close',
      rows: [
        ('You get', describe(channel, channel.mine!)),
        ('They get', describe(channel, channel.theirs!)),
        ('Pays out after', '${channel.window + 6} blocks'),
      ],
    );
    if (!confirmed) return;

    final ok = await _run(
      () async => _rpc.channelClose(channelId: channel.channelId, closer: channel.party, state: state),
    );
    if (ok && context.mounted) showSailToast(context, 'Close posted', variant: SailToastVariant.success);
    if (ok) await load();
  }

  /// Pays out the other party's posted state without the wait.
  Future<void> acceptPost(BuildContext context, OwnChannel channel) async {
    final posted = channel.pendingBalances;
    final number = channel.pendingNumber;
    if (posted.length != 2 || number == null) {
      actionError = 'The node reports no posted state.';
      notifyListeners();
      return;
    }
    final confirmed = await _confirmStep(
      context,
      title: 'Accept their close',
      action: 'Accept',
      rows: [
        ('You get', describe(channel, posted[channel.myIndex])),
        ('They get', describe(channel, posted[1 - channel.myIndex])),
        ('Posted state', '$number'),
        ('Your last state', '${channel.stateNumber}'),
      ],
      warning: number < channel.stateNumber
          ? 'They posted an old state. Do not accept it. The node answers with your later state while it runs.'
          : null,
    );
    if (!confirmed) return;

    final ok = await _run(
      () async => _rpc.channelClose(channelId: channel.channelId, closer: channel.party, accept: true),
    );
    if (ok && context.mounted) showSailToast(context, 'Channel paid out', variant: SailToastVariant.success);
    if (ok) await load();
  }

  Future<void> forget(BuildContext context, OwnChannel channel) async {
    final ok = await _run(() async => _rpc.channelForget(channel.channelId));
    if (ok) await load();
  }

  Future<void> openChannel(BuildContext context) async {
    final opened = await showOpenChannelDialog(context, addresses: addresses, addressError: addressError);
    if (opened != null) {
      _openings[opened.message.channelId] = opened;
      _send(opened.message, 'The other party puts shares in. Send this for their signature.');
    }
    await load();
  }

  /// Copies every channel record as JSON.
  Future<void> backUp(BuildContext context) async {
    try {
      final records = await _rpc.channelExport();
      await Clipboard.setData(ClipboardData(text: jsonEncode(records)));
      if (context.mounted) {
        showSailToast(context, 'Copied ${records.length} channel records. Keep them somewhere safe.');
      }
    } catch (e) {
      if (context.mounted) {
        showSailToast(context, extractConnectException(e), variant: SailToastVariant.destructive);
      }
    }
  }

  /// Reads a backup from the clipboard into the wallet.
  Future<void> restore(BuildContext context) async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      final records = jsonDecode(text);
      if (records is! List) throw const FormatException();
      final taken = await _rpc.channelImport(records);
      if (context.mounted) showSailToast(context, 'Restored $taken channel records');
      await load();
    } on FormatException {
      if (context.mounted) {
        showSailToast(context, 'Copy the backup text first, then restore.', variant: SailToastVariant.destructive);
      }
    } catch (e) {
      if (context.mounted) {
        showSailToast(context, extractConnectException(e), variant: SailToastVariant.destructive);
      }
    }
  }

  /// Reads the pasted text and says what it asks for.
  void onInboxChanged() {
    final text = inboxController.text.trim();
    incoming = null;
    review = null;
    inboxError = null;
    if (text.isNotEmpty) {
      incoming = ChannelMessage.decode(text);
      if (incoming == null) {
        inboxError = 'This is no channel message.';
      } else {
        try {
          review = _review(incoming!);
        } on _Refused catch (e) {
          inboxError = e.reason;
          incoming = null;
        } on FormatException {
          inboxError = _damaged;
          incoming = null;
        }
      }
    }
    notifyListeners();
  }

  OwnChannel _channelOf(ChannelMessage message) {
    final channel = channels.where((c) => c.channelId == message.channelId).firstOrNull;
    if (channel == null) throw const _Refused('This wallet has no record of that channel.');
    return channel;
  }

  ChannelStateData _state(ChannelMessage message, String key, {bool signed = true}) {
    final value = message.map(key);
    final state = ChannelStateData.parse(signed ? (value?['state']) : value);
    if (state.channelId != message.channelId) throw const _Refused(_damaged);
    return state;
  }

  /// The split of [state], refused when its share slots differ from those of [channel].
  List<ChannelBalance> _split(OwnChannel channel, ChannelStateData state) {
    final balances = state.balances;
    final slots = channel.balances.firstOrNull?.shares.length;
    if (balances.any((balance) => balance.shares.length != slots)) throw const _Refused(_damaged);
    return balances;
  }

  /// What the trade in [next] changes for this party of [channel].
  List<(String, String)> _tradeRows(OwnChannel channel, ChannelStateData next) {
    final now = channel.mine!;
    final then = _split(channel, next)[channel.myIndex];
    final labels = outcomeLabels(channel);
    String signed(int delta, String unit) => '${delta > 0 ? '+' : '−'}${formatCount(delta.abs())} $unit';
    return [
      for (final (index, shares) in then.shares.indexed)
        if (index < now.shares.length && shares != now.shares[index])
          (index < labels.length ? labels[index] : 'Shares', signed(shares - now.shares[index], 'shares')),
      if (then.sats != now.sats) ('Sats', signed(then.sats - now.sats, 'sats')),
      ('You then hold', describe(channel, then)),
    ];
  }

  MessageReview _review(ChannelMessage message) {
    switch (message.kind) {
      case ChannelMessageKind.open:
        final party = message.body['party'];
        final balance = message.map('balance');
        if (party is! String || balance == null || message.map('transaction') == null) {
          throw const _Refused(_damaged);
        }
        if (addressError == null && !addresses.contains(party)) {
          throw const _Refused('The opening names an address of another wallet.');
        }
        final put = ChannelBalance.fromJson(balance);
        return MessageReview(
          title: 'They ask you to join a channel',
          rows: [
            ('Your address', shortAddress(party)),
            ('You put in', '${formatCount(put.sats)} sats · shares ${put.shares.join(' / ')}'),
          ],
          action: 'Sign the opening',
          warning: 'Your shares move into the channel when it opens.',
        );
      case ChannelMessageKind.openSigned:
        if (message.body['authorization'] == null) throw const _Refused(_damaged);
        final opened = _openings[message.channelId];
        if (opened == null) {
          throw const _Refused('The app does not know the amounts of this opening. Forget it and open it again.');
        }
        return MessageReview(
          title: 'They signed the opening',
          rows: [
            ('Market', _markets.marketDetails[opened.marketId]?.title ?? shortAddress(opened.marketId)),
            ...openingRows(opened.opening, _marketLabels(opened.marketId)),
          ],
          action: 'Open the channel',
        );
      case ChannelMessageKind.propose:
        final channel = _channelOf(message);
        if (!channel.canSign) throw const _Refused('This channel cannot trade now.');
        final update = _state(message, 'update');
        final lockIn = _state(message, 'lock_in', signed: false);
        if (update.isClose || lockIn.isClose || update.number != channel.stateNumber + 1) {
          throw const _Refused('The offer does not follow the latest state of the channel.');
        }
        if (lockIn.number != update.number + 1 || !lockIn.sameBalances(update)) {
          throw const _Refused('The two halves of the offer do not match.');
        }
        return MessageReview(
          title: 'They offer a trade',
          rows: [('Market', marketTitle(channel)), ..._tradeRows(channel, update)],
          action: 'Accept the trade',
        );
      case ChannelMessageKind.accept:
        final channel = _channelOf(message);
        final update = _state(message, 'update');
        final lockIn = _state(message, 'lock_in');
        final mine = channel.signed.where((s) => s.number == update.number).firstOrNull;
        if (mine == null || !mine.sameBalances(update)) {
          throw const _Refused('This answers a trade you did not offer.');
        }
        if (lockIn.number != update.number + 1 || !lockIn.sameBalances(update)) {
          throw const _Refused('The answer changes the trade you offered. Do not sign it.');
        }
        return MessageReview(
          title: 'They accepted your trade',
          rows: [('You then hold', describe(channel, _split(channel, update)[channel.myIndex]))],
          action: 'Finish the trade',
        );
      case ChannelMessageKind.finish:
        final channel = _channelOf(message);
        final lockIn = _state(message, 'lock_in');
        return MessageReview(
          title: 'They finished the trade',
          rows: [('You now hold', describe(channel, _split(channel, lockIn)[channel.myIndex]))],
          action: 'Save it',
        );
      case ChannelMessageKind.close:
        final channel = _channelOf(message);
        final close = _state(message, 'state');
        if (!close.isClose) throw const _Refused('The message holds no close.');
        final split = _split(channel, close);
        return MessageReview(
          title: 'They ask to close the channel',
          rows: [
            ('You get', describe(channel, split[channel.myIndex])),
            ('They get', describe(channel, split[1 - channel.myIndex])),
          ],
          action: 'Close and pay out',
          warning: close.number < channel.stateNumber ? 'This close is older than your last trade.' : null,
        );
    }
  }

  /// Carries out the reviewed message, and writes the answer when there is one.
  Future<void> acceptMessage(BuildContext context) async {
    final message = incoming;
    final reviewed = review;
    if (message == null || reviewed == null) return;
    if (message.kind == ChannelMessageKind.openSigned) {
      final confirmed = await _confirmStep(context, title: 'Open channel', action: 'Open', rows: reviewed.rows);
      if (!confirmed) return;
    }
    String? done;

    final ok = await _run(() async {
      switch (message.kind) {
        case ChannelMessageKind.open:
          final proof = await _rpc.channelSignActor(
            transaction: message.map('transaction')!,
            party: message.body['party'] as String,
            balance: message.map('balance')!,
          );
          _send(
            ChannelMessage(ChannelMessageKind.openSigned, message.channelId, {'authorization': proof}),
            'Opening signed. Send it back so they can open the channel.',
          );
        case ChannelMessageKind.openSigned:
          await _rpc.channelSendOpen(channelId: message.channelId, actorProof: message.body['authorization']);
          _openings.remove(message.channelId);
          done = 'Channel opening sent';
        case ChannelMessageKind.propose:
          final channel = _channelOf(message);
          await _rpc.channelStore(message.map('update')!);
          final update = await _rpc.channelSign(state: _state(message, 'update').raw, signer: channel.party);
          final lockIn = await _rpc.channelSign(
            state: _state(message, 'lock_in', signed: false).raw,
            signer: channel.party,
          );
          _send(
            ChannelMessage(ChannelMessageKind.accept, message.channelId, {'update': update, 'lock_in': lockIn}),
            'Trade accepted. Send this back, then paste their last message.',
          );
        case ChannelMessageKind.accept:
          final channel = _channelOf(message);
          await _rpc.channelStore(message.map('update')!);
          await _rpc.channelStore(message.map('lock_in')!);
          final lockIn = await _rpc.channelSign(state: _state(message, 'lock_in').raw, signer: channel.party);
          _send(
            ChannelMessage(ChannelMessageKind.finish, message.channelId, {'lock_in': lockIn}),
            'Trade done on your side. Send this last message to finish it for them.',
          );
        case ChannelMessageKind.finish:
          await _rpc.channelStore(message.map('lock_in')!);
          done = 'Trade final';
        case ChannelMessageKind.close:
          final channel = _channelOf(message);
          await _rpc.channelClose(channelId: message.channelId, closer: channel.party, state: message.map('state'));
          done = 'Channel closed';
      }
    });

    if (!ok) {
      inboxError = actionError;
      actionError = null;
      notifyListeners();
      return;
    }
    inboxController.clear();
    incoming = null;
    review = null;
    if (done != null && context.mounted) showSailToast(context, done!, variant: SailToastVariant.success);
    await load();
  }

  @override
  void dispose() {
    _markets.removeListener(notifyListeners);
    inboxController.dispose();
    sharesController.dispose();
    satsController.dispose();
    super.dispose();
  }
}

const _damaged = 'The message is damaged. Ask for it again.';

/// Asks before a channel step that moves funds. Answers true on confirm.
Future<bool> _confirmStep(
  BuildContext context, {
  required String title,
  required String action,
  required List<(String, String)> rows,
  String? warning,
}) async {
  final confirmed = await showThemedDialog<bool>(
    context: context,
    builder: (dialogContext) => SailDialog(
      title: title,
      maxWidth: 440,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Back',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(dialogContext).pop(false),
        ),
        SailButton(
          plainLabel: true,
          label: 'Confirm ${action.toLowerCase()}',
          onPressed: () async => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailDetailGroup(
            children: [for (final (label, value) in rows) SailDetailLine(wrap: true, label: label, value: value)],
          ),
          if (warning != null) SailAlert(variant: SailAlertVariant.warning, description: warning),
        ],
      ),
    ),
  );
  return confirmed ?? false;
}

class _Refused implements Exception {
  final String reason;

  const _Refused(this.reason);
}
