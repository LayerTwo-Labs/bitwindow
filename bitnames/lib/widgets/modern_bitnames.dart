import 'dart:convert';

import 'package:bitnames/pages/tabs/my_names_page.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/providers/nickname_claims.dart';
import 'package:bitnames/routing/router.dart';
import 'package:bitnames/utils/nickname.dart';
import 'package:bitnames/widgets/modern_nickname.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sail_ui/shell/publish_key_panel.dart';
import 'package:thirds/blake3.dart';

/// The BitNames page: the names of the wallet, all names, and the panels to reserve, register and read a name.
class ModernBitnames extends StatelessWidget {
  final BitnamesViewModel model;

  const ModernBitnames({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<NicknameClaims>(),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final query = model.searchController.text;
    final searching = query.trim().isNotEmpty;
    final claims = GetIt.I.get<NicknameClaims>();
    final pending = [
      for (final claim in claims.claims)
        if (claims.stateOf(claim) is ClaimConfirming || claims.stateOf(claim) is ClaimLost)
          if (claim.name.contains(query.trim().toLowerCase())) claim,
    ];
    return ModernToolPage(
      title: 'BitNames',
      search: ModernSearch(model.searchController, 'Search bitnames...'),
      children: (context) => [
        ModernActionRow(
          children: [
            ModernAction(
              icon: SailSVGAsset.atSign,
              label: 'Get nickname',
              onTap: () => ModernColumns.show(
                context,
                id: 'nickname',
                phonePage: true,
                (_, close) => ModernPanelStack(
                  home: (_) => NicknameFindPanel(page: context, close: close, openName: openBitname),
                ),
              ),
            ),
            ModernAction(
              icon: SailSVGAsset.atSign,
              label: 'Register',
              onTap: () => ModernColumns.show(
                context,
                id: 'form',
                phonePage: true,
                (_, close) => BitnameFormPanel(model: model, page: context, close: close),
              ),
            ),
            ModernAction(
              icon: SailSVGAsset.messageCircle,
              label: 'PayMail',
              onTap: () => GetIt.I.get<ChainNavigator>().openTab(const PaymailTabRoute()),
            ),
          ],
        ),
        if (claims.error case final error?) ModernCardError(error),
        _list(
          'Your BitNames',
          model.ownedEntries(query),
          pending: pending,
          empty: searching ? 'No BitNames match your search' : 'You have no BitNames',
        ),
        _list(
          'All BitNames',
          [
            for (final entry in model.entries)
              if (!model.provider.ownedHashes.contains(entry.hash)) entry,
          ],
          empty: searching ? 'No BitNames match your search' : 'No other BitNames registered yet',
        ),
      ],
    );
  }

  Widget _list(
    String title,
    List<BitnameEntry> entries, {
    List<NicknameClaim> pending = const [],
    required String empty,
  }) => ModernListSliver(
    title: title,
    trailing: model.loadError == null ? null : ModernLink('Retry', onTap: model.provider.fetch),
    error: model.loadError,
    loadingText: model.isLoading ? 'Loading bitnames...' : null,
    emptyText: empty,
    itemCount: pending.length + entries.length,
    itemBuilder: (context, i) => i < pending.length ? _ClaimRow(pending[i]) : _BitnameRow(entries[i - pending.length]),
  );
}

/// Opens the panel of the name [hash] beside [page].
Future<void> openBitname(BuildContext page, String hash) async {
  final entry = GetIt.I.get<BitnamesProvider>().byHash(hash);
  if (entry == null) {
    return;
  }
  return ModernColumns.show(
    page,
    id: entry.hash,
    phonePage: true,
    (context, close) => ModernBitnamePanel(entry: entry, close: close),
  );
}

/// A claim of the wallet that no block registered yet, or that an older claim took.
class _ClaimRow extends StatelessWidget {
  final NicknameClaim claim;

  const _ClaimRow(this.claim);

  @override
  Widget build(BuildContext context) {
    final state = GetIt.I.get<NicknameClaims>().stateOf(claim);
    Future<void> open() => ModernColumns.show(
      context,
      id: 'claim:${claim.reservationTxid}',
      phonePage: true,
      (_, close) => ModernPanelStack(
        home: (_) => NicknameClaimReceipt(claim: claim, page: context, close: close, openName: openBitname),
      ),
    );
    return switch (state) {
      ClaimConfirming(:final confirmations) => ModernRow(
        key: ValueKey('claim_${claim.name}'),
        icon: SailSVGAsset.hourglass,
        accent: true,
        title: claim.name,
        subtitle: 'Confirming',
        trailing: ModernAmount('$confirmations/2', '', chevron: true),
        onTap: open,
      ),
      _ => ModernRow(
        key: ValueKey('claim_${claim.name}'),
        leading: ModernIconCircle(icon: SailSVGAsset.x, color: SailTheme.of(context).colors.error),
        title: claim.name,
        subtitle: 'Claim lost',
        onTap: open,
      ),
    };
  }
}

class _BitnameRow extends StatelessWidget {
  final BitnameEntry entry;

