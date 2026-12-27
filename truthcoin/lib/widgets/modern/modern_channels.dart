import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show shortAddress;
import 'package:truthcoin/pages/tabs/channels_page.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/open_channel_dialog.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

final List<TextInputFormatter> _digits = [FilteringTextInputFormatter.digitsOnly];

/// The Channels page: the channels of the wallet, and the messages with the other party.
class ChannelsView extends StatefulWidget {
  final ChannelsViewModel model;

  const ChannelsView({super.key, required this.model});

  @override
  State<ChannelsView> createState() => _ChannelsViewState();
}

class _ChannelsViewState extends State<ChannelsView> {
  bool _opened = false;

  ChannelsViewModel get _model => widget.model;

  void _openOnce(BuildContext context) {
    final channel = _model.selected;
    if (_opened || channel == null) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && roomForPanel(context)) unawaited(_showChannel(context, _model, channel));
    });
  }

  Widget _channels(BuildContext context) {
    final channels = _model.channels;
    if (_model.loadError case final error?) {
      return ModernMessageCard(error, error: true, action: 'Try Again', onAction: _model.load);
    }
    if (channels.isEmpty && !_model.isLoading) {
      return ModernMessageCard(
        'No channel yet. Open one with a trading partner, or paste the message they sent you.',
        action: 'Open Channel',
        onAction: () => _showOpenChannel(context, _model),
      );
    }
    return ModernListSliver(
      title: 'Your Channels',
      trailing: channels.isEmpty
          ? null
          : ModernText(
              [
                '${_model.openCount} open',
                if (_model.closingCount > 0) '${_model.closingCount} closing',
                GetIt.I.get<FormatterProvider>().formatSats(_model.mySats),
              ].join(' · '),
              size: 14,
              color: SailTheme.of(context).colors.textSecondary,
            ),
      loadingText: channels.isEmpty ? 'Channels load' : null,
      emptyText: '',
      itemCount: channels.length,
      itemBuilder: (context, i) => _ChannelRow(model: _model, channel: channels[i]),
    );
  }

  @override
  Widget build(BuildContext context) => QtPage(
    child: ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => ModernToolPage(
        title: 'Channels',
        actions: (context) => [
          ModernRoundButton(
            key: const ValueKey('channels_open'),
            icon: SailSVGAsset.plus,
            tooltip: 'Open Channel',
            onTap: () => _showOpenChannel(context, _model),
          ),
          Builder(
            builder: (context) => ModernRoundButton(
              key: const ValueKey('channels_menu'),
              icon: SailSVGAsset.menu,
              tooltip: 'More Actions',
              onTap: () => openRowMenu(context, [
                menuItem('Refresh', () => unawaited(_model.load())),
                menuItem('Back Up Records', () => unawaited(_model.backUp(this.context))),
                menuItem('Restore Records', () => unawaited(_model.restore(this.context))),
              ]),
            ),
          ),
        ],
        children: (context) {
          _openOnce(context);
          return [
            _channels(context),
            _OtherPartyCard(model: _model),
          ];
        },
      ),
    ),
  );
}

bool _waits(ChannelStatus status) =>
    status == ChannelStatus.opening || status == ChannelStatus.unconfirmed || status == ChannelStatus.closing;

class _ChannelRow extends StatelessWidget {
  final ChannelsViewModel model;
  final OwnChannel channel;

  const _ChannelRow({required this.model, required this.channel});

  @override
  Widget build(BuildContext context) {
    final mine = channel.mine;
    return ModernRow(
      key: ValueKey('channel_${channel.channelId}'),
      icon: SailSVGAsset.arrowRightLeft,
      accent: _waits(channel.status),
      title: model.marketTitle(channel),
      titleLines: marketTitleLines(context),
      titleOverValue: SailStyleValues.phoneLayout(context),
      subtitleLines: SailStyleValues.phoneLayout(context) ? 3 : 2,
      subtitle: [
        channel.status == ChannelStatus.unconfirmed ? 'Waits for its block' : channel.status.label,
        if (channel.status == ChannelStatus.open) plural(channel.trades, 'trade'),
        // The word joiner keeps the short address on one line.
        if (channel.otherParty case final other?) 'with ${shortAddress(other).replaceAll('…', '…\u2060')}',
      ].join(' · '),
      trailing: mine == null ? null : satsAmount(mine.sats),
      onTap: () => _showChannel(context, model, channel),
    );
  }
}

/// The message to send, and the box for the message that came back.
class _OtherPartyCard extends StatelessWidget {
  final ChannelsViewModel model;

