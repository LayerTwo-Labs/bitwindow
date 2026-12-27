import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/utils/ripemd160.dart';
import 'package:bitwindow/widgets/modern_hash_calculator.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// What each result of the hash calculator is.
const hashCalculatorHelp = [
  "SHA256D: 256 bit output from Bitcoin's SHA-256D [sha256(sha256())] hash function. Outputs in little-endian byte order.",
  "Hash160: 160 bit output from Bitcoin's Hash160 [RIPEMD160(sha256())] hash function. Outputs in little-endian byte order.",
  'RIPEMD160: 160 bit RIPE Message Digest.',
  'SHA256: 256 bit output from the Secure Hash Algorithm 2 hash function.',
  'SHA512: 512 bit output from the Secure Hash Algorithm 2 hash function.',
  'Decode: Shows the input text or decoded hex bytes as text.',
  'Hex: The hexadecimal (base 16) representation.',
  'Bin: The binary (base 2) representation.',
  'HMAC: Hash-based Message Authentication Code using SHA256 or SHA512 with a provided key.',
];

/// The input of the hash calculator and its hashes.
class HashCalculatorModel extends ChangeNotifier {
  final TextEditingController input = TextEditingController();
  final TextEditingController hmacKey = TextEditingController();
  bool hexMode = false;
  bool useHmac = false;
  String _output = '';

  /// Why the input is not hex. Empty when there is no error.
  String error = '';

  HashCalculatorModel() {
    input.addListener(_calculateHash);
    hmacKey.addListener(_calculateHash);
  }

  /// True after an input that has hashes.
  bool get hasOutput => _output.isNotEmpty;

  void setHexMode(bool value) {
    hexMode = value;
    _calculateHash();
  }

  void setUseHmac(bool value) {
    useHmac = value;
    _calculateHash();
  }

