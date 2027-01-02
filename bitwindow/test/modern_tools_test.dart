import 'package:bitwindow/dialogs/merkle_tree_dialog.dart';
import 'package:bitwindow/pages/learn_page.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/widgets/converter_window.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:bitwindow/widgets/hash_calculator_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

final _txids = ['bd3a${'0' * 56}4ac1', '7c1a${'0' * 56}3d2e'];
final _root = '4c1e${'0' * 56}9f30';

class _Utils extends MockUtilsAPI {
  final merkle = <(List<String>, bool)>[];
  final converted = <(String, ConvertFormat)>[];
  String? merkleFailure;
  String convertError = '';

  @override
  Future<CalculateMerkleTreeResponse> calculateMerkleTree(List<String> txids, {bool showRCB = true}) async {
    if (merkleFailure case final failure?) {
      throw Exception(failure);
    }
    merkle.add((txids, showRCB));
    return CalculateMerkleTreeResponse(
      merkleRoot: _root,
      formattedText:
          'Merkle Tree for block header hashMerkleRoot:\n\nLevel 1 Merkle Root:\n     $_root \n\n'
          'Level 0 (TxID):\n     ${txids.join(' ')} '
          '${showRCB ? '\nRCB: ${'ab' * 64}' : ''}',
      levels: [
        MerkleTreeLevel(level: 0, hashes: txids),
        MerkleTreeLevel(level: 1, hashes: [_root]),
      ],
    );
  }

