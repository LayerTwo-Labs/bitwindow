import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';

/// The sats that [text] holds in [unit], or null when it holds no amount.
int? parseAmount(String text, BitcoinUnit unit) {
  final value = double.tryParse(text);
  return value == null ? null : (unit == BitcoinUnit.btc ? btcToSatoshi(value) : value.toInt());
}

/// [sats] in [unit] as the user types it, with no zeros at the end.
String amountInput(int sats, BitcoinUnit unit) =>
    unit == BitcoinUnit.sats ? '$sats' : satoshiToBTC(sats).toStringAsFixed(8).replaceFirst(RegExp(r'\.?0+$'), '');

/// Takes an amount in [unit]. An edit that gives no amount, such as "1000.50" sats, changes nothing.
class AmountInputFormatter extends TextInputFormatter {
  final BitcoinUnit unit;

  const AmountInputFormatter(this.unit);

  static final RegExp _btc = RegExp(r'^\d{0,8}(\.\d{0,8})?$');
  static final RegExp _sats = RegExp(r'^\d{0,16}$');

  /// [text] without spaces, with a dot before the decimals. The app groups decimals with a comma, as "0.1500,0000".
  static String _plain(String text) {
    final dense = text.replaceAll(RegExp(r'\s'), '');
    final dot = dense.indexOf('.');
    return dot >= 0 && dense.indexOf(',') > dot ? dense.replaceAll(',', '') : dense.replaceAll(',', '.');
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = _plain(newValue.text);
    if (!(unit == BitcoinUnit.btc ? _btc : _sats).hasMatch(text)) {
      return oldValue;
    }
    return text.length == newValue.text.length
        ? newValue.copyWith(text: text)
        : TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
  }
}

/// The amount of a form, as text in [unit].
abstract interface class FormAmount implements Listenable {
  TextEditingController get text;
  BitcoinUnit get unit;

  /// Null while the field holds no amount.
  int? get sats;
  set sats(int? value);
}

/// The amount of a form. It keeps its value when the unit of the app changes.
class AmountController extends ChangeNotifier implements FormAmount {
  final FormatterProvider _formatter = GetIt.I.get<FormatterProvider>();
  @override
  final TextEditingController text = TextEditingController();
  late BitcoinUnit _unit = _formatter.currentUnit;
  int? _sats;

  /// The amount that Max filled in, which follows the maximum until the user changes it. Null for a typed amount.
  int? _maxFilled;

  AmountController() {
    text.addListener(_read);
    _formatter.addListener(_changeUnit);
  }

  @override
  BitcoinUnit get unit => _unit;

  @override
  int? get sats => _sats;

  @override
  set sats(int? value) => text.text = value == null ? '' : amountInput(value, _unit);

  void fillMax(int max) {
    _maxFilled = max;
    sats = max;
  }

  void dropMax() => _maxFilled = null;

  /// Moves an amount that Max filled in to [max]. Returns true when the amount changes.
  bool followMax(int? max) {
    if (_maxFilled == null) {
      return false;
    }
    if (_sats != _maxFilled) {
      _maxFilled = null;
      return false;
    }
    if (max == null || max == _maxFilled) {
      return false;
    }
    fillMax(max);
    return true;
  }

  void _read() {
    final sats = parseAmount(text.text, _unit);
    if (sats != _sats) {
      _sats = sats;
      notifyListeners();
    }
  }

  void _changeUnit() {
    if (_unit == _formatter.currentUnit) {
      return;
    }
    final sats = _sats;
    _unit = _formatter.currentUnit;
    text.text = sats == null ? '' : amountInput(sats, _unit);
    notifyListeners();
  }

  @override
  void dispose() {
    _formatter.removeListener(_changeUnit);
    text.dispose();
    super.dispose();
  }
}

/// The amount in a field of another model, which keeps [text] in the unit of the app.
class LinkedAmount extends ChangeNotifier implements FormAmount {
  final FormatterProvider _formatter = GetIt.I.get<FormatterProvider>();
  @override
  final TextEditingController text;

  LinkedAmount(this.text) {
    text.addListener(notifyListeners);
    _formatter.addListener(notifyListeners);
  }