  void clear() {
    input.clear();
    hmacKey.clear();
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null) {
      input.text = text;
    }
  }

  /// Reverses the bytes of the hex input.
  void flipBytes() {
    if (_isValidHex(input.text)) {
      final bytes = inputBytes().toList().reversed.toList();
      input.text = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
  }

  void _calculateHash() {
    if (input.text.isEmpty) {
      _output = '';
      error = '';
      notifyListeners();
      return;
    }

    if (hexMode) {
      final inputError = _getHexValidationError(input.text);
      final keyError = useHmac ? _getHexValidationError(hmacKey.text) : '';

      if (inputError.isNotEmpty || (useHmac && keyError.isNotEmpty)) {
        _output = '';
        error = inputError.isNotEmpty ? 'Input: $inputError' : 'Key: $keyError';
        notifyListeners();
        return;
      }
    }

    error = '';
    _output = _generateOutput();
    notifyListeners();
  }

  String _getHexValidationError(String text) {
    if (text.isEmpty) {
      return '';
    }
    if (text.length % 2 != 0) {
      return 'Invalid length';
    }
    if (!RegExp(r'^[0-9a-fA-F]*$').hasMatch(text)) {
      return 'Invalid hex';
    }
    return '';
  }

  bool _isValidHex(String text) {
    return _getHexValidationError(text).isEmpty;
  }

  /// The input as bytes. Bad hex has none.
  List<int> inputBytes() {
    if (hexMode) {
      final hexStr = input.text.toLowerCase();
      if (!_isValidHex(hexStr)) {
        return [];
      }
      try {
        final bytes = <int>[];
        for (var i = 0; i < hexStr.length; i += 2) {
          if (i + 1 >= hexStr.length) {
            return [];
          }
          bytes.add(int.parse(hexStr.substring(i, i + 2), radix: 16));
        }
        return bytes;
      } catch (e) {
        return [];
      }
    } else {
      return utf8.encode(input.text);
    }
  }

  /// [hex] in base 2.
  String hexToBin(String hex) {
    final result = StringBuffer();
    for (var i = 0; i < hex.length; i++) {
      switch (hex[i].toLowerCase()) {
        case '0':
          result.write('0000');
          break;
        case '1':
          result.write('0001');
          break;
        case '2':
          result.write('0010');
          break;
        case '3':
          result.write('0011');
          break;
        case '4':
          result.write('0100');
          break;
        case '5':
          result.write('0101');
          break;
        case '6':
          result.write('0110');
          break;
        case '7':
          result.write('0111');
          break;
        case '8':
          result.write('1000');
          break;
        case '9':
          result.write('1001');
          break;
        case 'a':
          result.write('1010');
          break;
        case 'b':
          result.write('1011');
          break;
        case 'c':
          result.write('1100');
          break;
        case 'd':
          result.write('1101');
          break;
        case 'e':
          result.write('1110');
          break;
        case 'f':
          result.write('1111');
          break;
      }
    }
    return result.toString();
  }

  String _generateOutput() {
    final bytes = inputBytes();

    if (hexMode && bytes.isEmpty) {
      return '';
    }

    final result = StringBuffer();

    // SHA256D (double SHA256)
    final sha256d = sha256.convert(sha256.convert(bytes).bytes);
    result.writeln('<b>SHA256D:</b> ${sha256d.toString()}');
    result.writeln('<font color="gray" size=2px>${hexToBin(sha256d.toString())}</font><br>');

    // Hash160 (SHA256 + RIPEMD160)
    final hash160 = ripemd160(sha256.convert(bytes).bytes);
    final hash160Hex = hash160.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    result.writeln('<b>Hash160 - RIPEMD160(SHA256):</b> $hash160Hex');
    result.writeln('<font color="gray" size=2px>${hexToBin(hash160Hex)}</font><br>');

    // RIPEMD160
    final ripemd160Hex = ripemd160(bytes).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    result.writeln('<b>RIPEMD160:</b> $ripemd160Hex');
    result.writeln('<font color="gray" size=2px>${hexToBin(ripemd160Hex)}</font><br>');

    // SHA256
    final sha256Result = sha256.convert(bytes);
    result.writeln('<b>SHA256:</b> ${sha256Result.toString()}');
    result.writeln('<font color="gray" size=2px>${hexToBin(sha256Result.toString())}</font><br>');

    // SHA512
    final sha512Result = sha512.convert(bytes);
    result.writeln('<b>SHA512:</b> ${sha512Result.toString()}');
    result.writeln('<font color="gray" size=2px>${hexToBin(sha512Result.toString())}</font><br>');

    // Decode
    if (hexMode) {
      result.writeln('<b>Decode:</b> ${String.fromCharCodes(bytes)}');
    } else {
      result.writeln('<b>Decode:</b> ${input.text}');
    }
    result.writeln('');

    // Hex
    if (hexMode) {
      result.writeln('<b>Hex:</b> ${input.text}');
    } else {
      result.writeln('<b>Hex:</b> ${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}');
    }

    // Binary
    if (hexMode) {
      result.writeln('<b>Bin:</b> ${hexToBin(input.text)}');
    } else {
      result.writeln('<b>Bin:</b> ${hexToBin(bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join())}');
    }

    return result.toString();
  }

  String _generateHMACOutput() {
    if (hmacKey.text.isEmpty || input.text.isEmpty) {
      return '';
    }

    final key = hmacKey.text;
    final bytes = inputBytes();
    final keyBytes = hexMode ? _hexToBytes(key) : utf8.encode(key);

    if (hexMode && (bytes.isEmpty || keyBytes.isEmpty)) {
      return '';
    }

    final result = StringBuffer();

    // HMAC-SHA256
    final hmacSha256 = Hmac(sha256, keyBytes);
    final hmacSha256Result = hmacSha256.convert(bytes);
    result.writeln('<b>HMAC-SHA256:</b> ${hmacSha256Result.toString()}');
    result.writeln('<font color="gray" size=2px>${hexToBin(hmacSha256Result.toString())}</font><br>');

    // HMAC-SHA512
    final hmacSha512 = Hmac(sha512, keyBytes);
    final hmacSha512Result = hmacSha512.convert(bytes);
    result.writeln('<b>HMAC-SHA512:</b> ${hmacSha512Result.toString()}');
    result.writeln('<font color="gray" size=2px>${hexToBin(hmacSha512Result.toString())}</font><br>');

    return result.toString();
  }

  List<int> _hexToBytes(String hex) {
    if (!_isValidHex(hex)) {
      return [];
    }
    try {
      final bytes = <int>[];
      for (var i = 0; i < hex.length; i += 2) {
        if (i + 1 >= hex.length) {
          return [];
        }
        bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
      }
      return bytes;
    } catch (e) {
      return [];
    }
  }

  /// The value captured by [pattern] in [output], or null when [output] is empty.
  String? _field(String output, String pattern) =>
      output.isEmpty ? null : RegExp(pattern).firstMatch(output)?.group(1) ?? '';

  HashResult _withBinary(String label, String? value) =>
      HashResult(label: label, value: value, binary: value == null || value.isEmpty ? null : hexToBin(value));

  /// The hashes of the input, then the input itself.
  List<HashResult> hashResults() {
    return [
      _withBinary('SHA256D', _field(_output, r'<b>SHA256D:</b> ([a-fA-F0-9]+)')),
      _withBinary('Hash160 - RIPEMD160(SHA256)', _field(_output, r'<b>Hash160.*?:</b> ([a-fA-F0-9]+)')),
      _withBinary('RIPEMD160', _field(_output, r'<b>RIPEMD160:</b> ([a-fA-F0-9]+)')),
      _withBinary('SHA256', _field(_output, r'<b>SHA256:</b> ([a-fA-F0-9]+)')),
      _withBinary('SHA512', _field(_output, r'<b>SHA512:</b> ([a-fA-F0-9]+)')),
      HashResult(label: 'Decode', value: _field(_output, r'<b>Decode:</b> (.+)')),
      HashResult(label: 'Hex', value: _field(_output, r'<b>Hex:</b> ([a-fA-F0-9]+)')),
      HashResult(label: 'Bin', value: _field(_output, r'<b>Bin:</b> ([01]+)')),
    ];
  }

  /// The HMAC of the input with the key.
  List<HashResult> hmacResults() {
    final ready = hmacKey.text.isNotEmpty && input.text.isNotEmpty;
    final output = ready ? _generateHMACOutput() : '';
    String? field(String pattern) => ready ? RegExp(pattern).firstMatch(output)?.group(1) ?? '' : null;
    return [
      _withBinary('HMAC-SHA256', field(r'<b>HMAC-SHA256:</b> ([a-fA-F0-9]+)')),
      _withBinary('HMAC-SHA512', field(r'<b>HMAC-SHA512:</b> ([a-fA-F0-9]+)')),
    ];
  }

  @override
  void dispose() {
    input.dispose();
    hmacKey.dispose();
    super.dispose();
  }
}

