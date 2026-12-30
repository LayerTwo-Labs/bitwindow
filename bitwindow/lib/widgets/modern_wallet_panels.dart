import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_receive.dart';
import 'package:bitwindow/widgets/modern_send.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The L1 panels that open beside Home.
enum WalletPanel {
  send('Send'),
  receive('Receive');

  final String label;

  const WalletPanel(this.label);

  static WalletPanel? ofLabel(String label) => values.where((panel) => panel.label == label).firstOrNull;
}

/// The panel that Home opens beside it.
final walletPanelRequest = ValueNotifier<WalletPanel?>(null);

/// Shows [panel] beside the L1 Home page, from any page.
void openWalletPanel(WalletPanel panel) {
  GetIt.I.get<ChainRail>().showL1();
  GetIt.I.get<AppRouter>().navigate(const OverviewRoute());
  walletPanelRequest.value = panel;
}

/// Opens [panel] beside the page of [context]. A second call closes it, or keeps it with no [toggle].
Future<void> showWalletPanel(BuildContext context, WalletPanel panel, {bool toggle = true}) => ModernColumns.show(
  context,
  id: panel.name,
  toggle: toggle,
  phonePage: true,
  (context, close) => switch (panel) {
    WalletPanel.send => SendPanel(close: close),
    WalletPanel.receive => ReceivePanel(close: close),
  },
);

/// Opens the panel of [walletPanelRequest] beside the page. An open Send panel keeps its form.
class WalletPanelRequests extends StatefulWidget {
  final Widget child;

  const WalletPanelRequests({super.key, required this.child});

  @override
  State<WalletPanelRequests> createState() => _WalletPanelRequestsState();
}

class _WalletPanelRequestsState extends State<WalletPanelRequests> {
  @override
  void initState() {
    super.initState();
    walletPanelRequest.addListener(_schedule);
    _schedule();
  }

  @override
  void dispose() {
    walletPanelRequest.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (walletPanelRequest.value == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final panel = walletPanelRequest.value;
      if (panel == null || !mounted) {
        return;
      }
      walletPanelRequest.value = null;
      if (panel == WalletPanel.send && SendPanel.isOpen) {
        WalletPage.leaveReceipt();
      } else {
        showWalletPanel(context, panel, toggle: false);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
