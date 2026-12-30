import 'dart:async';
import 'dart:io';

import 'package:bitwindow/pages/remove_encryption_page.dart';
import 'package:bitwindow/pages/success_page.dart';
import 'package:bitwindow/pages/welcome/create_another_wallet_page.dart';
import 'package:bitwindow/pages/welcome/wallet_backup_page.dart';
import 'package:bitwindow/widgets/hardware_device_picker.dart';
import 'package:bitwindow/widgets/import_descriptor_dialog.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'test_utils.dart';

const _windows = [
  ('desktop', Size(1256, 900), false, false),
  ('wide', Size(1920, 1080), false, false),
  ('narrow_dark', Size(760, 900), false, true),
  ('phone', Size(390, 844), true, false),
];

const _wordList = [
  'canvas', 'river', 'olive', 'magnet', 'dune', 'pilot', 'ladder', 'salt', 'orbit', 'maple', 'quiz', 'fox', //
];

List<String> _wordsFor(int count) => List.generate(count, (i) => _wordList[i % _wordList.length]);

typedef _Created = ({String kind, String? words, String? passphrase, String? key, String? script, String? path});

class _Writer extends WalletWriterProvider {
  _Writer() : super(bitwindowAppDir: Directory.systemTemp);

  Object? error;
  Completer<void>? hold;
  String? lastText;
  final created = <_Created>[];
  final multisigs = <({int m, int n, String script, int keys})>[];

  @override
  Future<Map<String, dynamic>> generateWalletFromEntropy(
    List<int> entropy, {
    String? name,
    String? passphrase,
    String? sourceText,
    int wordCount = 12,
    bool doNotSave = false,
    List<int> extraEntropy = const [],
  }) async {
    lastText = sourceText;
    return {'mnemonic': _wordsFor(wordCount).join(' '), 'entropy_hex': 'ab' * 16};
  }

  Future<void> _add(_Created wallet) async {
    await hold?.future;
    if (error case final error?) {
      throw error;
    }
    created.add(wallet);
  }

  @override
  Future<void> createBitcoinCoreWallet({
    required String name,
    required WalletGradient gradient,
    String? customMnemonic,
    String? passphrase,
    int account = 0,
    String? derivationPath,
    String? scriptType,
    String? privateDescriptor,
  }) => _add((
    kind: 'core',
    words: customMnemonic,
    passphrase: passphrase,
    key: privateDescriptor,
    script: scriptType,
    path: derivationPath,
  ));

  @override
  Future<void> createElectrumWallet({
    required String name,
    required WalletGradient gradient,
    String? customMnemonic,
    String? passphrase,
    String? xpubOrDescriptor,
    String? scriptType,
    int account = 0,
    String? derivationPath,
    String? hardwareDeviceType,
    String? hardwareFingerprint,
    String? privateDescriptor,
  }) => _add((
    kind: hardwareDeviceType ?? 'electrum',
    words: customMnemonic,
    passphrase: passphrase,
    key: xpubOrDescriptor,
    script: scriptType,
    path: derivationPath,
  ));

  @override
  Future<void> createWatchOnlyWallet({
    required String name,
    required WalletGradient gradient,
    required String xpubOrDescriptor,
  }) => _add((kind: 'watch', words: null, passphrase: null, key: xpubOrDescriptor, script: null, path: null));

  @override
  Future<wmpb.CreateMultisigWalletResponse> createMultisigWallet({
    required String name,
    required WalletGradient gradient,
    required int m,
    required int n,
    required String scriptType,
    required List<wmpb.MultisigCosignerInput> cosigners,
    wmpb.WalletType walletType = wmpb.WalletType.WALLET_TYPE_ELECTRUM,
  }) async {
    multisigs.add((m: m, n: n, script: scriptType, keys: cosigners.length));
    return wmpb.CreateMultisigWalletResponse(
      receiveDescriptor: 'wsh(sortedmulti($m,${_xpub('a')}/0/*))#aaaaaaaa',
      changeDescriptor: 'wsh(sortedmulti($m,${_xpub('a')}/1/*))#bbbbbbbb',
    );
  }
}

