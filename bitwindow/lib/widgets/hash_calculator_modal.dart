import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/utils/ripemd160.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

class HashCalculator extends StatefulWidget {
  const HashCalculator({super.key});

  @override
  State<HashCalculator> createState() => _HashCalculatorState();
}

class _HashCalculatorState extends State<HashCalculator> {
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _hmacKeyController = TextEditingController();
  bool _isHexMode = false;
  bool _useHmac = false;
  bool _reverse = false;
  String _output = '';
  String _hexValidationError = '';

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final hexBox = SailCheckbox(
      value: _isHexMode,
      onChanged: (value) {
        setState(() {
          _isHexMode = value;
          _calculateHash();
        });
      },
      label: 'Hex',
    );
    final hmacBox = SailCheckbox(
      value: _useHmac,
      onChanged: (value) {
        setState(() {
          _useHmac = value;
          _calculateHash();
        });
      },
      label: 'HMAC',
    );
    final menu = SailRowMenuButton(
      items: () => [
        SailMenuItem(
          onSelected: () {
            _inputController.clear();
            _hmacKeyController.clear();
          },
          child: SailText.primary12('Clear'),
        ),
        SailMenuItem(
          onSelected: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            final text = data?.text;
            if (text != null) {
              _inputController.text = text;
            }
          },
          child: SailText.primary12('Paste'),
        ),
        if (_isHexMode)
          SailMenuItem(
            onSelected: () {
              if (_isValidHex(_inputController.text)) {
                final bytes = _getInputBytes().toList().reversed.toList();
                _inputController.text = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
              }
            },
            child: SailText.primary12('Flip Bytes'),
          ),
      ],
    );
    final help = SailIconBoxButton(
      icon: SailSVGAsset.circleHelp,
      tooltip: 'Help',
      onPressed: () async => _showHelpDialog(context),
    );
    final results = _useHmac ? _hmacResults() : _hashResults();
    final tables = theme.isClassic && !SailStyleValues.phoneLayout(context);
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
                  controller: _inputController,
                  hintText: _isHexMode ? 'Enter hex without spaces or 0x prefix' : 'Enter text to hash',
                  textFieldType: TextFieldType.text,
                  maxLines: 1,
                ),
                if (_useHmac)
                  SailTextField(
                    controller: _hmacKeyController,
                    hintText: _isHexMode ? 'Enter key hex' : 'Enter key text',
                    textFieldType: TextFieldType.text,
                    maxLines: 1,
                  ),
                if (_isHexMode && _hexValidationError.isNotEmpty)
                  SailText.primary12(_hexValidationError, color: theme.colors.error),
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
    final bytes = _output.isEmpty ? null : _getInputBytes();
    String hex(List<int> data) => data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final input = bytes == null ? '' : (_isHexMode ? _inputController.text : hex(bytes));
    final hashes = _useHmac
        ? [
            for (final result in _hmacResults()) (result.label.replaceAll('SHA', 'Sha'), result.value ?? ''),
          ]
        : [
            ('Ripemd-160', bytes == null ? '' : hex(ripemd160(bytes))),
            ('Hash160', bytes == null ? '' : hex(ripemd160(sha256.convert(bytes).bytes))),
            ('Sha256', bytes == null ? '' : sha256.convert(bytes).toString()),
            ('Sha256d', bytes == null ? '' : sha256.convert(sha256.convert(bytes).bytes).toString()),
            ('Sha512', bytes == null ? '' : sha512.convert(bytes).toString()),
          ];
    return _ClassicTables(
      input: _useHmac
          ? null
          : (
              decode: bytes == null ? '' : (_isHexMode ? String.fromCharCodes(bytes) : _inputController.text),
              hex: input,
              bin: _hexToBin(input),
            ),
      hashes: [for (final (name, hash) in hashes) _classicHash(name, _reverse ? reverseBytes(hash) : hash)],
    );
  }

  _ClassicHash _classicHash(String name, String hex) =>
      (name: name, hex: _hexLines(hex), bin: [for (final line in _hexLines(hex)) _hexToBin(line)]);

  void _calculateHash() {
    if (_inputController.text.isEmpty) {
      setState(() {
        _output = '';
        _hexValidationError = '';
      });
      return;
    }

    if (_isHexMode) {
      final inputError = _getHexValidationError(_inputController.text);
      final keyError = _useHmac ? _getHexValidationError(_hmacKeyController.text) : '';

      if (inputError.isNotEmpty || (_useHmac && keyError.isNotEmpty)) {
        setState(() {
          _output = '';
          _hexValidationError = inputError.isNotEmpty ? 'Input: $inputError' : 'Key: $keyError';
        });
        return;
      }
    }

    setState(() {
      _hexValidationError = '';
      _output = _generateOutput();
    });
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

  List<int> _getInputBytes() {
    if (_isHexMode) {
      final hexStr = _inputController.text.toLowerCase();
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
      return utf8.encode(_inputController.text);
    }
  }

  String _hexToBin(String hex) {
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
    final bytes = _getInputBytes();

    if (_isHexMode && bytes.isEmpty) {
      return '';
    }

    final result = StringBuffer();

    // SHA256D (double SHA256)
    final sha256d = sha256.convert(sha256.convert(bytes).bytes);
    result.writeln('<b>SHA256D:</b> ${sha256d.toString()}');
    result.writeln('<font color="gray" size=2px>${_hexToBin(sha256d.toString())}</font><br>');

    // Hash160 (SHA256 + RIPEMD160)
    final hash160 = ripemd160(sha256.convert(bytes).bytes);
    final hash160Hex = hash160.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    result.writeln('<b>Hash160 - RIPEMD160(SHA256):</b> $hash160Hex');
    result.writeln('<font color="gray" size=2px>${_hexToBin(hash160Hex)}</font><br>');

    // RIPEMD160
    final ripemd160Hex = ripemd160(bytes).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    result.writeln('<b>RIPEMD160:</b> $ripemd160Hex');
    result.writeln('<font color="gray" size=2px>${_hexToBin(ripemd160Hex)}</font><br>');

    // SHA256
    final sha256Result = sha256.convert(bytes);
    result.writeln('<b>SHA256:</b> ${sha256Result.toString()}');
    result.writeln('<font color="gray" size=2px>${_hexToBin(sha256Result.toString())}</font><br>');

    // SHA512
    final sha512Result = sha512.convert(bytes);
    result.writeln('<b>SHA512:</b> ${sha512Result.toString()}');
    result.writeln('<font color="gray" size=2px>${_hexToBin(sha512Result.toString())}</font><br>');

    // Decode
    if (_isHexMode) {
      result.writeln('<b>Decode:</b> ${String.fromCharCodes(bytes)}');
    } else {
      result.writeln('<b>Decode:</b> ${_inputController.text}');
    }
    result.writeln('');

    // Hex
    if (_isHexMode) {
      result.writeln('<b>Hex:</b> ${_inputController.text}');
    } else {
      result.writeln('<b>Hex:</b> ${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}');
    }

    // Binary
    if (_isHexMode) {
      result.writeln('<b>Bin:</b> ${_hexToBin(_inputController.text)}');
    } else {
      result.writeln('<b>Bin:</b> ${_hexToBin(bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join())}');
    }

    return result.toString();
  }

  String _generateHMACOutput() {
    if (_hmacKeyController.text.isEmpty || _inputController.text.isEmpty) {
      return '';
    }

    final key = _hmacKeyController.text;
    final bytes = _getInputBytes();
    final keyBytes = _isHexMode ? _hexToBytes(key) : utf8.encode(key);

    if (_isHexMode && (bytes.isEmpty || keyBytes.isEmpty)) {
      return '';
    }

    final result = StringBuffer();

    // HMAC-SHA256
    final hmacSha256 = Hmac(sha256, keyBytes);
    final hmacSha256Result = hmacSha256.convert(bytes);
    result.writeln('<b>HMAC-SHA256:</b> ${hmacSha256Result.toString()}');
    result.writeln('<font color="gray" size=2px>${_hexToBin(hmacSha256Result.toString())}</font><br>');

    // HMAC-SHA512
    final hmacSha512 = Hmac(sha512, keyBytes);
    final hmacSha512Result = hmacSha512.convert(bytes);
    result.writeln('<b>HMAC-SHA512:</b> ${hmacSha512Result.toString()}');
    result.writeln('<font color="gray" size=2px>${_hexToBin(hmacSha512Result.toString())}</font><br>');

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

  _HashResult _withBinary(String label, String? value) =>
      _HashResult(label: label, value: value, binary: value == null || value.isEmpty ? null : _hexToBin(value));

  List<_HashResult> _hashResults() {
    return [
      _withBinary('SHA256D', _field(_output, r'<b>SHA256D:</b> ([a-fA-F0-9]+)')),
      _withBinary('Hash160 - RIPEMD160(SHA256)', _field(_output, r'<b>Hash160.*?:</b> ([a-fA-F0-9]+)')),
      _withBinary('RIPEMD160', _field(_output, r'<b>RIPEMD160:</b> ([a-fA-F0-9]+)')),
      _withBinary('SHA256', _field(_output, r'<b>SHA256:</b> ([a-fA-F0-9]+)')),
      _withBinary('SHA512', _field(_output, r'<b>SHA512:</b> ([a-fA-F0-9]+)')),
      _HashResult(label: 'Decode', value: _field(_output, r'<b>Decode:</b> (.+)')),
      _HashResult(label: 'Hex', value: _field(_output, r'<b>Hex:</b> ([a-fA-F0-9]+)')),
      _HashResult(label: 'Bin', value: _field(_output, r'<b>Bin:</b> ([01]+)')),
    ];
  }

  List<_HashResult> _hmacResults() {
    final ready = _hmacKeyController.text.isNotEmpty && _inputController.text.isNotEmpty;
    final output = ready ? _generateHMACOutput() : '';
    String? field(String pattern) => ready ? RegExp(pattern).firstMatch(output)?.group(1) ?? '' : null;
    return [
      _withBinary('HMAC-SHA256', field(r'<b>HMAC-SHA256:</b> ([a-fA-F0-9]+)')),
      _withBinary('HMAC-SHA512', field(r'<b>HMAC-SHA512:</b> ([a-fA-F0-9]+)')),
    ];
  }

  void _showHelpDialog(BuildContext context) {
    widgetDialog(
      context: context,
      title: 'Hash Calculator Help',
      maxWidth: 560,
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.primary13(
            "SHA256D: 256 bit output from Bitcoin's SHA-256D [sha256(sha256())] hash function. Outputs in Little-Endian byte order.",
          ),
          SailText.primary13(
            "Hash160: 160 bit output from Bitcoin's Hash160 [RIPEMD160(sha256())] hash function. Outputs in Little-Endian byte order.",
          ),
          SailText.primary13(
            'RIPEMD160: 160 bit RIPE Message Digest.',
          ),
          SailText.primary13(
            'SHA256: 256 bit output from the Secure Hash Algorithm 2 hash function.',
          ),
          SailText.primary13(
            'SHA512: 512 bit output from the Secure Hash Algorithm 2 hash function.',
          ),
          SailText.primary13(
            'Decode: Shows the input text or decoded hex bytes as text.',
          ),
          SailText.primary13(
            'Hex: The hexadecimal (base 16) representation.',
          ),
          SailText.primary13(
            'Bin: The binary (base 2) representation.',
          ),
          SailText.primary13(
            'HMAC: Hash-based Message Authentication Code using SHA256 or SHA512 with a provided key.',
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_calculateHash);
    _hmacKeyController.addListener(_calculateHash);
  }

  @override
  void dispose() {
    _inputController.removeListener(_calculateHash);
    _hmacKeyController.removeListener(_calculateHash);
    _inputController.dispose();
    _hmacKeyController.dispose();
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

class _HashResult {
  final String label;

  /// Null before there is input.
  final String? value;

  /// The value in base 2, under the value in grey.
  final String? binary;

  const _HashResult({required this.label, required this.value, this.binary});
}

/// A result: grey label, value under it, a copy icon at the right and a hairline under it.
class _ResultRow extends StatelessWidget {
  final _HashResult result;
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