  const _OtherPartyCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final outbox = model.outbox;
    final review = model.review;
    return ModernCard(
      title: 'Other Party',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ModernGreyText(messagesHelp),
          if (outbox != null) ...[
            ModernRow(
              key: const ValueKey('channels_outbox'),
              icon: SailSVGAsset.copy,
              accent: true,
              title: model.outboxHint ?? 'Send this message to the other party.',
              titleLines: 3,
              subtitle: outbox,
              trailing: ModernLink('Done', onTap: () async => model.clearOutbox()),
              onTap: () => copyValue(context, 'Message', outbox),
            ),
            const SizedBox(height: 8),
          ],
          ModernField(
            key: const ValueKey('channels_inbox'),
            controller: model.inboxController,
            hint: 'Paste a message from the other party',
            lines: 3,
            error: [?model.addressError, ?model.inboxError].join('\n'),
            trailing: ModernLink(
              'Paste',
              onTap: () async {
                await pasteInto(model.inboxController);
                model.onInboxChanged();
              },
            ),
            onChanged: (_) => model.onInboxChanged(),
          ),
          if (review != null) ...[
            const SizedBox(height: 16),
            ModernText(review.title, bold: true, maxLines: 3),
            for (final (label, value) in review.rows) ModernValueRow(label, value),
            if (review.warning case final warning?) ModernFormError(warning),
            const SizedBox(height: 8),
            ModernButton(
              review.action,
              loading: model.working,
              onPressed: () => model.acceptMessage(context),
            ),
          ],
          if (model.channels.isNotEmpty) const _BackUpNote(),
        ],
      ),
    );
  }
}

class _BackUpNote extends StatelessWidget {
  const _BackUpNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      spacing: 12,
      children: [
        const ModernIconCircle(icon: SailSVGAsset.shield),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ModernText(backUpTitle, maxLines: 3),
              ModernText(backUpText, size: 14, maxLines: 5, color: SailTheme.of(context).colors.textSecondary),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> _showChannel(BuildContext context, ChannelsViewModel model, OwnChannel channel) {
  model.select(channel.channelId);
  return ModernColumns.show(
    context,
    ofWallet: true,
    id: 'channel_${channel.channelId}',
    toggle: false,
    phonePage: true,
    (context, close) => ModernPanelStack(
      home: (context) => _ChannelPanel(model: model, id: channel.channelId, close: close),
    ),
  );
}

/// One channel: its terms, a trade, and the ways out.
class _ChannelPanel extends StatelessWidget {
  final ChannelsViewModel model;
  final String id;
  final Future<void> Function() close;

  const _ChannelPanel({required this.model, required this.id, required this.close});

  /// The shares of [balance] in words, or null with none.
  String? _shares(OwnChannel channel, ChannelBalance balance) {
    final parts = model.describe(channel, balance).split(' · ').skip(1);
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final channel = model.channels.where((channel) => channel.channelId == id).firstOrNull;
      if (channel == null) {
        return ModernPanel(
          title: 'Channel',
          close: close,
          children: const [ModernEmpty('This wallet has no record of that channel.')],
        );
      }
      final formatter = GetIt.I.get<FormatterProvider>();
      final mine = channel.mine;
      final other = channel.otherParty;
      final outbox = model.outboxChannelId == channel.channelId ? model.outbox : null;
      return ModernPanel(
        key: const ValueKey('channel_panel'),
        title: 'Channel',
        close: close,
        locked: model.working,
        footer: _ChannelFooter(model: model, channel: channel),
        children: [
          if (mine != null)
            ModernBigValue(
              formatter.formatSats(mine.sats),
              detail: ['You hold', ?_shares(channel, mine)].join(' · '),
            ),
          ModernValueRow('Market', model.marketTitle(channel)),
          if (other != null)
            ModernValueRow(
              'Other Party',
              shortAddress(other),
              onTap: () => copyValue(context, 'Address', other),
            ),
          ModernValueRow('Status', channel.status.label),
          if (channel.theirs case final theirs?) ModernValueRow('They Hold', model.describe(channel, theirs)),
          if (channel.channel != null) ...[
            ModernValueRow('Trades So Far', '${channel.trades}'),
            SailTooltip(
              message: reserveHelp,
              child: ModernValueRow('Reserve Each', formatter.formatSats(channel.reserveSats)),
            ),
            ModernValueRow('Fee per Trade', formatter.formatSats(channel.stepFeeSats * 2)),
            SailTooltip(
              message: windowHelp,
              child: ModernValueRow('Close Window', '${channel.window} blocks'),
            ),
          ],
          _ChannelState(channel: channel),
          if (channel.canSign || outbox != null) ...[
            const ModernGroupTitle('Other Actions'),
            if (outbox != null)
              ModernRow(
                key: const ValueKey('channel_copy'),
                icon: SailSVGAsset.copy,
                accent: true,
                title: 'Copy Message',
                subtitle: 'Send it to the other party',
                onTap: () => copyValue(context, 'Message', outbox),
              ),
          ],
          if (channel.canSign) ...[
            ModernRow(
              key: const ValueKey('channel_close_together'),
              icon: SailSVGAsset.check,
              title: 'Close Together',
              subtitle: 'Pays out at once: you sign, they send it',
              onTap: () => model.closeTogether(channel),
            ),
            ModernRow(
              key: const ValueKey('channel_close_alone'),
              icon: SailSVGAsset.x,
              title: 'Close Alone',
              subtitle: 'Pays out after ${channel.window} blocks',
              onTap: () => model.closeAlone(context, channel),
            ),
          ],
        ],
      );
    },
  );
}

/// What a channel that takes no normal trade waits for.
class _ChannelState extends StatelessWidget {
  final OwnChannel channel;

