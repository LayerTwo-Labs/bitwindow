import 'dart:async';

import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/deeplink/deep_link_service.dart';
import 'package:truthcoin/deeplink/scheme_registration.dart';

const bitwindowSchemeHost = SchemeHost(
  desktopFile: 'bitwindow.desktop',
  name: 'BitWindow',
  comment: 'Drivechain wallet and sidechains',
  wmClass: 'bitwindow',
);

/// True when the app links plugin serves [os]. It has no phone build.
bool truthcoinLinksServe(String os) => const {'macos', 'windows', 'linux'}.contains(os);

/// Opens truthcoin:// links, and [initialLink] from the command line, in the Truthcoin window of BitWindow, and tells
/// Windows and Linux that BitWindow opens the scheme.
DeepLinkService startTruthcoinLinks(Logger log, {String? initialLink}) {
  unawaited(registerTruthcoinScheme(log, host: bitwindowSchemeHost));
  final service = DeepLinkService.live(log: log, navigator: ChainWindowNavigator(Truthcoin()))..start();
  final uri = initialLink == null ? null : Uri.tryParse(initialLink);
  if (uri != null) {
    service.handle(uri);
  }
  return service;
}
