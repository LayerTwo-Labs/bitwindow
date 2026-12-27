import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/market_detail_page.dart' show shortAddress;
import 'package:truthcoin/widgets/confirm_trade.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart' show parseCount;

/// Whole Votecoin units with thousands separators: 250,000.
String formatVotecoin(int amount) => NumberFormat.decimalPattern('en_US').format(amount);

const String noVotecoin = 'This wallet holds no Votecoin.';
const String sendVotecoinHelp = 'Sending Votecoin gives away that share of your vote weight.';

/// The form that sends Votecoin.
class SendVotecoinModel extends ChangeNotifier {
  final TruthcoinRPC _rpc = GetIt.I.get<TruthcoinRPC>();
  late final TextEditingController dest = TextEditingController()..addListener(notifyListeners);
  late final TextEditingController amount = TextEditingController()..addListener(notifyListeners);

  /// Each wallet address that holds Votecoin, with its balance, largest first.
  List<(String, int)> holders = [];
  bool sending = false;
  String? error;
  String? _picked;
  bool _disposed = false;

  /// The address a send spends from: the picked one, else the largest holder.
  String? get sender => holders.any((h) => h.$1 == _picked) ? _picked : holders.firstOrNull?.$1;

  int get sendable => holders.where((h) => h.$1 == sender).firstOrNull?.$2 ?? 0;
  int get _total => holders.fold(0, (sum, holder) => sum + holder.$2);
  int get units => parseCount(amount.text.trim()) ?? 0;
  bool get canSend => dest.text.trim().isNotEmpty && units > 0 && units <= sendable;
  String? get tooMuch => units > sendable ? 'The address holds ${formatVotecoin(sendable)} Votecoin.' : null;

  void pick(String? address) {
    _picked = address;
    notifyListeners();
  }

  void fillMax() => amount.text = formatVotecoin(sendable);

  /// Asks, then sends. Answers true once the send lands and [onSent] is done.
  Future<bool> send(BuildContext context, Future<void> Function() onSent) async {
    final sender = this.sender;
    final dest = this.dest.text.trim();
    final units = this.units;
    final confirmed = await confirmTrade(
      context,
      title: 'Send Votecoin',
      action: 'Send',
      rows: [
        ('Amount', '${formatVotecoin(units)} Votecoin'),
        ('To', dest),
        if (holders.length > 1 && sender != null) ('From', shortAddress(sender)),
        ('Vote Weight You Keep', '${formatVotecoin(_total - units)} Votecoin'),
      ],
      note: 'Check the transfer before it goes to the chain.',
    );
    if (!confirmed || _disposed) return false;

    sending = true;
    error = null;
    notifyListeners();
    var sent = false;
    try {
      // The node asks for the sender when more than one address holds Votecoin.
      final txid = await _rpc.transferVotecoin(dest: dest, amount: units, sender: holders.length > 1 ? sender : null);
      sent = true;
      if (!_disposed) {
        this.dest.clear();
        amount.clear();
      }
      if (context.mounted) {
        showSailToast(
          context,
          'Votecoin sent: ${txid.length > 16 ? txid.substring(0, 16) : txid}',
          variant: SailToastVariant.success,
        );
      }
      await onSent();
    } catch (e) {
      error = 'Failed to send Votecoin: ${extractConnectException(e)}';
    }
    sending = false;
    if (!_disposed) notifyListeners();
    return sent;
  }

  @override
  void dispose() {
    _disposed = true;
    dest.dispose();
    amount.dispose();
    super.dispose();
  }
}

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
  final SendVotecoinModel _model = SendVotecoinModel();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _model.holders = widget.holders;
    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) => _form(context),
    );
  }

  Widget _form(BuildContext context) {
    if (_model.holders.isEmpty) {
      return SailCard(
        title: 'Send Votecoin',
        child: SailText.secondary13(noVotecoin),
      );
    }

    return SailCard(
      title: 'Send Votecoin',
      subtitle: sendVotecoinHelp,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          if (_model.holders.length > 1) ...[
            SailText.secondary12('From'),
            SailDropdownButton<String>(
              value: _model.sender,
              items: [
                for (final holder in _model.holders)
                  SailDropdownItem<String>(
                    value: holder.$1,
                    label: '${shortAddress(holder.$1)} · ${formatVotecoin(holder.$2)}',
                  ),
              ],
              onChanged: (address) => _model.pick(address),
            ),
          ],
          SailTextField(
            controller: _model.dest,
            label: 'To Address',
            hintText: 'Truthcoin address',
            suffixWidget: PasteButton(
              onPaste: (text) => _model.dest.text = text.trim(),
            ),
          ),
          SailTextField(
            controller: _model.amount,
            label: 'Amount (Votecoin)',
            hintText: '5000',
            textFieldType: TextFieldType.number,
            suffixWidget: SailButton(
              plainLabel: true,
              label: 'Max',
              variant: ButtonVariant.link,
              onPressed: () async => _model.fillMax(),
            ),
          ),
          if (_model.tooMuch case final error?) SailInlineError(error),
          if (_model.error case final error?) SailInlineError(error),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              plainLabel: true,
              label: 'Send Votecoin',
              loading: _model.sending,
              disabled: !_model.canSend,
              onPressed: () async => _model.send(context, widget.onSent),
            ),
          ),
        ],
      ),
    );
  }
}