  @override
  BitcoinUnit get unit => _formatter.currentUnit;

  @override
  int? get sats => parseAmount(text.text, unit);

  @override
  set sats(int? value) => text.text = value == null ? '' : amountInput(value, unit);

  @override
  void dispose() {
    text.removeListener(notifyListeners);
    _formatter.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The large amount at the top of a form, with the same amount in the other unit and Max under it.
class ModernAmountField extends StatefulWidget {
  final FormAmount controller;

  /// What Max fills in. Null leaves out Max.
  final int? maxSats;

  /// Fills in the amount in place of [maxSats].
  final Future<void> Function()? onMax;

  /// Says what the amount is, on the line under it.
  final String? label;

  const ModernAmountField({super.key, required this.controller, this.maxSats, this.onMax, this.label});

  @override
  State<ModernAmountField> createState() => _ModernAmountFieldState();
}

class _ModernAmountFieldState extends State<ModernAmountField> {
  final FocusNode _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() => setState(() => _editing = _focus.hasFocus);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller, widget.controller.text]),
    builder: (context, _) {
      final theme = SailTheme.of(context);
      final amount = widget.controller;
      final sats = amount.sats;
      final max = widget.maxSats;
      final other = amount.unit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
      TextStyle style(Color color) => TextStyle(
        fontSize: 40,
        height: 1.25,
        fontWeight: SailStyleValues.boldWeight,
        color: color,
        fontFamily: theme.chrome.textFamily(),
      );
      return Column(
        children: [
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: sats != null && !_editing
                ? SailTappable(
                    key: const ValueKey('amount_shown'),
                    onTap: () async {
                      setState(() => _editing = true);
                      _focus.requestFocus();
                    },
                    child: ModernText(formatBitcoinWithUnit(satoshiToBTC(sats), amount.unit), size: 40, bold: true),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IntrinsicWidth(
                        child: TextField(
                          key: const ValueKey('amount_field'),
                          controller: amount.text,
                          focusNode: _focus,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [AmountInputFormatter(amount.unit)],
                          cursorColor: theme.colors.text,
                          style: style(theme.colors.text),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: '0',
                            hintStyle: style(theme.colors.textTertiary),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ModernText(amount.unit.symbol, size: 40, bold: true),
                    ],
                  ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 16,
            children: [
              if (widget.label case final label?) ModernText(label, color: theme.colors.textSecondary),
              Flexible(
                child: UnitSwitch(
                  key: const ValueKey('amount_unit'),
                  text: formatBitcoinWithUnit(satoshiToBTC(sats ?? 0), other),
                ),
              ),
              if (widget.onMax != null || (max != null && max > 0))
                ModernLink(
                  'Max',
                  key: const ValueKey('amount_max'),
                  onTap: () async {
                    _focus.unfocus();
                    if (widget.onMax case final onMax?) {
                      await onMax();
                    } else {
                      amount.sats = max;
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      );
    },
  );
}

/// Puts the text of the clipboard in [controller], as [formatters] allow it.
Future<void> pasteInto(TextEditingController controller, {List<TextInputFormatter> formatters = const []}) async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  if (data?.text?.trim() case final text? when text.isNotEmpty) {
    controller.value = formatters.fold(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      (value, formatter) => formatter.formatEditUpdate(controller.value, value),
    );
  }
}

/// A row of a form that holds a text field: an icon, a small label, the field and a button at the end.
class ModernFieldRow extends StatelessWidget {
  final SailSVGAsset icon;
  final String label;
  final String hint;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter> inputFormatters;
  final TextInputType? keyboardType;

  /// Shows under the field.
  final String? detail;

  /// Shows under the field in red, in place of [detail].
  final String? error;

  /// Shows at the end of the row. Null shows a paste button while the field is empty.
  final Widget? trailing;

  const ModernFieldRow({
    super.key,
    required this.icon,
    required this.label,
    required this.hint,
    required this.controller,
    this.focusNode,
    this.onSubmitted,
    this.inputFormatters = const [],
    this.keyboardType,
    this.detail,
    this.error,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final under = error == null ? detail : plainError(error!);
    TextStyle style(Color color) =>
        TextStyle(fontSize: 14, height: 1.35, color: color, fontFamily: theme.chrome.textFamily());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ModernIconCircle(icon: icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ModernText(label),
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  onSubmitted: onSubmitted,
                  keyboardType: keyboardType,
                  inputFormatters: inputFormatters,
                  cursorColor: theme.colors.text,
                  style: style(theme.colors.text),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: hint,
                    hintStyle: style(theme.colors.textSecondary),
                  ),
                ),
                if (under != null && under.isNotEmpty)
                  ModernText(
                    under,
                    size: 13,
                    maxLines: 4,
                    color: error == null ? theme.colors.textSecondary : theme.colors.error,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing ??
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) => controller.text.isEmpty
                    ? ModernLink('Paste', onTap: () => pasteInto(controller, formatters: inputFormatters))
                    : SailTappable(
                        // A field saves its text when it loses the focus.
                        onTap: () async {
                          controller.clear();
                          focusNode?.requestFocus();
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: SailSVG.fromAsset(
                            SailSVGAsset.x,
                            width: 14,
                            height: 14,
                            color: theme.colors.textSecondary,
                          ),
                        ),
                      ),
              ),
        ],
      ),
    );
  }
}

/// A field row for a saved text, such as a label. A Save link shows after an edit.
class ModernSavedRow extends StatefulWidget {
  final SailSVGAsset icon;
  final String label;
  final String hint;

