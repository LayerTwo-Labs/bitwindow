/// What the Game tab says while it has no game to show.
({String title, String body, String? detail}) sidepotWait(String? error) {
  if (error == null) {
    return (
      title: 'Waiting for the Sidepot node',
      body: 'The first start takes several minutes while it reads the eCash blocks.',
      detail: null,
    );
  }
  final progress = RegExp(r'catching up: (.+)').firstMatch(error)?.group(1);
  if (progress != null) {
    return (
      title: 'Catching up with eCash',
      body:
          'The game shows here once the node has read the eCash blocks. It keeps its progress if you close BitWindow.',
      detail: progress,
    );
  }
  return (
    title: 'The Sidepot node is not answering',
    body:
        'Stop Sidepot and start it again. If Stop does nothing, close BitWindow, end sidepot-node in the '
        'task manager, and open BitWindow again.',
    detail: error,
  );
}
