import 'package:auto_route/auto_route.dart';
import 'package:bitnames/bitnames_module.dart';
import 'package:bitnames/pages/tabs/activity_page.dart';
import 'package:bitnames/pages/tabs/clipboard_page.dart';
import 'package:bitnames/pages/tabs/lookup_page.dart';
import 'package:bitnames/pages/tabs/my_names_page.dart';
import 'package:bitnames/pages/tabs/paymail_page.dart';
import 'package:sail_ui/shell/shell.dart';

part 'router.gr.dart';

@AutoRouterConfig(replaceInRouteName: 'Page,Route')
class AppRouter extends RootStackRouter {
  AppRouter();

  @override
  RouteType get defaultRouteType => const RouteType.adaptive();

  @override
  List<AutoRoute> get routes => sidechainShellRoutes(BitnamesModule());
}
