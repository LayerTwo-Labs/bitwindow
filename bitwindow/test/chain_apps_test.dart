import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/sidechains/chain_apps.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LaunchArgs', () {
    test('reads the chain, the request, the page and a link', () {
      final args = LaunchArgs.parse([
        '--sidechain-window=thunder',
        '--open=${jsonEncode({
          'chain': 'thunder',
          'tab': {'name': 'ConsoleTabRoute'},
        })}',
        '--log=/tmp/thunder.log',
        '--show=sidechains',
        'truthcoin://market/1',
      ]);

      expect(args.chain, 'thunder');
      expect(args.request, {
        'chain': 'thunder',
        'tab': {'name': 'ConsoleTabRoute'},
      });
      expect(args.show, showSidechainsPage);
      expect(args.link, 'truthcoin://market/1');
    });

    test('a request without --open is the chain alone, and the flag names the chain', () {
      expect(LaunchArgs.parse(['--sidechain-window=coinshift']).request, {'chain': 'coinshift'});
      expect(LaunchArgs.parse(['--sidechain-window=coinshift', '--open={"chain":"thunder"}']).request, {
        'chain': 'coinshift',
      });
    });

    test('unknown flags and a broken request drop out', () {
      final args = LaunchArgs.parse(['--verbose', '--open={not json', '-NSDocumentRevisionsDebugMode', 'YES']);

      expect(args.chain, isNull);
      expect(args.open, isNull);
      expect(args.show, isNull);
      expect(args.link, isNull);
    });

    test('the chain app command line reads back as the request, with a log under the datadir', () {
      final request = {
        'chain': 'thunder',
        'page': {'name': 'X'},
      };
      final args = chainAppArgs(request, Directory('/data'));

      expect(args.last, '--log=/data/chains/thunder.log');
      final parsed = LaunchArgs.parse(args);
      expect(parsed.chain, 'thunder');
      expect(parsed.request, request);
      expect(LaunchArgs.parse(showSidechainsArgs()).show, showSidechainsPage);
    });
  });

  group('EngineKind', () {
    test('no arguments, or a link, start BitWindow, which owns the daemons', () {
      for (final args in [
        <String>[],
        ['truthcoin://market/1'],
        ['--show=sidechains'],
      ]) {
        final kind = EngineKind.of(args, desktop: true, chainApps: true);
        expect(kind, EngineKind.main, reason: '$args');
        expect(kind.ownsDaemons, isTrue);
        expect(kind.ownsWindows, isTrue);
      }
    });

    test('a chain app attaches to the daemons and owns the windows of its process', () {
      final kind = EngineKind.of(['--sidechain-window=thunder', '--log=/tmp/t.log'], desktop: true, chainApps: true);

      expect(kind, EngineKind.chainApp);
      expect(kind.ownsDaemons, isFalse);
      expect(kind.ownsWindows, isTrue);
    });

    test('a sub-window attaches and owns no windows', () {
      final kind = EngineKind.of(['multi_window', '1', '{}'], desktop: true, chainApps: true);

      expect(kind, EngineKind.subWindow);
      expect(kind.ownsDaemons, isFalse);
      expect(kind.ownsWindows, isFalse);
    });

    test('without chain apps a chain flag starts BitWindow', () {
      expect(EngineKind.of(['--sidechain-window=thunder'], desktop: true, chainApps: false), EngineKind.main);
    });
  });

  test('the desktop entry script installs an app for each hosted chain', () {
    final script = File('scripts/install-desktop-entry.sh').readAsStringSync();
    final list = RegExp(r'for chain in ([^;]*);').firstMatch(script)![1]!;

    expect(RegExp(r'\w+:\w+').allMatches(list).map((m) => m[0]).toSet(), {
      for (final m in hostedModules) '${m.chain.registryKey}:${m.appName.replaceAll(' ', '_')}',
    });
  });
}