  @override
  Future<ConvertResponse> convert(String input, ConvertFormat format) async {
    converted.add((input, format));
    if (convertError.isNotEmpty) {
      return ConvertResponse(detected: ConvertFormat.CONVERT_FORMAT_HEX, error: convertError);
    }
    return ConvertResponse(
      detected: ConvertFormat.CONVERT_FORMAT_ASCII,
      encodings: [
        ConvertRow(label: 'Hex', value: '68656c6c6f'),
        ConvertRow(label: 'Base64', value: 'aGVsbG8='),
      ],
      hashes: [ConvertRow(label: 'SHA256', value: '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824')],
      keys: [ConvertRow(label: 'P2WPKH', value: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4')],
    );
  }
}

class _Bitwindow extends MockAPI {
  _Bitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _utils = _Utils();

  @override
  _Utils get utils => _utils;
}

const _sha256d = '9595c9df90075148eb06860365df33584b75bff782a510c6cd4883a419833d50';

void main() {
  late _Utils utils;
  late List<String> copied;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final bitwindow = _Bitwindow();
    utils = bitwindow.utils;
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(bitwindow);
    copied = [];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return call.method == 'Clipboard.getData' ? {'text': 'pasted'} : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  });

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(toolField(key), text);
    await settleTool(tester);
  }

  Future<void> menu(WidgetTester tester, String item) async {
    await tapTool(tester, find.byKey(const ValueKey('hash_menu')));
    await tapTool(tester, find.text(item));
  }

  String text(WidgetTester tester, String key) => tester.widget<TextField>(toolField(key)).controller!.text;

  group('Hash Calculator', () {
    testWidgets('a hash copies whole, and its panel shows the value with its binary', (tester) async {
      await pumpTool(tester, const HashCalculator());
      await type(tester, 'hash_input', 'hello');
      for (final name in ['SHA256D', 'Hash160', 'RIPEMD160', 'SHA256', 'SHA512', 'Decode', 'Hex', 'Bin']) {
        expect(find.text(name), findsWidgets);
      }
      await tapTool(tester, find.byKey(const ValueKey('copy_SHA256D')));
      expect(copied, [_sha256d]);
      ModernFieldButton button() => tester.widget<ModernFieldButton>(find.byKey(const ValueKey('copy_SHA256D')));
      expect((button().icon, button().tooltip), (SailSVGAsset.check, 'Copied'));
      await tester.pump(const Duration(seconds: 10));
      expect((button().icon, button().tooltip), (SailSVGAsset.copy, 'Copy'));

      await tapTool(tester, find.text('SHA256D'));
      expect(find.byKey(const ValueKey('hash_panel')), findsOneWidget);
      expect(find.text(_sha256d), findsOneWidget);
      expect(
        find.text(_sha256d.split('').map((c) => int.parse(c, radix: 16).toRadixString(2).padLeft(4, '0')).join()),
        findsOneWidget,
      );
    });

    testWidgets('an open hash follows the input, and closes when its hash goes', (tester) async {
      await pumpTool(tester, const HashCalculator());
      await type(tester, 'hash_input', 'hello');
      await tapTool(tester, find.text('SHA256D'));
      Finder inPanel(String text) =>
          find.descendant(of: find.byKey(const ValueKey('hash_panel')), matching: find.text(text));
      expect(inPanel(_sha256d), findsOneWidget);

      await type(tester, 'hash_input', 'world');
      expect(inPanel(_sha256d), findsNothing);
      expect(find.byKey(const ValueKey('hash_panel')), findsOneWidget);

      await tapTool(tester, find.byKey(const ValueKey('hash_hmac')));
      expect(find.byKey(const ValueKey('hash_panel')), findsNothing);
    });

    testWidgets('hex mode shows its error and flips the bytes', (tester) async {
      await pumpTool(tester, const HashCalculator());
      await tapTool(tester, find.byKey(const ValueKey('hash_menu')));
      expect(find.text('Flip Bytes'), findsNothing);
      await tapTool(tester, find.text('Clear'));

      await tapTool(tester, find.byKey(const ValueKey('pill_Hex')));
      await type(tester, 'hash_input', '68656c6c6');
      expect(find.text('Input: Invalid length'), findsOneWidget);
      await type(tester, 'hash_input', '68656c');
      expect(find.text('Input: Invalid length'), findsNothing);
      await menu(tester, 'Flip Bytes');
      expect(text(tester, 'hash_input'), '6c6568');
    });

    testWidgets('HMAC asks for a key and shows only its hashes', (tester) async {
      await pumpTool(tester, const HashCalculator());
      await type(tester, 'hash_input', 'hello');
      await tapTool(tester, find.byKey(const ValueKey('hash_hmac')));
      await type(tester, 'hash_key', 'key');
      expect(find.text('HMAC-SHA256'), findsOneWidget);
      expect(find.text('HMAC-SHA512'), findsOneWidget);
      expect(find.text('RIPEMD160'), findsNothing);

      await menu(tester, 'Paste');
      expect(text(tester, 'hash_input'), 'pasted');
      await menu(tester, 'Clear');
      expect(text(tester, 'hash_input'), isEmpty);
      expect(text(tester, 'hash_key'), isEmpty);
    });

    testWidgets('the help opens beside the page', (tester) async {
      await pumpTool(tester, const HashCalculator());
      await tapTool(tester, find.byKey(const ValueKey('hash_help')));
      expect(find.text('Hash Calculator Help'), findsOneWidget);
      expect(find.text('160 bit RIPE Message Digest.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('hash_help');
    });

    testWidgets('a chain window opens it as a page with one title', (tester) async {
      await pumpTool(
        tester,
        Builder(
          builder: (context) => ModernButton('open', onPressed: () => showHashCalculator(context)),
        ),
      );
      await tapTool(tester, find.text('open'));
      expect(find.text('Hash Calculator'), findsOneWidget);
      await tapTool(tester, find.byKey(const ValueKey('modern_page_back')));
      expect(find.text('Hash Calculator'), findsNothing);
    });

    for (final MapEntry(:key, value: (size, phone, dark)) in modernSizes.entries) {
      testWidgets('fits at $key', (tester) async {
        await pumpTool(tester, const HashCalculator(), size: size, phone: phone, dark: dark);
        await type(tester, 'hash_input', 'hello');
        expect(tester.takeException(), isNull);
        await modernShot('hash_$key');
        await tapTool(tester, find.text('SHA512'));
        expect(tester.takeException(), isNull);
        await modernShot('hash_panel_$key');
      });
    }
  });

  group('Converter', () {
    testWidgets('converts with the selected format and copies a result', (tester) async {
      await pumpTool(tester, const ConverterWindow());
      await type(tester, 'converter_input', 'hello');
      expect(utils.converted.last, ('hello', ConvertFormat.CONVERT_FORMAT_AUTO));
      expect(find.text('Read as ASCII'), findsOneWidget);
      expect(find.text('Keys & Addresses'), findsOneWidget);
      await tapTool(tester, find.byKey(const ValueKey('copy_Base64')));
      expect(copied, ['aGVsbG8=']);
      await tester.pump(const Duration(seconds: 10));

      await tapTool(tester, find.byKey(const ValueKey('converter_format')));
      await tapTool(tester, find.text('Bech32 / Bech32m'));
      expect(utils.converted.last, ('hello', ConvertFormat.CONVERT_FORMAT_BECH32));
      expect(find.text('Read as ASCII'), findsNothing);
    });

    testWidgets('a passphrase stays hidden until Show, and an error shows', (tester) async {
      utils.convertError = 'not a passphrase';
      await pumpTool(tester, const ConverterWindow());
      await tapTool(tester, find.byKey(const ValueKey('converter_format')));
      await tapTool(tester, find.text('Brainwallet Passphrase'));
      await type(tester, 'converter_input', 'secret words');
      expect(tester.widget<TextField>(toolField('converter_input')).obscureText, isTrue);
      expect(find.textContaining('swept within seconds'), findsOneWidget);
      expect(find.text('Not a passphrase'), findsOneWidget);
      await tapTool(tester, find.byKey(const ValueKey('converter_show')));
      expect(tester.widget<TextField>(toolField('converter_input')).obscureText, isFalse);
      await modernShot('converter_passphrase');
    });

    for (final MapEntry(:key, value: (size, phone, dark)) in modernSizes.entries) {
      testWidgets('fits at $key', (tester) async {
        await pumpTool(tester, const ConverterWindow(), size: size, phone: phone, dark: dark);
        await type(tester, 'converter_input', 'hello');
        expect(tester.takeException(), isNull);
        await modernShot('converter_$key');
      });
    }
  });

  group('Merkle Tree', () {
    const tool = MerkleTreeDialog(embedded: true);

    testWidgets('calculates the tree, and Display RCB calculates again', (tester) async {
      await pumpTool(tester, tool);
      expect(find.text('—'), findsOneWidget);
      await type(tester, 'merkle_txids', _txids.join('\n'));
      await tapTool(tester, find.text('Calculate Merkle Tree'));
      expect(utils.merkle.single.$1, _txids);
      expect(utils.merkle.single.$2, isTrue);
      expect(find.text('4c1e0000…00009f30'), findsOneWidget);
      expect(find.text('bd3a…4ac1 + 7c1a…3d2e'), findsOneWidget);
      expect(find.textContaining('RCB: '), findsOneWidget);
      expect(find.textContaining('     ${_txids[0]}\n     ${_txids[1]}\n'), findsOneWidget);

      await tapTool(tester, find.byKey(const ValueKey('merkle_rcb')));
      expect(utils.merkle.last.$2, isFalse);
      expect(find.textContaining('RCB: '), findsNothing);
      await tapTool(tester, find.byKey(const ValueKey('merkle_copy')));
      expect(copied.single, contains('Level 0 (TxID)'));
      await tester.pump(const Duration(seconds: 10));

      await type(tester, 'merkle_txids', 'short');
      expect(find.text('Tree'), findsNothing);
      await tapTool(tester, find.text('Calculate Merkle Tree'));
      expect(find.textContaining('Invalid transaction ID format: short'), findsOneWidget);
    });

    testWidgets('a failed calculation shows why', (tester) async {
      utils.merkleFailure = 'node is off';
      await pumpTool(tester, tool);
      await type(tester, 'merkle_txids', _txids.first);
      await tapTool(tester, find.text('Calculate Merkle Tree'));
      expect(find.textContaining('node is off'), findsOneWidget);
    });

    testWidgets('a block opens its tree as a page that compares the root', (tester) async {
      await pumpTool(
        tester,
        Builder(
          builder: (context) => Column(
            children: [
              ModernButton(
                'good',
                onPressed: () => showMerkleTree(context, txids: _txids, expectedRoot: _root),
              ),
              ModernButton(
                'bad',
                onPressed: () => showMerkleTree(context, txids: _txids, expectedRoot: 'ef' * 32),
              ),
            ],
          ),
        ),
      );
      await tapTool(tester, find.text('good'));
      expect(find.text('Merkle root matches block header'), findsOneWidget);
      expect(find.text('Expected'), findsOneWidget);
      await tapTool(tester, find.byKey(const ValueKey('modern_page_back')));
      await tapTool(tester, find.text('bad'));
      expect(find.text('Merkle root mismatch'), findsOneWidget);
    });

    testWidgets('the help holds each part of the help tab', (tester) async {
      await pumpTool(tester, tool);
      await tapTool(tester, find.byKey(const ValueKey('merkle_help')));
      for (final (title, body) in merkleTreeHelp) {
        expect(find.text(title), findsOneWidget);
        expect(find.text(body), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await modernShot('merkle_help');
    });

    for (final MapEntry(:key, value: (size, phone, dark)) in modernSizes.entries) {
      testWidgets('fits at $key', (tester) async {
        await pumpTool(
          tester,
          MerkleTreeDialog(initialTxids: _txids, expectedRoot: _root, embedded: true),
          size: size,
          phone: phone,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        final tree = find.byWidgetPredicate((w) => w is ModernCard && w.title == 'Tree');
        final mono = find.descendant(of: tree, matching: find.byType(ModernMono));
        expect(tester.getSize(mono).width, lessThan(tester.getSize(tree).width));
        await modernShot('merkle_$key');
      });
    }
  });

  testWidgets('each tool of the Tools tab draws its own head one time', (tester) async {
    await pumpTool(tester, const LearnPage());
    for (final label in ['Hash Calculator', 'Merkle Tree', 'Converter']) {
      LearnPage.openSubtab(label);
      await settleTool(tester);
      expect(find.byType(ModernPageHead), findsOneWidget);
      expect(find.byKey(const ValueKey('modern_page_back')), findsOneWidget);
      expect(find.widgetWithText(ModernPageHead, label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