  /// The saved text. A change of it shows, unless the user edits the field.
  final String value;

  /// Gives the error, or null.
  final Future<String?> Function(String text) onSave;

  const ModernSavedRow({
    super.key,
    this.icon = SailSVGAsset.iconPen,
    required this.label,
    this.hint = '',
    required this.value,
    required this.onSave,
  });

  @override
  State<ModernSavedRow> createState() => _ModernSavedRowState();
}

class _ModernSavedRowState extends State<ModernSavedRow> {
  late final TextEditingController _text = TextEditingController(text: widget.value);
  String? _error;
  bool _saving = false;

  /// The text of the last save, so the field takes the value that the save stored.
  String? _saved;

  @override
  void didUpdateWidget(ModernSavedRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && (_text.text == oldWidget.value || _text.text.trim() == _saved)) {
      _text.text = widget.value;
      _saved = null;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _saved = _text.text.trim();
    setState(() => _saving = true);
    final error = await widget.onSave(text);
    if (mounted) {
      setState(() {
        _saving = false;
        _error = error;
        if (error != null) {
          _saved = null;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _text,
    builder: (context, _) => ModernFieldRow(
      icon: widget.icon,
      label: widget.label,
      hint: widget.hint,
      controller: _text,
      error: _error,
      onSubmitted: (_) => _save(),
      trailing: _text.text.trim() == widget.value
          ? const SizedBox.shrink()
          : ModernLink('Save', onTap: _saving ? null : _save),
    ),
  );
}

/// A grey label and a value on one line, such as the balance after a payment.
class ModernSumRow extends StatelessWidget {
  final String label;
  final String value;

  final Future<void> Function()? onTap;

  /// Shows a chevron on a row with [onTap].
  final bool chevron;

  const ModernSumRow(this.label, this.value, {super.key, this.onTap, this.chevron = true});

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return SailTappable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ModernText(label, color: grey),
            const SizedBox(width: 16),
            Expanded(child: ModernText(value, align: TextAlign.end, maxLines: 3)),
            if (onTap != null && chevron) ...[
              const SizedBox(width: 8),
              SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 12, height: 12, color: grey),
            ],
          ],
        ),
      ),
    );
  }
}

/// A grey label with a fee in BTC. A tap on the fee opens its field.
class ModernFeeRow extends StatelessWidget {
  final String label;
  final TextEditingController controller;

  const ModernFeeRow(this.label, {super.key, required this.controller});

  @override
  Widget build(BuildContext context) => ModernEditRow(
    label,
    controller: controller,
    inputFormatters: const [AmountInputFormatter(BitcoinUnit.btc)],
    shown: (text) => switch (double.tryParse(text)) {
      final fee? => formatBitcoinWithUnit(fee, BitcoinUnit.btc),
      null => null,
    },
  );
}

