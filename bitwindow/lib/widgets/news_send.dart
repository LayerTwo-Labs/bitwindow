import 'package:bitwindow/utils/error_text.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Runs [send], a paid CoinNews action. When [shown] is false at the end, a notification
/// shows the result: the reason of a failure, or [done] with [detail].
Future<T> sendNews<T>(
  Future<T> Function() send, {
  required bool Function() shown,
  String? done,
  String detail = '',
}) async {
  final T result;
  try {
    result = await send();
  } catch (e) {
    if (!shown()) {
      GetIt.I.get<NotificationProvider>().add(
        title: 'News send failed',
        content: errorText(e),
        dialogType: DialogType.error,
      );
    }
    rethrow;
  }
  if (done != null && !shown()) {
    GetIt.I.get<NotificationProvider>().add(title: done, content: detail, dialogType: DialogType.success);
  }
  return result;
}
