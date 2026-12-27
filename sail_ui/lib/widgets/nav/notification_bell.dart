import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const _panelWidth = 380.0;
const _panelMaxListHeight = 360.0;

class NotificationBell extends StatelessWidget {
  /// Shows a labelled outline button instead of the bell icon.
  final String? label;

  const NotificationBell({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      return const SizedBox.shrink();
    }
    final provider = GetIt.I.get<NotificationProvider>();

    return SailButton(
      variant: label == null ? ButtonVariant.icon : ButtonVariant.outline,
      icon: SailSVGAsset.bell,
      label: label,
      small: true,
      onPressed: () => showNotificationMenu(context, provider, alignEnd: label == null),
    );
  }
}

/// Opens the notifications under the widget of [context]. [alignEnd] lines up the right edges, else the left edges.
Future<void> showNotificationMenu(BuildContext context, NotificationProvider provider, {bool alignEnd = true}) async {
  final bounds = getGlobalBoundsForContext(context);
  await showSailMenu(
    context: context,
    preferredAnchorPoint: alignEnd ? bounds.bottomRight : bounds.bottomLeft,
    alignment: alignEnd ? Alignment.topRight : Alignment.topLeft,
    menu: SailMenu(
      width: _panelWidth,
      items: [_NotificationPanel(provider: provider)],
    ),
  );
}

class _NotificationPanel extends StatelessWidget implements SailMenuEntity {
  final NotificationProvider provider;

  const _NotificationPanel({required this.provider});

  @override
  double get height => _panelMaxListHeight;
  @override
  double get width => _panelWidth;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return AnimatedBuilder(
      animation: provider,
      builder: (context, _) {
        final items = provider.history;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(child: SailText.primary13('Notifications', bold: true)),
                  if (items.isNotEmpty)
                    SailButton(
                      variant: ButtonVariant.ghost,
                      label: 'Clear All',
                      small: true,
                      onPressed: () async => provider.clearAll(),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.colors.divider),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SailText.primary12('No notifications', color: theme.colors.textSecondary),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: _panelMaxListHeight),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  separatorBuilder: (context, _) => Divider(height: 1, color: theme.colors.divider),
                  itemBuilder: (context, i) => _NotificationRow(item: items[i], provider: provider),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NotificationRow extends StatelessWidget {
  final NotificationItem item;
  final NotificationProvider provider;

  const _NotificationRow({required this.item, required this.provider});

  NotificationActionHandler? get _handler => item.action.isNotEmpty && GetIt.I.isRegistered<NotificationActions>()
      ? GetIt.I.get<NotificationActions>()[item.action]
      : null;

  /// Closes the panel and runs the action of the item.
  Future<void> _runAction(BuildContext context, NotificationActionHandler handler) async {
    final navigator = Navigator.of(context);
    navigator.pop();
    if (await handler(navigator.context, item)) {
      await provider.markRead(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final handler = _handler;
    final row = _row(context);
    if (handler == null) {
      return row;
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _runAction(context, handler),
        child: row,
      ),
    );
  }

  Widget _row(BuildContext context) {
    final theme = SailTheme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: SailSVG.fromAsset(
              notificationTypeIcon(item.dialogType),
              width: 14,
              height: 14,
              color: notificationTypeColor(theme.colors, item.dialogType),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: SailText.primary13(item.title, color: theme.colors.text, bold: true)),
                    const SizedBox(width: 8),
                    SailText.primary12(_timeAgo(item.timestamp), color: theme.colors.textTertiary),
                  ],
                ),
                SailText.primary12(item.content, color: theme.colors.textSecondary),
                for (final link in item.links) ...[
                  const SizedBox(height: 4),
                  NotificationLinkText(link: link),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          SailTooltip(
            message: 'Dismiss',
            child: SailTappable(
              onTap: () async => provider.dismiss(item.id),
              borderRadius: theme.chrome.radius,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: SailSVG.fromAsset(SailSVGAsset.x, width: 14, height: 14, color: theme.colors.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The icon of a notification of [type].
SailSVGAsset notificationTypeIcon(DialogType type) => switch (type) {
  DialogType.info => SailSVGAsset.info,
  DialogType.error => SailSVGAsset.circleAlert,
  DialogType.success => SailSVGAsset.circleCheck,
};

/// The icon color of a notification of [type].
Color notificationTypeColor(SailColor colors, DialogType type) => switch (type) {
  DialogType.info => colors.info,
  DialogType.error => colors.error,
  DialogType.success => colors.success,
};

String _timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) {
    return 'just now';
  }
  return '${compactDuration(d)} ago';
}