  const _BitnameRow(this.entry);

  @override
  Widget build(BuildContext context) {
    final postage = entry.details.paymailFeeSats;
    final claims = GetIt.I.get<NicknameClaims>();
    final state = switch (claims.claimOf(entry.hash)) {
      final claim? => claims.stateOf(claim),
      null => null,
    };
    return ModernRow(
      icon: SailSVGAsset.atSign,
      title: entry.plaintextName ?? '<unknown>',
      subtitle: switch (state) {
        ClaimNotFinal(:final daysLeft) => 'Final in ~${daysText(daysLeft)}',
        _ => shortId(entry.hash),
      },
      trailing: postage == null ? null : ModernAmount(formatSatoshis(postage), 'postage', chevron: true),
      onTap: () => ModernColumns.show(
        context,
        id: entry.hash,
        phonePage: true,
        (context, close) => ModernBitnamePanel(entry: entry, close: close),
      ),
    );
  }
}

/// Every field of one BitName, and the data that its address serves. A tap on a field copies it.
class ModernBitnamePanel extends StatelessWidget {
  final BitnameEntry entry;
  final Future<void> Function() close;

  const ModernBitnamePanel({super.key, required this.entry, required this.close});

  @override
  Widget build(BuildContext context) {
    final names = GetIt.I.get<BitnamesProvider>();
    final claims = GetIt.I.get<NicknameClaims>();
    final mine = names.ownedHashes.contains(entry.hash);
    final name = entry.plaintextName;
    final owner = names.owners[entry.hash];
    final state = switch (claims.claimOf(entry.hash)) {
      final claim? when mine => claims.stateOf(claim),
      _ => null,
    };
    final pay = name == null || owner == null || mine ? null : payNickname(context, name, owner);
    return ModernPanel(
      title: name ?? 'BitName Details',
      close: close,
      children: [
        if (name != null && !mine)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ModernButton(
                    'Send message',
                    onPressed: () => GetIt.I.get<ChainNavigator>().openTab(const PaymailTabRoute()),
                  ),
                ),
                if (pay != null)
                  Expanded(child: ModernButton('Pay with ${activeTicker.name}', secondary: true, onPressed: pay)),
              ],
            ),
          ),
        if (state case ClaimNotFinal(:final daysLeft))
          ModernFactRow(
            icon: SailSVGAsset.clock,
            title: 'Final in ~${daysText(daysLeft)}',
            subtitle: 'An older claim can still take it, and you cannot send it yet.',
          ),
        for (final (label, value) in bitnameFields(entry, grouped: true))
          ModernValueRow(label, value, onTap: () => copyValue(context, label, value)),
        if (entry.details.commitment != null) ResolvedCommitment(bitname: entry.hash),
      ],
    );
  }
}

/// The forms that reserve and register a BitName.
class BitnameFormPanel extends StatelessWidget {
  final BitnamesViewModel model;

  /// The page under the panel, which shows the result after the panel closes.
  final BuildContext page;
  final Future<void> Function() close;

