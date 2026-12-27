import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Closes a panel of [askInPanel] with an answer.
typedef ModernAnswer<T> = Future<void> Function([T? answer]);

/// Shows a panel that gives an answer, over the open panel or beside the page. Null when it closes with no answer.
Future<T?> askInPanel<T>(BuildContext context, Widget Function(BuildContext context, ModernAnswer<T> done) builder) {
  final answer = Completer<T?>();
  void complete(T? value) {
    if (!answer.isCompleted) {
      answer.complete(value);
    }
  }

  unawaited(
    ModernColumns.ask(
      context,
      refused: () => complete(null),
      (context, close) => _Asked(
        onGone: () => complete(null),
        child: builder(context, ([value]) async {
          complete(value);
          await close();
        }),
      ),
    ),
  );
  return answer.future;
}

/// Asks the user to confirm an action, in the right column or in a phone sheet. True when the user taps [action].
/// [children] show under [text]. A false [enabled] greys the button.
Future<bool> confirmInPanel(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  bool destructive = false,
  bool enabled = true,
  List<Widget> children = const [],
}) async =>
    await askInPanel<bool>(
      context,
      (context, done) => ModernPanel(
        key: const ValueKey('confirm_panel'),
        title: title,
        close: done,
        footer: ModernButton(
          action,
          key: const ValueKey('confirm_action'),
          destructive: destructive,
          onPressed: enabled ? () => done(true) : null,
        ),
        children: [
          if (text.isNotEmpty) ModernText(text, maxLines: 20),
          if (text.isNotEmpty && children.isNotEmpty) const SizedBox(height: 12),
          ...children,
        ],
      ),
    ) ??
    false;

/// Tells when its panel left the screen.
class _Asked extends StatefulWidget {
  final VoidCallback onGone;
  final Widget child;

  const _Asked({required this.onGone, required this.child});

  @override
  State<_Asked> createState() => _AskedState();
}

class _AskedState extends State<_Asked> {
  @override
  void dispose() {
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shows a text in the right column or in a phone sheet, until the user closes it.
Future<void> tellInPanel(
  BuildContext context, {
  required String title,
  String text = '',
  List<Widget> children = const [],
}) => askInPanel<void>(
  context,
  (context, done) => ModernPanel(
    key: const ValueKey('info_panel'),
    title: title,
    close: done,
    children: [
      if (text.isNotEmpty) ModernText(text, maxLines: 60),
      if (text.isNotEmpty && children.isNotEmpty) const SizedBox(height: 12),
      ...children,
    ],
  ),
);
