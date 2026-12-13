import 'package:connectrpc/connect.dart' show ConnectException;

/// The reason of a failed call, with no exception class name and no RPC code.
String errorReason(Object error) => switch (error) {
  ConnectException(:final message) when message.isNotEmpty => message,
  _ => error.toString(),
};

/// The reason of a failed call, as one sentence with no exception class name.
String errorText(Object error) {
  final reason = errorReason(error);
  return reason.isEmpty ? reason : '${reason[0].toUpperCase()}${reason.substring(1)}';
}
