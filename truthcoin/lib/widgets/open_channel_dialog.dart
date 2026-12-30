import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/models/voting.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show shortAddress;
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/widgets/confirm_trade.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// The miner fee rate of an opening, in sats per byte.
const int channelFeeRate = 1;

/// An opening that waits for the signature of the other party.
class OpenedChannel {
  final ChannelMessage message;
  final String marketId;

  /// The balance of each party, this wallet first.
  final List<ChannelBalance> opening;

  const OpenedChannel({required this.message, required this.marketId, required this.opening});
}

/// What each party puts in, what this wallet pays, and the fee rate. [opening] holds this wallet first.
List<(String, String)> openingRows(List<ChannelBalance> opening, List<String> labels) => [
  ('You Put In', describeBalance(opening[0], labels)),
  ('They Put In', describeBalance(opening[1], labels)),
  ('This Wallet Pays', '${formatCount(opening[0].sats + opening[1].sats)} sats'),
  ('Miner Fee', '$channelFeeRate sat per byte'),
];

const String openChannelHelp =
    'This wallet pays the sats and the miner fee. Each side gets its part back at the close.';
const String theirFundsHelp = 'Their sats come from this wallet. Their shares come from them, so they sign first.';
const String closeWindowHelp = 'Keep the app running during that wait, so it can answer a stale close.';

/// The form that opens a channel, paid by this wallet.
class OpenChannelModel extends ChangeNotifier {
  final MarketProvider _markets = GetIt.I.get<MarketProvider>();
  final List<String> addresses;

  OpenChannelModel(this.addresses);

  late final TextEditingController other = _controller();
  late final TextEditingController mySats = _controller();
  late final TextEditingController theirSats = _controller();
  List<TextEditingController> myShares = [];
  List<TextEditingController> theirShares = [];

  String? marketId;
  late String? party = addresses.firstOrNull;
  bool theyAdd = false;
  int window = 144;
  bool opening = false;
  String? error;

  /// The opening of the last [open], when the other party must sign it.
  OpenedChannel? opened;
  bool _disposed = false;

  TextEditingController _controller() => TextEditingController()..addListener(notifyListeners);

  List<MarketSummary> get liveMarkets => [
    for (final market in _markets.markets)
      if (market.state.toLowerCase() == 'trading') market,
  ];

  List<String> get labels => [
    for (final outcome in _markets.marketDetails[marketId]?.outcomes ?? []) outcome.label as String,
  ];

  int _number(TextEditingController controller) => int.tryParse(controller.text) ?? 0;

  bool get valid {
    final funded = _number(mySats) + _number(theirSats) > 0 || [...myShares, ...theirShares].any((c) => _number(c) > 0);
    return marketId != null && party != null && other.text.trim().isNotEmpty && labels.isNotEmpty && funded;
  }

  void setParty(String? address) {
    party = address;
    notifyListeners();
  }

  void setTheyAdd(bool value) {
    theyAdd = value;
    notifyListeners();
  }

  void setWindow(int blocks) {
    window = blocks;
    notifyListeners();
  }

  Future<void> pickMarket(String id) async {
    marketId = id;
    notifyListeners();
    if (_markets.marketDetails[id] == null) await _markets.loadMarket(id);
    if (_disposed) return;
    for (final controller in [...myShares, ...theirShares]) {
      WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    }
    myShares = [for (final _ in labels) _controller()];
    theirShares = [for (final _ in labels) _controller()];
    notifyListeners();
  }

  /// Asks, then builds the opening. Answers true once the node takes it.
  Future<bool> open(BuildContext context) async {
    final marketId = this.marketId!;
    final other = this.other.text.trim();
    final mine = ChannelBalance(sats: _number(mySats), shares: [for (final c in myShares) _number(c)]);
    final theirs = ChannelBalance(
      sats: theyAdd ? _number(theirSats) : 0,
      shares: [for (final c in theirShares) theyAdd ? _number(c) : 0],
    );
    final party = this.party!;
    final window = this.window;
    final confirmed = await confirmTrade(
      context,
      title: 'Open Channel',
      action: 'Open',
      rows: [
        ('Market', _markets.marketDetails[marketId]?.title ?? shortAddress(marketId)),
        ('Other Party', shortAddress(other)),
        ('Close Window', '$window blocks'),
        ...openingRows([mine, theirs], labels),
      ],
    );
    if (!confirmed || _disposed) return false;

    opening = true;
    error = null;
    notifyListeners();
    var ok = false;
    try {
      final response = await GetIt.I.get<TruthcoinRPC>().channelOpen(
        marketId: marketId,
        parties: [party, other],
        opening: [mine.toJson(), theirs.toJson()],
        window: window,
        feeRate: channelFeeRate,
      );
      final id = response['channel_id'].toString();
      // With no txid the other party signs first, because the opening spends their shares.
      opened = response['txid'] != null
          ? null
          : OpenedChannel(
              message: ChannelMessage(ChannelMessageKind.open, id, {
                'transaction': response['transaction'],
                'party': other,
                'balance': theirs.toJson(),
              }),
              marketId: marketId,
              opening: [mine, theirs],
            );
      if (opened == null && context.mounted) {
        showSailToast(context, 'Channel opening sent', variant: SailToastVariant.success);
      }
      ok = true;
    } catch (e) {
      error = extractConnectException(e);
    }
    opening = false;
    if (!_disposed) notifyListeners();
    return ok;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final controller in [other, mySats, theirSats, ...myShares, ...theirShares]) {
      controller.dispose();
    }
    super.dispose();
  }
}

