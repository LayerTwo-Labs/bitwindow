import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show confirmTrade, shortAddress;
import 'package:truthcoin/providers/market_provider.dart';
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
  ('You put in', describeBalance(opening[0], labels)),
  ('They put in', describeBalance(opening[1], labels)),
  ('This wallet pays', '${formatCount(opening[0].sats + opening[1].sats)} sats'),
  ('Miner fee', '$channelFeeRate sat per byte'),
];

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
  final MarketProvider _markets = GetIt.I.get<MarketProvider>();
  final TextEditingController _other = TextEditingController();
  final TextEditingController _mySats = TextEditingController();
  final TextEditingController _theirSats = TextEditingController();
  List<TextEditingController> _myShares = [];
  List<TextEditingController> _theirShares = [];

  String? _marketId;
  late String? _party = widget.addresses.firstOrNull;
  bool _theyAdd = false;
  int _window = 144;
  bool _opening = false;
  String? _error;

  List<String> get _labels => [
    for (final outcome in _markets.marketDetails[_marketId]?.outcomes ?? []) outcome.label as String,
  ];

  int _number(TextEditingController controller) => int.tryParse(controller.text) ?? 0;

  bool get _valid {
    final funded =
        _number(_mySats) + _number(_theirSats) > 0 || [..._myShares, ..._theirShares].any((c) => _number(c) > 0);
    return _marketId != null && _party != null && _other.text.trim().isNotEmpty && _labels.isNotEmpty && funded;
  }

  Future<void> _pickMarket(String marketId) async {
    setState(() => _marketId = marketId);
    if (_markets.marketDetails[marketId] == null) await _markets.loadMarket(marketId);
    if (!mounted) return;
    for (final controller in [..._myShares, ..._theirShares]) {
      controller.dispose();
    }
    setState(() {
      _myShares = [for (final _ in _labels) TextEditingController()];
      _theirShares = [for (final _ in _labels) TextEditingController()];
    });
  }

  Future<void> _open() async {
    final marketId = _marketId!;
    final other = _other.text.trim();
    final mine = ChannelBalance(sats: _number(_mySats), shares: [for (final c in _myShares) _number(c)]);
    final theirs = ChannelBalance(
      sats: _theyAdd ? _number(_theirSats) : 0,
      shares: [for (final c in _theirShares) _theyAdd ? _number(c) : 0],
    );
    final confirmed = await confirmTrade(
      context,
      title: 'Open channel',
      action: 'Open',
      rows: [
        ('Market', _markets.marketDetails[marketId]?.title ?? shortAddress(marketId)),
        ('Other party', shortAddress(other)),
        ('Close window', '$_window blocks'),
        ...openingRows([mine, theirs], _labels),
      ],
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final response = await GetIt.I.get<TruthcoinRPC>().channelOpen(
        marketId: marketId,
        parties: [_party!, other],
        opening: [mine.toJson(), theirs.toJson()],
        window: _window,
        feeRate: channelFeeRate,
      );
      if (!mounted) return;
      final id = response['channel_id'].toString();
      // With no txid the other party signs first, because the opening spends their shares.
      final opened = response['txid'] != null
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
      if (opened == null) {
        showSailToast(context, 'Channel opening sent', variant: SailToastVariant.success);
      }
      Navigator.of(context).pop(opened);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = extractConnectException(e);
        _opening = false;
      });
    }
  }

  @override
  void dispose() {
    for (final controller in [_other, _mySats, _theirSats, ..._myShares, ..._theirShares]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = _markets.markets.where((market) => market.state.toLowerCase() == 'trading').toList();
    final labels = _labels;

    return SailDialog(
      title: 'Open channel',
      subtitle: 'This wallet pays the sats and the miner fee. Each side gets its part back at the close.',
      maxWidth: 520,
      error: _error ?? widget.addressError,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Cancel',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(context).pop(),
        ),
        SailButton(plainLabel: true, label: 'Open channel', loading: _opening, disabled: !_valid, onPressed: _open),
      ],
      child: SingleChildScrollView(
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailText.secondary12('Market'),
            SailDropdownButton<String>(
              value: _marketId,
              hint: 'Pick a live market',
              items: [for (final market in live) SailDropdownItem<String>(value: market.marketId, label: market.title)],
              onChanged: (id) {
                if (id != null) _pickMarket(id);
              },
            ),
            if (widget.addresses.length > 1) ...[
              SailText.secondary12('Your address'),
              SailDropdownButton<String>(
                value: _party,
                items: [
                  for (final address in widget.addresses)
                    SailDropdownItem<String>(value: address, label: address, monospace: true),
                ],
                onChanged: (address) => setState(() => _party = address),
              ),
            ],
            SailTextField(
              controller: _other,
              label: 'Other party',
              hintText: 'Their Truthcoin address',
              monospace: true,
              suffixWidget: PasteButton(
                onPaste: (text) => setState(() => _other.text = text.trim()),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SailDetailHeading('You put in'),
            _Amounts(sats: _mySats, shares: _myShares, labels: labels, onChanged: () => setState(() {})),
            Segments<bool>(
              expand: true,
              items: const [(false, 'Only I fund it'), (true, 'They start with funds too')],
              value: _theyAdd,
              onChanged: (value) => setState(() => _theyAdd = value),
            ),
            if (_theyAdd) ...[
              const SailDetailHeading('They start with'),
              _Amounts(sats: _theirSats, shares: _theirShares, labels: labels, onChanged: () => setState(() {})),
              SailText.secondary12(
                'Their sats come from this wallet. Their shares come from them, so they sign first.',
              ),
            ],
            SailText.secondary12('Wait after a close by one party'),
            Segments<int>(
              expand: true,
              items: const [(36, '36 blocks'), (144, '144 blocks'), (1008, '1,008 blocks')],
              value: _window,
              onChanged: (value) => setState(() => _window = value),
            ),
            SailText.secondary12('Keep the app running during that wait, so it can answer a stale close.'),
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
  final VoidCallback onChanged;

  const _Amounts({required this.sats, required this.shares, required this.labels, required this.onChanged});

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
          onChanged: (_) => onChanged(),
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
                    onChanged: (_) => onChanged(),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