  const _ChannelState({required this.channel});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (title, text) in [
        if (channel.status == ChannelStatus.opening) (null, openingText),
        if (channel.status == ChannelStatus.unconfirmed) (null, 'The opening waits for its block.'),
        if (channel.restored) ('Restored Record', restoredText),
        if (channel.hasEvidence) (evidenceTitle, evidenceText),
        if (channel.status == ChannelStatus.closing) (closingTitle(channel), closingText(channel)),
      ]) ...[
        const SizedBox(height: 12),
        if (title != null)
          ModernText(
            title,
            bold: true,
            maxLines: 3,
            color: title == evidenceTitle ? SailTheme.of(context).colors.error : null,
          ),
        ModernText(text, size: 14, maxLines: 6),
      ],
    ],
  );
}

/// The error of the last action, and the main button of the state of the channel.
class _ChannelFooter extends StatelessWidget {
  final ChannelsViewModel model;
  final OwnChannel channel;

  const _ChannelFooter({required this.model, required this.channel});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (model.actionError case final error?) ModernFormError(error),
      if (channel.status == ChannelStatus.opening)
        ModernButton(
          'Forget This Opening',
          secondary: true,
          loading: model.working,
          onPressed: () => model.forget(context, channel),
        ),
      if (channel.status == ChannelStatus.closing && !channel.postedByMe && !channel.hasEvidence)
        ModernButton(
          'Accept and Pay Out Now',
          loading: model.working,
          onPressed: () => model.acceptPost(context, channel),
        ),
      if (channel.canSign)
        ModernButton(
          'Propose Trade',
          loading: model.working,
          onPressed: () async => ModernPanelStack.of(context).push(
            (context) => _TradePanel(model: model, id: channel.channelId),
          ),
        ),
    ],
  );
}

/// A trade with the other party: shares for sats, at a price that both agree on.
class _TradePanel extends StatelessWidget {
  final ChannelsViewModel model;
  final String id;

  const _TradePanel({required this.model, required this.id});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final pop = ModernPanelStack.of(context).pop;
      final channel = model.channels.where((channel) => channel.channelId == id).firstOrNull;
      if (channel == null || !channel.canSign) {
        return ModernPanel(
          title: 'Trade',
          close: pop,
          children: const [ModernEmpty('This channel cannot trade now.')],
        );
      }
      final labels = model.outcomeLabels(channel);
      return ModernPanel(
        key: const ValueKey('channel_trade_panel'),
        title: 'Trade',
        close: pop,
        locked: model.working,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.actionError case final error?) ModernFormError(error),
            if (model.overpriced) const ModernFormError(overpricedText),
            const ModernNote('A share pays 1 sat if it wins.'),
            const SizedBox(height: 8),
            ModernButton(
              'Propose Trade',
              loading: model.working,
              onPressed: model.canPropose
                  ? () async {
                      if (await model.propose(context, channel) && context.mounted) await pop();
                    }
                  : null,
            ),
          ],
        ),
        children: [
          ModernPillTabs(
            labels: const ['Buy Shares', 'Sell Shares'],
            selected: model.buying ? 0 : 1,
            onChanged: (index) => model.setBuying(index == 0),
          ),
          const SizedBox(height: 16),
          ModernFields(
            children: [
              ModernSelect<int>(
                key: const ValueKey('channel_outcome'),
                label: 'Outcome',
                options: {for (final (index, label) in labels.indexed) index: label},
                selected: model.outcomeIndex < labels.length ? model.outcomeIndex : 0,
                onChanged: model.setOutcome,
              ),
              ModernFieldPair(
                children: [
                  ModernField(
                    key: const ValueKey('channel_shares'),
                    controller: model.sharesController,
                    label: 'Shares',
                    hint: '100',
                    keyboardType: TextInputType.number,
                    inputFormatters: _digits,
                    onChanged: (_) => model.onTradeChanged(),
                  ),
                  ModernField(
                    key: const ValueKey('channel_sats'),
                    controller: model.satsController,
                    label: model.buying ? 'You Pay (sats)' : 'You Receive (sats)',
                    hint: '62',
                    keyboardType: TextInputType.number,
                    inputFormatters: _digits,
                    onChanged: (_) => model.onTradeChanged(),
                  ),
                ],
              ),
              ModernSelect<bool>(
                label: 'Fee',
                options: const {true: 'I Pay the Fee', false: 'They Pay the Fee'},
                selected: model.feeOnMe,
                onChanged: model.setFeeOnMe,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ModernValueRow('Price', model.tradePrice ?? noValue),
        ],
      );
    },
  );
}