/// Opens the form. Answers the opening when the other party must sign, else null.
Future<OpenedChannel?> showOpenChannelDialog(
  BuildContext context, {
  required List<String> addresses,
  String? addressError,
}) {
  return showThemedDialog<OpenedChannel>(
    context: context,
    builder: (context) => OpenChannelDialog(addresses: addresses, addressError: addressError),
  );
}

/// Builds the opening of a channel, paid by this wallet.
class OpenChannelDialog extends StatefulWidget {
  final List<String> addresses;
  final String? addressError;

  const OpenChannelDialog({super.key, required this.addresses, this.addressError});

  @override
  State<OpenChannelDialog> createState() => _OpenChannelDialogState();
}

class _OpenChannelDialogState extends State<OpenChannelDialog> {
  late final OpenChannelModel _model = OpenChannelModel(widget.addresses);

  Future<void> _open() async {
    if (await _model.open(context) && mounted) Navigator.of(context).pop(_model.opened);
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: _model, builder: (context, _) => _form(context));

  Widget _form(BuildContext context) {
    final live = _model.liveMarkets;
    final labels = _model.labels;

    return SailDialog(
      title: 'Open Channel',
      subtitle: openChannelHelp,
      maxWidth: 520,
      error: _model.error ?? widget.addressError,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(
          plainLabel: true,
          label: 'Open Channel',
          loading: _model.opening,
          disabled: !_model.valid,
          onPressed: _open,
        ),
      ],
      child: SingleChildScrollView(
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailText.secondary12('Market'),
            SailDropdownButton<String>(
              value: _model.marketId,
              hint: 'Pick a live market',
              items: [for (final market in live) SailDropdownItem<String>(value: market.marketId, label: market.title)],
              onChanged: (id) {
                if (id != null) unawaited(_model.pickMarket(id));
              },
            ),
            if (widget.addresses.length > 1) ...[
              SailText.secondary12('Your Address'),
              SailDropdownButton<String>(
                value: _model.party,
                items: [
                  for (final address in widget.addresses)
                    SailDropdownItem<String>(value: address, label: address, monospace: true),
                ],
                onChanged: (address) => _model.setParty(address),
              ),
            ],
            SailTextField(
              controller: _model.other,
              label: 'Other Party',
              hintText: 'Their Truthcoin address',
              monospace: true,
              suffixWidget: PasteButton(
                onPaste: (text) => _model.other.text = text.trim(),
              ),
            ),
            const SailDetailHeading('You Put In'),
            _Amounts(sats: _model.mySats, shares: _model.myShares, labels: labels),
            Segments<bool>(
              expand: true,
              items: const [(false, 'Only I Fund It'), (true, 'They Start with Funds Too')],
              value: _model.theyAdd,
              onChanged: _model.setTheyAdd,
            ),
            if (_model.theyAdd) ...[
              const SailDetailHeading('They Start With'),
              _Amounts(sats: _model.theirSats, shares: _model.theirShares, labels: labels),
              SailText.secondary12(theirFundsHelp),
            ],
            SailText.secondary12('Wait After a Close by One Party'),
            Segments<int>(
              expand: true,
              items: const [(36, '36 blocks'), (144, '144 blocks'), (1008, '1,008 blocks')],
              value: _model.window,
              onChanged: _model.setWindow,
            ),
            SailText.secondary12(closeWindowHelp),
          ],
        ),
      ),
    );
  }
}

/// A sats field and one share field per outcome.
class _Amounts extends StatelessWidget {
  final TextEditingController sats;
  final List<TextEditingController> shares;
  final List<String> labels;

  const _Amounts({required this.sats, required this.shares, required this.labels});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      children: [
        SailTextField(
          controller: sats,
          label: 'Sats',
          hintText: '0',
          textFieldType: TextFieldType.number,
        ),
        if (shares.isEmpty)
          SailText.secondary12('Pick a market to add shares.')
        else
          Wrap(
            spacing: SailStyleValues.padding08,
            runSpacing: SailStyleValues.padding08,
            children: [
              for (final (index, controller) in shares.indexed)
                SizedBox(
                  width: 150,
                  child: SailTextField(
                    controller: controller,
                    label: '${index < labels.length ? labels[index] : 'Outcome'} shares',
                    hintText: '0',
                    textFieldType: TextFieldType.number,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
