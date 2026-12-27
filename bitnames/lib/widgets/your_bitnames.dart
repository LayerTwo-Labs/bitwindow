import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Bitnames that the wallet owns.
class YourBitnames extends StatelessWidget {
  static const int maxRows = 3;

  final Future<void> Function() onSeeAll;

  const YourBitnames({super.key, required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final names = GetIt.I.get<BitnamesProvider>();
    return ListenableBuilder(
      listenable: names,
      builder: (context, _) {
        final owned = names.entries.where((e) => names.ownedHashes.contains(e.hash)).toList();
        return Column(
          key: const ValueKey('home_bitnames'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            ModernSectionHead('Your BitNames', actions: [ModernLink.seeAll(onTap: onSeeAll)]),
            const SizedBox(height: 12),
            ModernCard(
              padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (names.isLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: LoadingIndicator()),
                    )
                  else if (owned.isEmpty && names.error == null)
                    const ModernEmpty('No BitNames yet'),
                  for (final entry in owned.take(maxRows))
                    ModernRow(
                      key: ValueKey('bitname_${entry.hash}'),
                      icon: SailSVGAsset.atSign,
                      iconColor: chainColor(BinaryType.BINARY_TYPE_BITNAMES),
                      title: names.getFriendlyName(entry.hash) ?? entry.plaintextName ?? shortId(entry.hash),
                      subtitle: shortId(entry.hash),
                      trailing: switch (entry.details.paymailFeeSats) {
                        final sats? => ModernAmount(formatSatoshis(sats), 'postage'),
                        null => null,
                      },
                      onTap: onSeeAll,
                    ),
                  if (names.error case final error?)
                    Padding(padding: const EdgeInsets.only(bottom: 10), child: ModernCardError(error)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