/// Hashes a text or hex.
class HashCalculator extends StatefulWidget {
  const HashCalculator({super.key});

  @override
  State<HashCalculator> createState() => _HashCalculatorState();
}

class _HashCalculatorState extends State<HashCalculator> {
  final HashCalculatorModel _model = HashCalculatorModel();
  bool _reverse = false;

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? ListenableBuilder(listenable: _model, builder: (context, _) => _classic(context))
      : ModernHashCalculator(model: _model);

  Widget _classic(BuildContext context) {
    final theme = SailTheme.of(context);
    final hexBox = SailCheckbox(
      value: _model.hexMode,
      onChanged: _model.setHexMode,
      label: 'Hex',
    );
    final hmacBox = SailCheckbox(
      value: _model.useHmac,
      onChanged: _model.setUseHmac,
      label: 'HMAC',
    );
    final menu = SailRowMenuButton(
      items: () => [
        SailMenuItem(onSelected: _model.clear, child: SailText.primary12('Clear')),
        SailMenuItem(onSelected: _model.paste, child: SailText.primary12('Paste')),
        if (_model.hexMode) SailMenuItem(onSelected: _model.flipBytes, child: SailText.primary12('Flip Bytes')),
      ],
    );
    final help = SailIconBoxButton(
      icon: SailSVGAsset.circleHelp,
      tooltip: 'Help',
      onPressed: () async => _showHelpDialog(context),
    );
    final results = _model.useHmac ? _model.hmacResults() : _model.hashResults();
    final tables = !SailStyleValues.phoneLayout(context);
    final reverseBox = SailCheckbox(
      value: _reverse,
      onChanged: (value) => setState(() => _reverse = value),
      label: 'Reverse Endianness',
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailCard(
            title: tables ? null : 'Input',
            widgetHeaderEnd: tables
                ? null
                : SailRow(spacing: SailStyleValues.padding12, children: [hexBox, hmacBox, menu, help]),
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Classic: the boxes right after the title, the "…" and help at the right.
                if (tables)
                  SailRow(
                    spacing: SailStyleValues.padding12,
                    children: [
                      SailText.primary13('Input', bold: true),
                      hexBox,
                      hmacBox,
                      reverseBox,
                      const Spacer(),
                      menu,
                      help,
                    ],
                  ),
                SailTextField(
                  controller: _model.input,
                  hintText: _model.hexMode ? 'Enter hex without spaces or 0x prefix' : 'Enter text to hash',
                  textFieldType: TextFieldType.text,
                  maxLines: 1,
                ),
                if (_model.useHmac)
                  SailTextField(
                    controller: _model.hmacKey,
                    hintText: _model.hexMode ? 'Enter key hex' : 'Enter key text',
                    textFieldType: TextFieldType.text,
                    maxLines: 1,
                  ),
                if (_model.hexMode && _model.error.isNotEmpty)
                  SailText.primary12(_model.error, color: theme.colors.error),
              ],
            ),
          ),
          if (tables)
            SailCard(child: _classicTables())
          else
            SailCard(
              padding: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, result) in results.indexed)
                      _ResultRow(result: result, last: index == results.length - 1),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Classic: Decode, Hex and Bin in one table, then each hash with its binary in another.
  Widget _classicTables() {
    final bytes = !_model.hasOutput ? null : _model.inputBytes();
    String hex(List<int> data) => data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final input = bytes == null ? '' : (_model.hexMode ? _model.input.text : hex(bytes));
    final hashes = _model.useHmac
        ? [
            for (final result in _model.hmacResults()) (result.label.replaceAll('SHA', 'Sha'), result.value ?? ''),
          ]
        : [
            ('Ripemd-160', bytes == null ? '' : hex(ripemd160(bytes))),
            ('Hash160', bytes == null ? '' : hex(ripemd160(sha256.convert(bytes).bytes))),
            ('Sha256', bytes == null ? '' : sha256.convert(bytes).toString()),
            ('Sha256d', bytes == null ? '' : sha256.convert(sha256.convert(bytes).bytes).toString()),
            ('Sha512', bytes == null ? '' : sha512.convert(bytes).toString()),
          ];
    return _ClassicTables(
      input: _model.useHmac
          ? null
          : (
              decode: bytes == null ? '' : (_model.hexMode ? String.fromCharCodes(bytes) : _model.input.text),
              hex: input,
              bin: _model.hexToBin(input),
            ),
      hashes: [for (final (name, hash) in hashes) _classicHash(name, _reverse ? reverseBytes(hash) : hash)],
    );
  }

  _ClassicHash _classicHash(String name, String hex) =>
      (name: name, hex: _hexLines(hex), bin: [for (final line in _hexLines(hex)) _model.hexToBin(line)]);

  void _showHelpDialog(BuildContext context) {
    widgetDialog(
      context: context,
      title: 'Hash Calculator Help',
      maxWidth: 560,
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final line in hashCalculatorHelp) SailText.primary13(line)],
      ),
    );
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }
}

