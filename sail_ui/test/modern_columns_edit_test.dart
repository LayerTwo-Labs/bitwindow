import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  setUpAll(loadModernFonts);

  testWidgets('the end of an edit closes the panel of the edit', (tester) async {
    final editing = ValueNotifier(true);
    await pumpModern(
      tester,
      ValueListenableBuilder(
        valueListenable: editing,
        builder: (context, value, _) => ModernColumns(
          editing: value,
          child: Builder(
            builder: (context) => ModernLink(
              'open',
              onTap: () => ModernColumns.show(
                context,
                (context, close) => ModernPanel(title: 'Add Widget', close: close),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Add Widget'), findsOneWidget);

    editing.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Add Widget'), findsNothing);
  });

  testWidgets('a step closes its panel after a resize moves the panel to a phone sheet', (tester) async {
    final phone = ValueNotifier(false);
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) => ModernLink(
            'open',
            onTap: () => ModernColumns.show(
              context,
              (_, close) => Builder(
                builder: (context) => ModernPanel(
                  title: 'Add Widget',
                  close: close,
                  children: [
                    ModernLink(
                      'pick',
                      onTap: () => ModernColumns.step(
                        context,
                        (context, back) => ModernPanel(
                          title: 'Size',
                          close: back,
                          children: [ModernLink('add', onTap: close)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      wrap: (app) => ValueListenableBuilder(
        valueListenable: phone,
        builder: (context, value, _) => PhoneLayoutScope(phone: value, child: app),
      ),
    );
    SailStyleValues.phoneLayoutOverride = null;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();

    phone.value = true;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(ModalBarrier), findsNWidgets(2));
    expect(find.text('Size'), findsOneWidget);

    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(find.text('Size'), findsNothing);
    expect(find.text('Add Widget'), findsNothing);
  });
}
