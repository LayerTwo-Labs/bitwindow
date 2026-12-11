import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show confirmTrade, shortAddress;

/// Whole Votecoin units with thousands separators: 250,000.
String formatVotecoin(int amount) => NumberFormat.decimalPattern('en_US').format(amount);

/// Sends Votecoin from one wallet address to another holder.
class SendVotecoinCard extends StatefulWidget {
  /// Each wallet address that holds Votecoin, with its balance, largest first.
  final List<(String, int)> holders;

  /// Runs after a send lands, so the page reads the balances again.
  final Future<void> Function() onSent;

  const SendVotecoinCard({super.key, required this.holders, required this.onSent});

  @override
  State<SendVotecoinCard> createState() => _SendVotecoinCardState();
}

class _SendVotecoinCardState extends State<SendVotecoinCard> {
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();
  final TextEditingController _dest = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  String? _picked;
  bool _sending = false;
  String? _error;

  List<(String, int)> get _holders => widget.holders;

  /// The address a send spends from: the picked one, else the largest holder.
  String? get _sender => _holders.any((h) => h.$1 == _picked) ? _picked : _holders.firstOrNull?.$1;

  int get _sendable => _holders.where((h) => h.$1 == _sender).firstOrNull?.$2 ?? 0;
  int get _total => _holders.fold(0, (sum, holder) => sum + holder.$2);
  int get _units => int.tryParse(_amount.text.trim()) ?? 0;
  bool get _canSend => _dest.text.trim().isNotEmpty && _units > 0 && _units <= _sendable;

  Future<void> _send() async {
    final sender = _sender;
    final dest = _dest.text.trim();
    final units = _units;
    final confirmed = await confirmTrade(
      context,
      title: 'Send Votecoin',
      action: 'Send',
      rows: [
        ('Amount', '${formatVotecoin(units)} Votecoin'),
        ('To', dest),
        if (_holders.length > 1 && sender != null) ('From', shortAddress(sender)),
        ('Vote weight you keep', '${formatVotecoin(_total - units)} Votecoin'),
      ],
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      // The node asks for the sender when more than one address holds Votecoin.
      final txid = await _rpc.transferVotecoin(
        dest: dest,
        amount: units,
        sender: _holders.length > 1 ? sender : null,
      );
      _dest.clear();
      _amount.clear();
      if (mounted) {
        showSailToast(
          context,
          'Votecoin sent: ${txid.length > 16 ? txid.substring(0, 16) : txid}',
          variant: SailToastVariant.success,
        );
      }
      await widget.onSent();
    } catch (e) {
      _error = 'Failed to send Votecoin: ${extractConnectException(e)}';
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  void dispose() {
    _dest.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_holders.isEmpty) {
      return SailCard(
        title: 'Send Votecoin',
        child: SailText.secondary13('This wallet holds no Votecoin.'),
      );
    }

    return SailCard(
      title: 'Send Votecoin',
      subtitle: 'Sending Votecoin gives away that share of your vote weight.',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          if (_holders.length > 1) ...[
            SailText.secondary12('From'),
            SailDropdownButton<String>(
              value: _sender,
              items: [
                for (final holder in _holders)
                  SailDropdownItem<String>(
                    value: holder.$1,
                    label: '${shortAddress(holder.$1)} · ${formatVotecoin(holder.$2)}',
                  ),
              ],
              onChanged: (address) => setState(() => _picked = address),
            ),
          ],
          SailTextField(
            controller: _dest,
            label: 'To address',
            hintText: 'Truthcoin address',
            suffixWidget: PasteButton(
              onPaste: (text) => setState(() => _dest.text = text.trim()),
            ),
            onChanged: (_) => setState(() {}),
          ),
          SailTextField(
            controller: _amount,
            label: 'Amount (Votecoin)',
            hintText: '5000',
            textFieldType: TextFieldType.number,
            suffixWidget: SailButton(
              plainLabel: true,
              label: 'Max',
              variant: ButtonVariant.link,
              onPressed: () async => setState(() => _amount.text = '$_sendable'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_units > _sendable) SailInlineError('The address holds ${formatVotecoin(_sendable)} Votecoin.'),
          if (_error != null) SailInlineError(_error!),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              plainLabel: true,
              label: 'Send Votecoin',
              loading: _sending,
              disabled: !_canSend,
              onPressed: _send,
            ),
          ),
        ],
      ),
    );
  }
}
