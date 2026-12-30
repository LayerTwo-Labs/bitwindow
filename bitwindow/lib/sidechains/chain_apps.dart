import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sidechain_core/utils/desktop_window.dart';

const _chainFlag = '--sidechain-window=';
const _openFlag = '--open=';
const _showFlag = '--show=';
const _logFlag = '--log=';

/// The [LaunchArgs.show] value that shows the Sidechains tab of BitWindow.
const showSidechainsPage = 'sidechains';

/// True where each sidechain runs as an app of its own, in its own process.
bool get chainAppsSupported => Platform.isLinux;

/// What a BitWindow engine runs.
enum EngineKind {
  /// BitWindow: it owns the daemons and the sub-windows.
  main,

  /// A window of the process of another engine.
  subWindow,

  /// A chain app: the main window of its own process, attached to the daemons of BitWindow.
  chainApp;

  /// The engine starts, adopts and stops the daemons.
  bool get ownsDaemons => this == main;

  /// The engine is the main window of its process.
  bool get ownsWindows => this != subWindow;

  /// The kind of the engine that [args] start. [desktop] and [chainApps] default to this platform.
  static EngineKind of(List<String> args, {bool? desktop, bool? chainApps}) {
    if ((desktop ?? hasDesktopWindow) && args.firstOrNull == 'multi_window') {
      return subWindow;
    }
    if ((chainApps ?? chainAppsSupported) && LaunchArgs.parse(args).chain != null) {
      return chainApp;
    }
    return main;
  }
}

/// The command line of a BitWindow process.
class LaunchArgs {
  /// The registry key of the chain this process shows as an app of its own. Null in BitWindow.
  final String? chain;

  /// What the chain app shows: the chain, and an optional tab and page. With [show], what that page shows.
  final Map<String, dynamic>? open;

  /// The page of BitWindow to show.
  final String? show;

  /// A link to open, such as truthcoin://.
  final String? link;

  const LaunchArgs({this.chain, this.open, this.show, this.link});

  /// Reads [args]. Unknown flags drop out.
  factory LaunchArgs.parse(List<String> args) {
    String? chain;
    Map<String, dynamic>? open;
    String? show;
    String? link;
    for (final arg in args) {
      if (arg.startsWith(_chainFlag)) {
        chain = arg.substring(_chainFlag.length);
      } else if (arg.startsWith(_openFlag)) {
        try {
          open = jsonDecode(arg.substring(_openFlag.length)) as Map<String, dynamic>;
        } on FormatException {
          open = null;
        }
      } else if (arg.startsWith(_showFlag)) {
        show = arg.substring(_showFlag.length);
      } else if (!arg.startsWith('-') && arg.contains(':')) {
        link = arg;
      }
    }
    return LaunchArgs(chain: chain, open: open, show: show, link: link);
  }

  /// The window arguments of the chain app: the chain, and the tab and page it was asked for.
  Map<String, dynamic> get request => {...?open, 'chain': chain};
}

/// The command line that opens the chain app of [request], logging under [appDir].
List<String> chainAppArgs(Map<String, dynamic> request, Directory appDir) {
  final chain = request['chain'] as String;
  return ['$_chainFlag$chain', '$_openFlag${jsonEncode(request)}', '$_logFlag${chainLogFile(appDir, chain).path}'];
}

/// The command line that shows the Sidechains tab of BitWindow, at what [open] asks for.
List<String> showSidechainsArgs([Map<String, dynamic>? open]) => [
  '$_showFlag$showSidechainsPage',
  if (open != null) '$_openFlag${jsonEncode(open)}',
];

/// The output of the chain app of [chain].
File chainLogFile(Directory appDir, String chain) => File(p.join(appDir.path, 'chains', '$chain.log'));

/// Starts BitWindow processes, and takes the command lines of later launches of this app.
class AppLauncher {
  static const _channel = MethodChannel('bitwindow/launch');

  const AppLauncher();

  /// Starts this executable with [args]. The running process of the same app takes them when there is one.
  Future<void> launch(List<String> args) => _channel.invokeMethod<void>('launch', args);

  /// Runs [handler] on the command line of each later launch of this app, those that came before included.
  Future<void> onCommandLine(Future<void> Function(LaunchArgs args) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'commandLine') {
        await handler(LaunchArgs.parse((call.arguments as List<dynamic>).cast<String>()));
      }
    });
    return _channel.invokeMethod<void>('listen');
  }

  /// Quits the running chain apps of [chains], the registry keys of the chains.
  Future<void> quitChains(List<String> chains) => _channel.invokeMethod<void>('quitChains', chains);
}
