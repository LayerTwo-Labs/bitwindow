import 'dart:io';

import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/message_signer.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/address_list.dart';
import 'package:bitwindow/widgets/converter_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  final logFile = File('bitwindow.log');

  test('each window type maps to its page', () {
    expect(windowPage(SubWindowTypes.addressbookId, const {}, logFile), isA<AddressBookTable>());
    expect(windowPage(SubWindowTypes.messageSignerId, const {}, logFile), isA<MessageSigner>());
    expect(windowPage(SubWindowTypes.converterId, const {}, logFile), isA<ConverterWindow>());
  });

  test('a sidechain window maps to the chain view of the desktop window', () {
    GetIt.I.registerSingleton<Logger>(Logger());
    addTearDown(GetIt.I.reset);
    final arguments = {'chain': 'thunder'};

    final page = windowPage(sidechainWindowId, arguments, logFile);

    expect(page, isA<SidechainWindowApp>());
    expect((page as SidechainWindowApp).arguments, arguments);
  });

  test('an unknown window type maps to an error card', () {
    expect(windowPage('nope', const {}, logFile), isA<SailCard>());
  });
}