  const BitnameFormPanel({super.key, required this.model, required this.page, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, model.registerNameController]),
    builder: (context, _) => ModernPanelStack(
      home: (context) => model.form == BitnamesForm.register ? _register(context) : _reserve(),
    ),
  );

  Widget _tabs() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ModernPillTabs(
      labels: const ['Reserve', 'Register'],
      selected: model.form == BitnamesForm.register ? 1 : 0,
      onChanged: (index) => model.openForm(index == 0 ? BitnamesForm.reserve : BitnamesForm.register),
    ),
  );

  Widget _state(TextEditingController name) => ModernSumRow('State', model.stateOf(name.text) ?? '—');

  Widget _reserve() => ModernPanel(
    title: 'Reserve',
    close: close,
    busy: model.reserveLoading,
    footer: ModernButton('Reserve', loading: model.reserveLoading, onPressed: () => model.reserveBitname(page)),
    children: [
      _tabs(),
      ModernField(
        controller: model.reserveNameController,
        label: 'Name',
        hint: 'Enter name to reserve',
        error: model.reserveError,
      ),
      _state(model.reserveNameController),
      const ModernNote(reserveSubtitle),
    ],
  );

  Widget _register(BuildContext context) => ModernPanel(
    title: 'Register',
    close: close,
    busy: model.registerLoading,
    menuItems: () => [
      SailMenuItem(
        onSelected: () => ModernPanelStack.of(context).push((_) => _HelpPanel(close: close)),
        child: SailText.primary13('Help'),
      ),
    ],
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.registerError case final error?) ModernFormError(error),
        ModernButton('Register', loading: model.registerLoading, onPressed: () => model.registerBitname(page)),
      ],
    ),
    children: [
      _tabs(),
      ModernField(controller: model.registerNameController, label: 'Name', hint: 'Enter name to register'),
      _state(model.registerNameController),
      const ModernGroupTitle('Where Your Record Lives'),
      ModernFields(
        children: [
          ModernField(
            controller: model.websiteController,
            label: 'Domain',
            hint: 'psztorc.com',
            error: model.readError,
            onSubmitted: (_) => model.readCommitmentFromServer(),
            trailing: model.readLoading
                ? const SizedBox.square(dimension: 24, child: LoadingIndicator())
                : ModernFieldButton(
                    icon: SailSVGAsset.search,
                    tooltip: 'Get IP Addresses',
                    onTap: model.readCommitmentFromServer,
                  ),
          ),
          ModernField(controller: model.ipv4Controller, label: 'IPv4 Address', hint: '203.0.113.7:6002'),
          ModernField(controller: model.ipv6Controller, label: 'IPv6 Address', hint: '[2606:4700:4700::1111]:6002'),
        ],
      ),
      const SizedBox(height: 4),
      ModernSumRow(
        'Commitment',
        model.commitmentData == null ? '—' : shortId(model.commitmentController.text),
        onTap: model.commitmentData == null
            ? null
            : () async => ModernPanelStack.of(context).push((_) => _CommitmentPanel(model: model, close: close)),
      ),
      const ModernGroupTitle('Messages'),
      ModernField(
        controller: model.paymailFeeController,
        label: 'Postage in ${activeTicker.subunit}',
        hint: 'Minimum you accept per message',
        keyboardType: TextInputType.number,
        error: model.postageError,
      ),
      const SizedBox(height: 4),
      ModernRow(
        icon: SailSVGAsset.shield,
        title: 'Private and Signed Messages',
        subtitle: 'Public key of this wallet',
        trailing: ModernAmount(model.useXpubkey ? 'On' : 'Off', '', chevron: true),
        onTap: () async => ModernPanelStack.of(context).push(
          (_) => PublishKeyPanel(
            title: 'Private and Signed Messages',
            icon: SailSVGAsset.shield,
            help: 'People can send you a message only you can read, and check that a message really comes from you.',
            value: model.useXpubkey,
            onChanged: model.setUseXpubkey,
            keyLabel: 'Public Key',
            pubkey: model.xpubkey,
            close: close,
          ),
        ),
      ),
    ],
  );
}

/// The record that the server gave, and its digest.
class _CommitmentPanel extends StatelessWidget {
  final BitnamesViewModel model;
  final Future<void> Function() close;

  const _CommitmentPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final commitment = model.commitmentController.text;
    return ModernPanel(
      title: 'Commitment',
      close: close,
      children: [
        ModernLabelled(
          label: 'Your Server Answered with the Following Commitment',
          child: ModernText(model.commitmentData ?? '—', maxLines: 100),
        ),
        const SizedBox(height: 12),
        ModernValueRow('Commitment', commitment, onTap: () => copyValue(context, 'Commitment', commitment)),
      ],
    );
  }
}

class _HelpPanel extends StatelessWidget {
  final Future<void> Function() close;

  const _HelpPanel({required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Help',
    close: close,
    children: [
      for (final (title, text) in const [
        ('Where Your Record Lives', 'Your server answers with your record. The chain holds the IP addresses.'),
        ('Domain', '$domainHelp $domainReadHelp'),
        ('IPv4 and IPv6 Address', addressHelp),
        ('Messages', 'What a stranger pays to reach you, and the keys they use.'),
        ('Postage', postageHelp),
      ]) ...[
        ModernGroupTitle(title),
        ModernText(text, size: 14, maxLines: 12),
      ],
    ],
  );
}

/// The hash that the chain keeps for [name].
String bitnameHash(String name) => blake3Hex(utf8.encode(name));