/// [hex] with its bytes in reverse order.
String reverseBytes(String hex) => [for (var i = hex.length - 2; i >= 0; i -= 2) hex.substring(i, i + 2)].join();

/// [hex] in lines of 64 characters.
List<String> _hexLines(String hex) => [
  for (var i = 0; i < hex.length || i == 0; i += 64) hex.substring(i, (i + 64).clamp(0, hex.length)),
];

typedef _ClassicHash = ({String name, List<String> hex, List<String> bin});

/// Two tight tables: [input] as Decode, Hex and Bin, then [hashes], each with its binary.
class _ClassicTables extends StatelessWidget {
  /// Null leaves out the first table.
  final ({String decode, String hex, String bin})? input;
  final List<_ClassicHash> hashes;

  const _ClassicTables({required this.input, required this.hashes});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final style = DefaultTextStyle.of(context).style.merge(
      SailStyleValues.thirteen.copyWith(color: theme.colors.text, fontFamily: theme.chrome.textFamily(monospace: true)),
    );
    final labelStyle = style.copyWith(color: theme.colors.textSecondary);
    double width(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 3);
    final labels = [
      if (input != null) ...['Decode', 'Hex', 'Bin'],
      for (final hash in hashes) hash.name,
    ];
    // The widest label, or more when the text draws wider than measured.
    final labelColumn = MaxColumnWidth(
      const IntrinsicColumnWidth(),
      FixedColumnWidth(labels.map((label) => width(label, labelStyle)).reduce(max) + padding.horizontal),
    );
    final border = TableBorder.all(color: theme.colors.border);
    Widget cell(Widget child) => Padding(padding: padding, child: child);
    Widget label(String text) => cell(Text(text, style: labelStyle));

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (input case final input?)
          SelectionArea(
            child: Table(
              border: border,
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: {0: labelColumn, 1: const FlexColumnWidth()},
              children: [
                TableRow(
                  children: [
                    label('Decode'),
                    cell(Text(input.decode, style: style)),
                  ],
                ),
                TableRow(
                  children: [
                    label('Hex'),
                    cell(Text(input.hex, style: style)),
                  ],
                ),
                TableRow(
                  children: [
                    label('Bin'),
                    cell(_ScrollBox(lines: [input.bin], style: style)),
                  ],
                ),
              ],
            ),
          ),
        Table(
          border: border,
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: {
            0: labelColumn,
            1: MaxColumnWidth(
              const IntrinsicColumnWidth(),
              FixedColumnWidth(width('f' * 64, style) + padding.horizontal),
            ),
            2: const IntrinsicColumnWidth(),
            3: const FlexColumnWidth(),
          },
          children: [
            for (final hash in hashes)
              TableRow(
                children: [
                  label(hash.name),
                  _CopyMenu(
                    text: hash.hex.join(),
                    child: cell(Text(hash.hex.join('\n'), style: style)),
                  ),
                  cell(
                    hash.hex.join().isEmpty
                        ? const SizedBox.shrink()
                        : CopyButton(
                            key: ValueKey('copy ${hash.name}'),
                            text: hash.hex.join(),
                            padding: const EdgeInsets.all(2),
                          ),
                  ),
                  cell(
                    SelectionArea(
                      child: _ScrollBox(lines: hash.bin, style: style),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// [child] with a right-click menu that copies [text].
class _CopyMenu extends StatelessWidget {
  final String text;
  final Widget child;

  const _CopyMenu({required this.text, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: text.isEmpty
          ? null
          : (details) => showSailMenu(
              context: context,
              preferredAnchorPoint: details.globalPosition,
              menu: SailMenu(
                items: [
                  SailMenuItem(
                    onSelected: () => Clipboard.setData(ClipboardData(text: text)),
                    child: SailText.primary12('Copy'),
                  ),
                ],
              ),
            ),
      child: child,
    );
  }
}

/// [lines] on one line each, scrolled sideways when they do not fit.
class _ScrollBox extends StatefulWidget {
  final List<String> lines;
  final TextStyle style;

  const _ScrollBox({required this.lines, required this.style});

  @override
  State<_ScrollBox> createState() => _ScrollBoxState();
}

class _ScrollBoxState extends State<_ScrollBox> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: RawScrollbar(
        controller: _controller,
        thumbVisibility: true,
        thickness: 4,
        thumbColor: SailTheme.of(context).colors.border,
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(widget.lines.join('\n'), style: widget.style, softWrap: false),
        ),
      ),
    );
  }
}

/// One result of the hash calculator.
class HashResult {
  final String label;

  /// Null before there is input.
  final String? value;

  /// The value in base 2, under the value in grey.
  final String? binary;

  const HashResult({required this.label, required this.value, this.binary});
}

/// A result: grey label, value under it, a copy icon at the right and a hairline under it.
class _ResultRow extends StatelessWidget {
  final HashResult result;
  final bool last;

  const _ResultRow({required this.result, required this.last});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final value = result.value;
    final binary = result.binary;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding12),
      decoration: last
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.colors.divider)),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SailText.secondary12('${result.label}:'),
                if (value != null && value.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  SailText.primary13(value),
                ],
                if (binary != null) ...[
                  const SizedBox(height: 2),
                  SailText.primary10(binary, color: theme.colors.textTertiary),
                ],
              ],
            ),
          ),
          if (value != null && value.isNotEmpty) CopyButton(text: value),
        ],
      ),
    );
  }
}