String _xpub(String tag) => 'tpub${tag * 107}';

class _WalletRPC extends Fake implements OrchestratorWalletRPC {
  wmpb.MnemonicKind kind = wmpb.MnemonicKind.MNEMONIC_KIND_BIP39;
  List<wmpb.HardwareDevice> devices = [
    wmpb.HardwareDevice(type: 'trezor', model: 'Trezor T', path: 'usb:1', fingerprint: 'd34db33f'),
    wmpb.HardwareDevice(type: 'bitbox02', model: 'BitBox02', path: 'usb:2', error: 'busy', errorCode: -12),
  ];
  Object? descriptorError;
  int seeds = 0;

  @override
  Future<wmpb.ListDerivationPathsResponse> listDerivationPaths({
    required String scriptType,
    required bool multisig,
    int account = 0,
  }) async => wmpb.ListDerivationPathsResponse(
    defaultPath: multisig ? "m/48'/1'/$account'/2'" : "m/84'/1'/0'",
    options: [wmpb.DerivationPathOption(path: "m/86'/1'/0'", label: 'Taproot')],
  );

  @override
  Future<wmpb.ValidateDerivationPathResponse> validateDerivationPath(String path, {bool multisig = false}) async =>
      path.startsWith('m/')
      ? wmpb.ValidateDerivationPathResponse(normalized: path, scriptType: path.startsWith("m/86'") ? 'tr' : '')
      : throw StateError('not a path');

  @override
  Future<List<wmpb.HardwareDevice>> enumerateHardwareDevices({String? passphrase}) async => devices;

  @override
  Future<wmpb.MnemonicKind> validateMnemonic(String mnemonic) async => kind;

  @override
  Future<wmpb.ValidateDescriptorResponse> validateDescriptor(String descriptor) async {
    if (descriptorError case final error?) {
      throw error;
    }
    return wmpb.ValidateDescriptorResponse(
      descriptor: descriptor,
      scriptType: 'wpkh',
      m: 1,
      n: 1,
      keys: [wmpb.ParsedCosigner(xpub: _xpub('d'))],
    );
  }

  @override
  Future<wmpb.DeriveKeystoreResponse> deriveKeystore({
    String? mnemonic,
    String? passphrase,
    wmpb.HardwareDeviceSelector? device,
    String? rawKey,
    String scriptType = '',
    bool multisig = false,
    int account = 0,
    String derivationPath = '',
  }) async => wmpb.DeriveKeystoreResponse(
    xpub: _xpub('bcdefghijk'[account + (device == null ? 0 : 5)]),
    originPath: derivationPath.isEmpty ? "84'/1'/0'" : derivationPath.substring(2),
    fingerprint: 'd34db33f',
  );
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final _WalletRPC wallet = _WalletRPC();
}

class _Reader extends FakeWallet {
  Object? error;
  final passwords = <String>[];

  @override
  Future<void> removeEncryption(String password) => _do(password);

  Future<void> _do(String password) async {
    if (error case final error?) {
      throw error;
    }
    passwords.add(password);
  }
}

Finder _button(String label) => find.widgetWithText(ModernButton, label);
Finder _row(String title) => find.widgetWithText(ModernRow, title);
Finder _field(String label) =>
    find.descendant(of: find.widgetWithText(ModernLabelled, label), matching: find.byType(EditableText));
final _back = find.byKey(const ValueKey('modern_step_back'));

bool _enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(_button(label)).onPressed != null;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// A page under the page of the test, so that a finished step can close.
Widget _host(WidgetBuilder page, {ValueChanged<Object?>? onDone}) => Builder(
  builder: (context) => TextButton(
    onPressed: () async {
      final result = await Navigator.of(context, rootNavigator: true).push<Object?>(sailRoute(builder: page));
      onDone?.call(result);
    },
    child: const Text('open'),
  ),
);

