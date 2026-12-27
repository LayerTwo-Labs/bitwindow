import 'package:bitwindow/pages/mining/mining_parts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The key of a signet challenge: the hash of a P2WPKH challenge, else the whole script.
String signetKey(String challenge) =>
    challenge.length == 44 && challenge.startsWith('0014') ? challenge.substring(4) : challenge;

/// The Mining subtab on signet, where one server signs every block.
class SignetMiningTab extends StatelessWidget {
  const SignetMiningTab({super.key});

  @override
  Widget build(BuildContext context) {
    final conf = GetIt.I.get<BitcoinConfProvider>();
    return ListenableBuilder(
      listenable: conf,
      builder: (context, _) {
        final server = conf.currentConfig?.getEffectiveSetting('addnode', 'signet') ?? 'an unknown server';
        final key = signetKey(conf.currentConfig?.getEffectiveSetting('signetchallenge', 'signet') ?? '');
        final shortKey = key.length > 12 ? '${key.substring(0, 8)}…${key.substring(key.length - 4)}' : key;
        final reason =
            'On Signet, you cannot mine. Mining is done by a server located at $server, which signs blocks using key $shortKey.';
        if (!context.sailTheme.isClassic) {
          return ModernToolPage(
            title: 'Mining',
            children: (context) => [
              ModernCard(title: 'Signet', child: ModernText(reason, maxLines: 6)),
            ],
          );
        }
        return Align(
          alignment: Alignment.topLeft,
          child: SailStrip(
            lead: MiningStripLead(title: 'Signet', subtitle: reason),
          ),
        );
      },
    );
  }
}
