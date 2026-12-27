import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechains_page.dart' show DrivechainRequest;
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:sail_ui/sail_ui.dart';

/// Records the sidechain windows that the app opens.
class FakeSidechainWindows implements SidechainWindows {
  /// One entry per open: the chain name, and the tab and page route names.
  final opened = <(String, String?, String?)>[];
  int shownSidechains = 0;
  int closed = 0;

  @override
  bool isMain = true;

  @override
  ChainRail? rail;

  List<String> get chains => [for (final (chain, _, _) in opened) chain];

  @override
  Future<void> open(Binary chain, {PageRouteInfo? tab, PageRouteInfo? page}) async =>
      opened.add((chain.name, tab?.routeName, page?.routeName));

  @override
  Future<void> showSidechains([DrivechainRequest? request]) async => shownSidechains++;

  @override
  Future<void> closeWindow() async => closed++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