/// True when the panel of [key] shows in the right column, beside the card of the step.
bool _besideCard(WidgetTester tester, Key key) =>
    tester.getRect(find.byKey(key)).left >= tester.getRect(find.byKey(const ValueKey('modern_main')).last).right;

void main() {
  late _Writer writer;
  late _WalletRPC rpc;
  late _Reader reader;

  setUpAll(loadBundledFonts);

  setUp(() async {
    await registerModernFakes();
    final orchestrator = _Orchestrator();
    rpc = orchestrator.wallet;
    writer = _Writer();
    reader = _Reader();
    GetIt.I.unregister<WalletReaderProvider>();
    GetIt.I
      ..registerSingleton<WalletReaderProvider>(reader)
      ..registerSingleton<OrchestratorRPC>(orchestrator)
      ..registerSingleton<WalletWriterProvider>(writer);
  });

  tearDown(() => GetIt.I.reset());

  Future<void> open(WidgetTester tester, WidgetBuilder page, {ValueChanged<Object?>? onDone, Size? size}) async {
    await pumpModern(
      tester,
      _host(page, onDone: onDone),
      size: size ?? const Size(1256, 900),
      phone: size != null,
    );
    await _tap(tester, find.text('open'));
  }

  /// Pictures [page] in each window. [state] brings the page to its state.
  void pictures(String name, WidgetBuilder page, [Future<void> Function(WidgetTester tester)? state]) {
    for (final (window, size, phone, dark) in _windows) {
      testWidgets('$name fits $window', (tester) async {
        await pumpModern(tester, _host(page), size: size, phone: phone, dark: dark);
        await _tap(tester, find.text('open'));
        await state?.call(tester);
        expect(find.text('open'), findsNothing);
        expect(tester.takeException(), isNull);
        await modernShot('first_${name}_$window');
      });
    }
  }

  Future<void> typeWords(WidgetTester tester, String words) async {
    await tester.enterText(find.byType(EditableText).first, words);
    await tester.pumpAndSettle();
  }

  group('the seed', () {
    Widget seedPage(BuildContext _) => WalletBackupPage(onCreate: (seed) async {});
    pictures('seed', seedPage);
    pictures('seed_entropy', seedPage, (tester) => _tap(tester, _row('Your Entropy')));
    pictures('seed_reenter', seedPage, (tester) => _tap(tester, _button('Re-enter Words')));
    pictures('seed_import', (_) => const WalletBackupPage(mode: SeedEntryMode.importExisting));

    testWidgets('the wallet comes only after the same words', (tester) async {
      SeedBackup? made;
      await open(tester, (_) => WalletBackupPage(onCreate: (seed) async => made = seed));
      await _tap(tester, _button('Re-enter Words'));
      expect(_enabled(tester, 'Create Wallet'), isFalse);

      await typeWords(tester, ([..._wordsFor(11), 'wrong']).join(' '));
      expect(find.text('Word 12 does not match your backup'), findsOneWidget);
      expect(_enabled(tester, 'Create Wallet'), isFalse);

      await typeWords(tester, _wordsFor(12).join(' '));
      await _tap(tester, _button('Create Wallet'));
      expect(made!.mnemonic, _wordsFor(12).join(' '));
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('a wallet with no backup asks first', (tester) async {
      final made = <SeedBackup>[];
      await open(tester, (_) => WalletBackupPage(onCreate: (seed) async => made.add(seed)));
      await _tap(tester, _button('Create Without Backup'));
      expect(find.text('Create Wallet Without a Backup?'), findsOneWidget);
      expect(made, isEmpty);
      Finder answer(String label) => find.descendant(
        of: find.byKey(const ValueKey('skip_backup_panel')),
        matching: _button(label),
      );
      expect(_besideCard(tester, const ValueKey('skip_backup_panel')), isTrue);
      await modernShot('skip_backup');
      await _tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      expect(made, isEmpty);
      expect(find.text('Write Down Your Seed Phrase'), findsOneWidget);

      await _tap(tester, _button('Create Without Backup'));
      await _tap(tester, answer('Re-enter Words'));
      expect(find.text('Re-enter Your Words'), findsOneWidget);

      await _tap(tester, _back);
      await _tap(tester, _button('Create Without Backup'));
      await _tap(tester, answer('Create Without Backup'));
      expect(made, hasLength(1));
    });

    testWidgets('a failed create shows its error and can run again', (tester) async {
      Object? error = StateError('the disk is full');
      await open(
        tester,
        (_) => WalletBackupPage(
          onCreate: (_) async {
            if (error case final error?) {
              throw error;
            }
          },
        ),
      );
      await _tap(tester, _button('Re-enter Words'));
      await typeWords(tester, _wordsFor(12).join(' '));
      await _tap(tester, _button('Create Wallet'));
      expect(find.textContaining('the disk is full'), findsOneWidget);
      error = null;
      await _tap(tester, _button('Create Wallet'));
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('uses 24 words and own entropy', (tester) async {
      await open(tester, seedPage);
      await _tap(tester, _row('Use 24 Words'));
      expect(tester.widget<SailMnemonicGrid>(find.byType(SailMnemonicGrid)).words, hasLength(24));
      expect(_row('Use 12 Words'), findsOneWidget);

      await _tap(tester, _row('Your Entropy'));
      await typeWords(tester, 'dice 1 4 6');
      expect(writer.lastText, 'dice 1 4 6');
      expect(find.text('10 characters'), findsOneWidget);
      expect(find.text('Valid checksum'), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await tester.ensureVisible(find.byKey(const Key('mouse-entropy-pad')));
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.byKey(const Key('mouse-entropy-pad'))));
      await tester.pump();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(find.text('1 sample'), findsOneWidget);
      await _tap(tester, _button('Use These Words'));
      expect(find.text('Write Down Your Seed Phrase'), findsOneWidget);
    });

    testWidgets('a pasted phrase needs a good checksum, and takes a passphrase', (tester) async {
      Object? seed;
      await open(
        tester,
        (_) => const WalletBackupPage(mode: SeedEntryMode.importExisting),
        onDone: (value) => seed = value,
      );
      expect(find.text('0 of 12 words entered'), findsOneWidget);
      rpc.kind = wmpb.MnemonicKind.MNEMONIC_KIND_INVALID;
      await typeWords(tester, _wordsFor(12).join(' '));
      expect(find.textContaining('not a valid BIP39 phrase'), findsOneWidget);
      expect(_enabled(tester, 'Continue'), isFalse);

      rpc.kind = wmpb.MnemonicKind.MNEMONIC_KIND_BIP39;
      await typeWords(tester, _wordsFor(24).join(' '));
      expect(find.text('24 Words'), findsOneWidget);
      expect(find.text('Valid checksum'), findsOneWidget);

      await _tap(tester, _row('Add Passphrase'));
      expect(find.textContaining('A passphrase is not a password'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'extra');
      await tester.pump();
      await modernShot('first_seed_passphrase');
      await _tap(tester, _button('Yes, Add One'));
      expect(find.text('extra'), findsOneWidget);
      await _tap(tester, _button('Continue'));
      expect((seed! as SeedBackup).passphrase, 'extra');
      expect((seed! as SeedBackup).mnemonic, _wordsFor(24).join(' '));
    });
  });

  group('the setup', () {
    Widget page(BuildContext _) => const CreateAnotherWalletPage();

    Future<void> makeSeed(WidgetTester tester) async {
      await _tap(tester, _button('Re-enter Words'));
      await typeWords(tester, _wordsFor(12).join(' '));
      await _tap(tester, _button('Continue'));
    }

    Future<void> pasteKey(WidgetTester tester, String key) async {
      await _tap(tester, _row('xPub / Watch-Only'));
      await tester.enterText(_field('Extended Public Key'), key);
      await _tap(tester, _button('Add'));
    }

    pictures('setup', page);
    pictures('setup_device', page, (tester) => _tap(tester, _row('Hardware Wallet')));
    pictures('setup_watch', page, (tester) => _tap(tester, _row('Watch-Only')));
    pictures('setup_multisig', page, (tester) => _tap(tester, _row('Multisig')));
    pictures('setup_key', page, (tester) async {
      await _tap(tester, _row('Multisig'));
      await _tap(tester, _row('Key 1'));
    });
    pictures('setup_wallet', page, (tester) async {
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
    });
    pictures('setup_settings', page, (tester) async {
      await _tap(tester, _row('Multisig'));
      await _tap(tester, _row('Wallet Settings'));
    });

    testWidgets('the first wallet has the title of the first run', (tester) async {
      await open(tester, page);
      expect(find.text('Add a Wallet'), findsOneWidget);
      await _tap(tester, _back);
      reader.hasNoWallet = true;
      await _tap(tester, find.text('open'));
      expect(find.text('Set Up Your Wallet'), findsOneWidget);
      await modernShot('first_setup_first');
    });

    testWidgets('makes a wallet from a new seed and closes', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
      expect(find.text('Check Your Wallet'), findsOneWidget);
      expect(find.text('On disk (can sign)'), findsOneWidget);
      await _tap(tester, _row('View Seed'));
      expect(find.text('Key 1 Seed'), findsOneWidget);
      expect(find.text('canvas'), findsOneWidget);
      await modernShot('first_setup_view_seed');
      await _tap(tester, _button('Close'));

      await _tap(tester, _button('Create Wallet'));
      expect(writer.created.single.kind, 'core');
      expect(writer.created.single.words, _wordsFor(12).join(' '));
      expect(writer.created.single.path, "m/84'/1'/0'");
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('a failed create stays on the page with its error', (tester) async {
      writer.error = StateError('the disk is full');
      await open(tester, page);
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
      await _tap(tester, _button('Create Wallet'));
      expect(find.textContaining('the disk is full'), findsOneWidget);
      writer.error = null;
      await _tap(tester, _button('Create Wallet'));
      expect(writer.created, hasLength(1));
    });

    testWidgets('the settings and the standard paths change the wallet', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
      await _tap(tester, _row('Wallet Settings'));
      await _tap(tester, find.text('Bitcoin Core'));
      await _tap(tester, find.text('Electrum').last);
      await _tap(tester, _back);

      await _tap(tester, find.byWidgetPredicate((w) => w is ModernFieldButton && w.tooltip == 'Standard Paths'));
      await _tap(tester, find.textContaining('Taproot'));
      await _tap(tester, _button('Create Wallet'));
      final made = writer.created.single;
      expect((made.kind, made.script, made.path), ('electrum', 'taproot', "m/86'/1'/0'"));
    });

    testWidgets('a wrong path shows its error', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Hardware Wallet'));
      await tester.enterText(_field('Derivation Path'), 'nonsense');
      await tester.pumpAndSettle();
      expect(find.textContaining('Not a path'), findsOneWidget);
      expect(_enabled(tester, 'Connect a Device'), isFalse);
    });

    testWidgets('a device gives a wallet that the device signs for', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Hardware Wallet'));
      await _tap(tester, _button('Connect a Device'));
      expect(find.text('Busy — reconnect, then Rescan'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('first_device_picker');
      await _tap(tester, _row('Trezor T'));
      expect(find.text('Hardware (Trezor)'), findsOneWidget);
      expect(tester.widget<ModernField>(find.widgetWithText(ModernField, 'Derivation Path')).readOnly, isTrue);
      await _tap(tester, _button('Create Wallet'));
      expect(writer.created.single.kind, 'trezor');
    });

    testWidgets('a pasted key only watches, and can change', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Watch-Only'));
      await pasteKey(tester, 'nonsense');
      expect(find.text('That is not a valid extended public key'), findsOneWidget);
      await modernShot('first_paste_xpub');
      await tester.enterText(_field('Extended Public Key'), _xpub('a'));
      await _tap(tester, _button('Add'));
      expect(find.text('Watch-only'), findsOneWidget);

      final xpub = find.descendant(
        of: find.widgetWithText(ModernSavedRow, 'xPub'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(xpub, 'bad');
      await tester.pump();
      await _tap(tester, find.text('Save'));
      expect(find.text('That does not look like an xpub'), findsOneWidget);
      await tester.enterText(xpub, _xpub('e'));
      await tester.pump();
      await _tap(tester, find.text('Save'));
      await _tap(tester, _button('Create Wallet'));
      expect(writer.created.single.kind, 'watch');
      expect(writer.created.single.key, contains(_xpub('e')));
    });

    testWidgets('a descriptor makes the wallet and closes the setup', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Watch-Only'));
      await _tap(tester, _row('Import Descriptor'));
      expect(_enabled(tester, 'Import'), isFalse);
      rpc.descriptorError = StateError('no checksum');
      await tester.enterText(find.byType(EditableText), 'wpkh(${_xpub('d')})');
      await tester.pump();
      await _tap(tester, _button('Import'));
      expect(find.textContaining('No checksum'), findsOneWidget);
      await modernShot('first_import_descriptor');
      rpc.descriptorError = null;
      await _tap(tester, _button('Import'));
      expect(writer.created.single.kind, 'watch');
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('makes a multisig wallet and shows its descriptors', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Multisig'));
      expect(find.text('2 of 2'), findsOneWidget);
      expect(_enabled(tester, 'Create Wallet'), isFalse);
      await _tap(tester, _row('Add a Key'));
      expect(find.text('2 of 3'), findsOneWidget);

      await _tap(tester, _row('Key 1'));
      await _tap(tester, _row('Generate New Seed'));
      await makeSeed(tester);
      expect(find.text('Multisig'), findsOneWidget);
      await _tap(tester, _row('Key 2'));
      await pasteKey(tester, _xpub('a'));
      await _tap(tester, _row('Key 3'));
      await _tap(tester, _row('Hardware Wallet'));
      await _tap(tester, _row('Trezor T'));
      await modernShot('first_setup_multisig_full');

      await _tap(tester, _row('Key 1'));
      final name = find.descendant(
        of: find.widgetWithText(ModernSavedRow, 'Key Name'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(name, 'Laptop');
      await tester.pump();
      await _tap(tester, find.text('Save'));
      await _tap(tester, _back);
      expect(_row('Laptop'), findsOneWidget);

      await _tap(tester, find.text('2 of 3'));
      await _tap(tester, find.text('3 of 3').last);
      await _tap(tester, _button('Create Wallet'));
      expect(writer.multisigs.single, (m: 3, n: 3, script: 'wsh', keys: 3));
      expect(find.text('Multisig Wallet Created'), findsOneWidget);
      expect(_row('Save Coldcard File'), findsNothing, reason: 'a key has no fingerprint');
      expect(tester.takeException(), isNull);
      await modernShot('first_multisig_export');
      await _tap(tester, _button('Done'));
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('a deleted key goes, and a start over asks before a seed goes', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Multisig'));
      await _tap(tester, _row('Key 2'));
      await _tap(tester, _row('Delete Key'));
      expect(_row('Key 2'), findsNothing);

      await _tap(tester, _row('Key 1'));
      await _tap(tester, _row('Generate New Seed'));
      await makeSeed(tester);
      await _tap(tester, _back);
      await _tap(tester, _row('Watch-Only'));
      expect(find.text('Replace Keys?'), findsOneWidget);
      expect(
        find.text('This replaces all cosigners and discards 1 software key whose seed is held on disk.'),
        findsOneWidget,
      );
      expect(find.byType(SailModal), findsNothing);
      expect(_besideCard(tester, const ValueKey('confirm_panel')), isTrue);
      await modernShot('setup-replace');
      await _tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      expect(find.text('Check Your Wallet'), findsOneWidget, reason: 'the kept key shows again');
      await _tap(tester, _back);
      await _tap(tester, _row('Watch-Only'));
      await _tap(tester, _button('Replace'));
      expect(_row('xPub / Watch-Only'), findsOneWidget);
    });

    testWidgets('a kept seed shows its wallet again', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
      await _tap(tester, _back);
      await _tap(tester, _row('Hardware Wallet'));
      await _tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      expect(find.text('Check Your Wallet'), findsOneWidget);
    });

    testWidgets('the system back walks one step back', (tester) async {
      await open(tester, page);
      await _tap(tester, _row('Multisig'));
      await _tap(tester, _row('Key 1'));
      for (final title in ['Multisig', 'Add a Wallet']) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(title), findsWidgets);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ModernStep), findsNothing);
    });

    testWidgets('no second wallet while the first one is on its way', (tester) async {
      writer.hold = Completer();
      await open(tester, page);
      await _tap(tester, _row('Create a Wallet'));
      await makeSeed(tester);
      await tester.tap(_button('Create Wallet'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<ModernButton>(find.byType(ModernButton)).loading, isTrue);
      await tester.tap(find.byType(ModernButton));
      writer.hold!.complete();
      await tester.pumpAndSettle();
      expect(writer.created, hasLength(1));
      expect(find.byType(ModernStep), findsNothing);
    });
  });

  group('the device', () {
    pictures('device_pin', (_) => const TrezorPinDialog(), (tester) async {
      for (final position in [7, 2]) {
        await _tap(tester, find.byKey(Key('pin_position_$position')));
      }
    });
    pictures('device_passphrase', (_) => const DevicePassphraseDialog());

    testWidgets('the PIN gives the positions, and Clear empties it', (tester) async {
      Object? pin;
      await open(tester, (_) => const TrezorPinDialog(), onDone: (value) => pin = value);
      expect(_enabled(tester, 'Unlock'), isFalse);
      await _tap(tester, find.byKey(const Key('pin_position_1')));
      await _tap(tester, find.text('Clear'));
      expect(_enabled(tester, 'Unlock'), isFalse);
      await _tap(tester, find.byKey(const Key('pin_position_7')));
      await _tap(tester, find.byKey(const Key('pin_position_3')));
      await _tap(tester, _button('Unlock'));
      expect(pin, '73');
    });

    testWidgets('no device shows a text and a scan again', (tester) async {
      rpc.devices = [];
      prefetchHardwareDevices();
      await open(tester, (_) => const HardwareDevicePicker());
      expect(find.text('No devices found. Unlock the device and reconnect it.'), findsOneWidget);
      rpc.devices = [wmpb.HardwareDevice(type: 'ledger', path: 'usb:3')];
      await _tap(tester, _button('Rescan'));
      expect(_row('ledger'), findsOneWidget);
    });
  });

  group('the password', () {
    pictures('remove_encryption', (_) => const RemoveEncryptionPage());
    pictures('success', (_) => const SuccessPage(title: 'Encryption Removed'));

    testWidgets('an error of the backend shows on the page', (tester) async {
      reader.error = StateError('the disk is full');
      await open(tester, (_) => const RemoveEncryptionPage());
      await tester.enterText(find.byType(EditableText), 'a');
      await _tap(tester, _button('Remove Encryption'));
      expect(find.textContaining('the disk is full'), findsOneWidget);
    });
  });

  group('no wallet', () {
    pictures('no_wallet', (_) => const Scaffold(body: NoWalletCard()));

    testWidgets('each row opens its step', (tester) async {
      await open(tester, (_) => const Scaffold(body: NoWalletCard()));
      for (final (row, title) in [
        ('Generate Wallet', 'Write Down Your Seed Phrase'),
        ('Paste Seed Phrase', 'Enter Your Seed Phrase'),
      ]) {
        await _tap(tester, _row(row));
        expect(find.text(title), findsOneWidget);
        await _tap(tester, _back);
      }
      await _tap(tester, _row('Import Descriptor'));
      expect(find.byType(ImportDescriptorDialog), findsOneWidget);
    });
  });
}