/// The error of a form, above its button.
class ModernFormError extends StatelessWidget {
  final String text;

  const ModernFormError(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ModernText(
      plainError(text),
      size: 14,
      maxLines: 6,
      align: TextAlign.center,
      color: SailTheme.of(context).colors.error,
    ),
  );
}

/// The end of a form that did its work: a green check, what happened, and rows with the details.
class ModernDone extends StatelessWidget {
  final String title;
  final String? address;
  final List<Widget> rows;

  const ModernDone({super.key, required this.title, this.address, this.rows = const []});

  @override
  Widget build(BuildContext context) {
    final address = this.address;
    return Column(
      key: const ValueKey('form_done'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Align(alignment: Alignment.centerLeft, child: ModernDoneMark()),
        const SizedBox(height: 20),
        ModernText(title, size: 28, maxLines: 4),
        if (address != null) ...[const SizedBox(height: 8), ModernAddress(address)],
        const SizedBox(height: 16),
        ...rows,
      ],
    );
  }
}

/// The green check of a step that is done.
class ModernDoneMark extends StatelessWidget {
  const ModernDoneMark({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 56,
    height: 56,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: SailTheme.of(context).colors.success),
    child: SailSVG.fromAsset(SailSVGAsset.check, width: 24, height: 24, color: SailColorScheme.white),
  );
}

/// Holds a QR code with [ink] modules on a white field in both modes, so that a scanner reads it.
class ModernQrField extends StatelessWidget {
  static const Color ink = SailColorScheme.black;
  static const double quietZone = 12;

  final Widget child;

  const ModernQrField({super.key, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: SailColorScheme.white, borderRadius: BorderRadius.all(Radius.circular(12))),
    child: Padding(padding: const EdgeInsets.all(quietZone), child: child),
  );
}

/// An address as a QR code over its text.
class ModernQr extends StatelessWidget {
  /// What the code holds. Null shows [error], or a spinner.
  final String? data;
  final String? error;

  /// Shows under the code. Null shows the code only.
  final String? address;

  /// What [address] is, in the notice of its copy.
  final String label;

  /// The copy of [address] leaves the clipboard after a minute.
  final bool secret;

  const ModernQr({
    super.key,
    required this.data,
    required this.address,
    this.label = 'Address',
    this.secret = false,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final data = this.data;
    const field = ModernQrField.quietZone;
    return Column(
      children: [
        const SizedBox(height: 16 - field),
        if (data != null)
          ModernQrField(
            child: SizedBox.square(
              dimension: 190,
              child: QrImageView(
                data: data,
                padding: EdgeInsets.zero,
                eyeStyle: const QrEyeStyle(color: ModernQrField.ink, eyeShape: QrEyeShape.square),
                dataModuleStyle: const QrDataModuleStyle(
                  color: ModernQrField.ink,
                  dataModuleShape: QrDataModuleShape.square,
                ),
              ),
            ),
          )
        else
          SizedBox.square(
            dimension: 190 + 2 * field,
            child: Center(
              child: error == null
                  ? const LoadingIndicator()
                  : ModernText(
                      plainError(error!),
                      size: 14,
                      maxLines: 8,
                      align: TextAlign.center,
                      color: theme.colors.error,
                    ),
            ),
          ),
        const SizedBox(height: 28 - field),
        if (address case final address? when data != null) ...[
          SailTappable(
            key: const ValueKey('qr_address'),
            onTap: () => copyValue(context, label, address, secret: secret),
            child: ModernAddress(address, align: TextAlign.center),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

/// An amount in the other unit. A tap makes it the unit of the app.
class UnitSwitch extends StatelessWidget {
  final String text;

  const UnitSwitch({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final settings = GetIt.I.get<SettingsProvider>();
    final grey = SailTheme.of(context).colors.textSecondary;
    return SailTappable(
      onTap: () =>
          settings.updateBitcoinUnit(settings.bitcoinUnit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: ModernText(text, color: grey)),
          const SizedBox(width: 6),
          RotatedBox(
            quarterTurns: 1,
            child: SailSVG.fromAsset(SailSVGAsset.arrowRightLeft, width: 12, height: 12, color: grey),
          ),
        ],
      ),
    );
  }
}