Future<void> _showOpenChannel(BuildContext context, ChannelsViewModel model) => ModernColumns.show(
  context,
  ofWallet: true,
  id: 'open_channel',
  toggle: false,
  phonePage: true,
  (context, close) => ModernPanelStack(
    home: (context) => _OpenChannelPanel(model: model, close: close),
  ),
);

/// Opens a channel on one market, paid by this wallet.
class _OpenChannelPanel extends StatefulWidget {
  final ChannelsViewModel model;
  final Future<void> Function() close;

  const _OpenChannelPanel({required this.model, required this.close});

  @override
  State<_OpenChannelPanel> createState() => _OpenChannelPanelState();
}

class _OpenChannelPanelState extends State<_OpenChannelPanel> {
  late final OpenChannelModel _form = OpenChannelModel(widget.model.addresses);

  Future<void> _open(BuildContext context) async {
    if (!await _form.open(context)) return;
    unawaited(widget.model.takeOpening(_form.opened));
    if (mounted) await widget.close();
  }

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _form,
    builder: (context, _) => ModernPanel(
      key: const ValueKey('open_channel_panel'),
      title: 'Open Channel',
      close: widget.close,
      locked: _form.opening,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_form.error ?? widget.model.addressError case final error?) ModernFormError(error),
          const ModernNote(openChannelHelp),
          const SizedBox(height: 8),
          ModernButton(
            'Open Channel',
            loading: _form.opening,
            onPressed: _form.valid ? () => _open(context) : null,
          ),
        ],
      ),
      children: [
        const ModernGreyText(channelsHelp),
        const SizedBox(height: 8),
        ModernFields(
          children: [
            ModernSelect<String>(
              key: const ValueKey('open_channel_market'),
              label: 'Market',
              hint: 'Pick a live market',
              options: {for (final market in _form.liveMarkets) market.marketId: market.title},
              selected: _form.marketId,
              onChanged: (id) => unawaited(_form.pickMarket(id)),
            ),
            if (_form.addresses.length > 1)
              ModernSelect<String>(
                label: 'Your Address',
                options: {for (final address in _form.addresses) address: shortAddress(address)},
                selected: _form.party,
                onChanged: _form.setParty,
              ),
            ModernField(
              key: const ValueKey('open_channel_other'),
              controller: _form.other,
              label: 'Other Party',
              hint: 'Their Truthcoin address',
              trailing: ModernLink('Paste', onTap: () => pasteInto(_form.other)),
            ),
          ],
        ),
        const ModernGroupTitle('You Put In'),
        _Amounts(sats: _form.mySats, shares: _form.myShares, labels: _form.labels),
        const SizedBox(height: 16),
        ModernSwitchRow(
          key: const ValueKey('open_channel_they'),
          icon: SailSVGAsset.coins,
          title: 'They Start with Funds Too',
          value: _form.theyAdd,
          onChanged: _form.setTheyAdd,
        ),
        if (_form.theyAdd) ...[
          const ModernGroupTitle('They Start With'),
          _Amounts(sats: _form.theirSats, shares: _form.theirShares, labels: _form.labels),
          const ModernGreyText(theirFundsHelp),
        ],
        const SizedBox(height: 8),
        ModernSelect<int>(
          label: 'Wait After a Close by One Party',
          options: const {36: '36 blocks', 144: '144 blocks', 1008: '1,008 blocks'},
          selected: _form.window,
          onChanged: _form.setWindow,
        ),
        const ModernGreyText(closeWindowHelp),
      ],
    ),
  );
}

/// A sats field, and one share field for each outcome.
class _Amounts extends StatelessWidget {
  final TextEditingController sats;
  final List<TextEditingController> shares;
  final List<String> labels;

  const _Amounts({required this.sats, required this.shares, required this.labels});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 4),
      ModernFields(
        children: [
          for (final (label, controller) in [
            ('Sats', sats),
            for (final (index, controller) in shares.indexed)
              ('${index < labels.length ? labels[index] : 'Outcome'} Shares', controller),
          ])
            ModernField(
              controller: controller,
              label: label,
              hint: '0',
              keyboardType: TextInputType.number,
              inputFormatters: _digits,
            ),
        ],
      ),
      if (shares.isEmpty) const ModernGreyText('Pick a market to add shares.'),
    ],
  );
}
