import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/widgets/modern_bitnames.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/commitment_validation.dart';
import 'package:sidechain_core/utils/data_server_address.dart';

@RoutePage()
class MyNamesTabPage extends StatelessWidget {
  const MyNamesTabPage({super.key});

  @override
  Widget build(BuildContext context) {
    return QtPage(
      child: ViewModelBuilder<BitnamesViewModel>.reactive(
        viewModelBuilder: () => BitnamesViewModel(),
        builder: (context, model, child) {
          if (!context.sailTheme.isClassic) {
            return ModernBitnames(model: model);
          }
          if (SailStyleValues.phoneLayout(context)) {
            return _PhoneLayout(model: model);
          }
          final details = model.detailsEntry;
          final panel = switch (model.panel) {
            BitnamesPanel.form => _FormPanel(model: model),
            BitnamesPanel.details when details != null => BitnameDetailsPanel(
              entry: details,
              onClose: () async => model.closePanel(),
            ),
            _ => null,
          };
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _YourBitnamesCard(model: model)),
                    const SizedBox(height: SailStyleValues.padding12),
                    _WalletCard(model: model),
                  ],
                ),
              ),
              if (panel != null) ...[const SizedBox(width: SailStyleValues.padding12), panel],
            ],
          );
        },
      ),
    );
  }
}

/// A phone stacks the tables and both forms, and shows the details in a dialog.
class _PhoneLayout extends StatelessWidget {
  final BitnamesViewModel model;

  const _PhoneLayout({required this.model});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          SizedBox(height: 320, child: _YourBitnamesCard(model: model)),
          SailCard(
            title: 'Reserve',
            subtitle: reserveSubtitle,
            child: _ReserveForm(model: model),
          ),
          SailCard(
            title: 'Register',
            subtitle: _registerSubtitle,
            child: _RegisterForm(model: model),
          ),
          _WalletCard(model: model),
        ],
      ),
    );
  }
}

/// What a reservation does.
const reserveSubtitle = 'Reserve a BitName without an IPv4/v6 address. Can be registered later, but only by you.';
const _registerSubtitle = 'Register a reserved BitName';

/// The help texts of the Register form.
const domainHelp =
    'Your server answers the JSON-RPC method bitname_commit with your '
    'email, your keys, anything you publish. The chain holds only a hash '
    'of that record.';
const domainReadHelp =
    'Reads the addresses behind the domain, and fills them in below. '
    'The chain never holds the domain.';
const addressHelp =
    'The chain holds the IPv4 and IPv6 addresses above. You can update '
    'them at any time after registering.';
const postageHelp =
    'The smallest payment you accept with a message. Somebody sends you a '
    'coin with a memo, and your wallet hides a message that pays less. '
    'Nobody pays this to a miner.';

class _YourBitnamesCard extends StatelessWidget {
  final BitnamesViewModel model;

  const _YourBitnamesCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    return SailCard(
      title: 'My Names',
      subtitle: 'The names this wallet holds. Select one to see its details.',
      error: model.loadError,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 220,
            child: SailTextField(hintText: 'Search bitnames...', controller: model.mySearchController),
          ),
          if (model.loadError != null) SailButton(label: 'Retry', onPressed: model.provider.fetch),
          if (!phone)
            SailButton(
              label: 'Register New BitName',
              variant: ButtonVariant.outline,
              onPressed: () async => model.openForm(BitnamesForm.register),
            ),
        ],
      ),
      child: _BitnamesTable(model: model, entries: model.myEntries),
    );
  }
}

/// The coins that pay for names and PayMail, and where to receive more.
class _WalletCard extends StatefulWidget {
  final BitnamesViewModel model;

  const _WalletCard({required this.model});

  @override
  State<_WalletCard> createState() => _WalletCardState();
}

class _WalletCardState extends State<_WalletCard> {
  String? address;
  String? error;

  Future<void> _newAddress() async {
    try {
      final next = await widget.model.bitnamesRPC.getNewAddress();
      setState(() {
        address = next;
        error = null;
      });
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.model.provider;
    final reservations = provider.reservations;
    return SailCard(
      title: 'Wallet',
      subtitle: 'Coins pay for names and PayMail. Your names live in this wallet\'s seed.',
      error: error,
      widgetHeaderEnd: SailButton(label: 'Receive coins', variant: ButtonVariant.outline, onPressed: _newAddress),
      child: SailDetailGroup(
        children: [
          SailStackedDetail(label: 'Balance', value: formatBitcoin(satoshiToBTC(provider.balanceSats))),
          SailStackedDetail(
            label: 'Reservations',
            value: reservations == 0
                ? 'None waiting'
                : '$reservations waiting to be registered: use Register with the same name',
          ),
          if (address != null) SailStackedDetail(label: 'Receive at', value: address!),
        ],
      ),
    );
  }
}

class _BitnamesTable extends StatelessWidget {
  final BitnamesViewModel model;
  final List<BitnameEntry> entries;

  const _BitnamesTable({required this.model, required this.entries});

  @override
  Widget build(BuildContext context) {
    return SailSkeletonizer(
      description: 'Loading bitnames...',
      enabled: model.isLoading,
      child: SailTable(
        getRowId: (index) => entries[index].hash,
        selectedRowId: model.panel == BitnamesPanel.details ? model.detailsEntry?.hash : null,
        onSelectedRow: (rowId) {
          final entry = entries.firstWhereOrNull((e) => e.hash == rowId);
          if (entry != null) {
            model.showDetails(context, entry);
          }
        },
        headerBuilder: (context) => [
          SailTableHeaderCell(name: 'Plaintext Name'),
          SailTableHeaderCell(name: 'Hash'),
          SailTableHeaderCell(name: 'Sequence ID'),
          SailTableHeaderCell(name: model.hasCommitments ? 'Commitment' : 'Status'),
          SailTableHeaderCell(name: 'Public Key'),
          SailTableHeaderCell(name: 'Paymail Fee', alignment: Alignment.centerRight),
        ],
        rowBuilder: (context, row, selected) {
          final entry = entries[row];
          return [
            SailTableCell(value: entry.plaintextName ?? '<unknown>'),
            SailTableCell(value: '${entry.hash.substring(0, 10)}..', copyValue: entry.hash),
            SailTableCell(value: entry.details.seqId),
            model.hasCommitments
                ? _shortCell(entry.details.commitment, 21)
                : SailTableCell(value: entry.details.states.join(', ')),
            _shortCell(entry.details.xpubkey, 16),
            SailTableCell(
              value: entry.details.paymailFeeSats?.toString() ?? '-',
              alignment: Alignment.centerRight,
            ),
          ];
        },
        contextMenuItems: (rowId) {
          final entry = entries.firstWhereOrNull((e) => e.hash == rowId);
          if (entry == null) return [];
          return [
            SailMenuItem(
              onSelected: () async => model.showDetails(context, entry),
              child: SailText.primary12('Show Details'),
            ),
          ];
        },
        rowCount: entries.length,
      ),
    );
  }
}

/// A long key or digest as its first [length] characters; a copy takes the full value.
SailTableCell _shortCell(String? value, int length) {
  if (value == null) {
    return const SailTableCell(value: '-');
  }
  return SailTableCell(value: value.length <= length ? value : '${value.substring(0, length)}...', copyValue: value);
}

/// The side panel with the Reserve and the Register forms.
class _FormPanel extends StatelessWidget {
  final BitnamesViewModel model;

  const _FormPanel({required this.model});

  @override
  Widget build(BuildContext context) {
    final register = model.form == BitnamesForm.register;
    return SailSidePanel(
      title: register ? 'Register' : 'Reserve',
      onClose: () async => model.closePanel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SailSegments(
              labels: const ['Reserve', 'Register'],
              activeIndex: register ? 1 : 0,
              onSelect: (index) => model.openForm(index == 0 ? BitnamesForm.reserve : BitnamesForm.register),
            ),
          ),
          const SizedBox(height: SailStyleValues.padding12),
          SailText.secondary12(register ? _registerSubtitle : reserveSubtitle),
          const SizedBox(height: SailStyleValues.padding12),
          if (register) _RegisterForm(model: model) else _ReserveForm(model: model),
        ],
      ),
    );
  }
}

class _ReserveForm extends StatelessWidget {
  final BitnamesViewModel model;

  const _ReserveForm({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailTextField(
          label: 'Plaintext Name',
          hintText: 'Enter name to reserve',
          controller: model.reserveNameController,
          enabled: !model.reserveLoading,
          errorText: model.reserveError,
        ),
        SailButton(label: 'Reserve', onPressed: () => model.reserveBitname(context), loading: model.reserveLoading),
      ],
    );
  }
}

class _RegisterForm extends StatelessWidget {
  final BitnamesViewModel model;

  const _RegisterForm({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailTextField(label: 'Name', hintText: 'Enter name to register', controller: model.registerNameController),
        if (model.hasCommitments) ...[
          const _FormHeading(
            title: 'Where Your Record Lives',
            subtitle: 'Your server answers with your record. The chain holds the addresses below.',
          ),
          const _LabelWithHelp(label: 'Quick Lookup with Domain', message: domainHelp),
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              Expanded(
                child: SailTextField(
                  hintText: 'psztorc.com',
                  controller: model.websiteController,
                  loading: LoadingDetails(enabled: model.readLoading, description: 'Reading your server...'),
                  onSubmitted: (_) {
                    model.readCommitmentFromServer();
                  },
                ),
              ),
              SailButton(
                label: 'Get IP Addresses',
                variant: ButtonVariant.outline,
                loading: model.readLoading,
                onPressed: () => model.readCommitmentFromServer(),
              ),
            ],
          ),
          SailText.secondary12(domainReadHelp),
        ] else ...[
          const _FormHeading(title: 'About You', subtitle: 'Everyone can read these. All of them are optional.'),
          SailTextField(
            label: 'Greeting',
            hintText: 'Hi, I run a node in Austin',
            controller: model.greetingController,
          ),
          SailTextField(label: 'Contacts', hintText: 'me@example.com', controller: model.contactsController),
        ],
        SailRow(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SailTextField(
                label: 'IPv4 Address',
                hintText: '203.0.113.7:6002',
                controller: model.ipv4Controller,
              ),
            ),
            Expanded(
              child: SailTextField(
                label: 'IPv6 Address',
                hintText: '[2606:4700:4700::1111]:6002',
                controller: model.ipv6Controller,
              ),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailSVG.fromAsset(SailSVGAsset.info, color: theme.colors.info, width: 14),
            const SizedBox(width: SailStyleValues.padding08),
            Expanded(child: SailText.secondary12(addressHelp)),
          ],
        ),
        if (model.readError != null) SailText.primary13(model.readError!, color: theme.colors.error),
        if (model.commitmentData != null) ...[
          SailText.primary13('Your Server Answered with the Following Commitment', bold: true),
          SailTextField(
            hintText: '',
            controller: TextEditingController(text: model.commitmentData),
            readOnly: true,
            maxLines: 4,
            monospace: true,
          ),
          SailTextField(
            label: 'Commitment',
            hintText: '',
            controller: model.commitmentController,
            readOnly: true,
            monospace: true,
          ),
        ],
        const _FormHeading(title: 'Messages', subtitle: 'What a stranger pays to reach you, and the keys they use.'),
        const _LabelWithHelp(label: 'Message Postage in sats', message: postageHelp),
        SailTextField(
          hintText: 'Minimum you accept per message',
          controller: model.paymailFeeController,
          errorText: model.postageError,
        ),
        if (model.hasCommitments)
          _CheckboxWithHelp(
            label: 'Private and signed',
            message: 'People can send you a message only you can read, and check that a message really comes from you.',
            value: model.useXpubkey,
            onChanged: model.setUseXpubkey,
          ),
        if (model.useXpubkey && model.xpubkey != null)
          SailTextField(
            label: 'Public Key',
            controller: TextEditingController(text: model.xpubkey),
            hintText: 'Public Key',
            readOnly: true,
          ),
        if (model.registerError != null) SailText.primary13(model.registerError!, color: theme.colors.error),
        SailButton(label: 'Register', onPressed: () => model.registerBitname(context), loading: model.registerLoading),
      ],
    );
  }
}

class _FormHeading extends StatelessWidget {
  final String title;
  final String subtitle;

  const _FormHeading({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SailStyleValues.padding04),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [SailText.primary13(title, bold: true), const SizedBox(height: 2), SailText.secondary12(subtitle)],
      ),
    );
  }
}

class _CheckboxWithHelp extends StatelessWidget {
  final String label;
  final String message;
  final bool value;
  final void Function(bool value) onChanged;

  const _CheckboxWithHelp({required this.label, required this.message, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SailRow(
      spacing: SailStyleValues.padding04,
      children: [
        SailCheckbox(label: label, value: value, onChanged: onChanged),
        SailTooltip(
          message: message,
          child: SailSVG.fromAsset(
            SailSVGAsset.circleHelp,
            color: SailTheme.of(context).colors.textSecondary,
            width: 12,
          ),
        ),
      ],
    );
  }
}

/// The 380 px panel with every field of one bitname, and the data its address serves.
class BitnameDetailsPanel extends StatelessWidget {
  final BitnameEntry entry;
  final Future<void> Function() onClose;

  const BitnameDetailsPanel({super.key, required this.entry, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return SailSidePanel(
      key: ValueKey('bitname_details_${entry.hash}'),
      title: 'BitName Details',
      onClose: onClose,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailText.secondary12(entry.hash, monospace: true),
          const SizedBox(height: SailStyleValues.padding12),
          SailDetailGroup(children: _detailLines(entry)),
          if (entry.details.commitment != null) ...[
            const SizedBox(height: SailStyleValues.padding16),
            ResolvedCommitment(key: ValueKey('resolved_${entry.hash}'), bitname: entry.hash),
          ],
        ],
      ),
    );
  }
}

List<Widget> _detailLines(BitnameEntry entry) => [
  for (final (label, value) in bitnameFields(entry)) SailStackedDetail(label: label, value: value),
];

/// The label and the value of each field that [entry] has. [grouped] puts spaces between the thousands of a number.
List<(String, String)> bitnameFields(BitnameEntry entry, {bool grouped = false}) => [
  ('Hash', entry.hash),
  ('Sequence ID', entry.details.seqId),
  if (entry.details.states.isNotEmpty) ('Status', entry.details.states.join(', ')),
  if (entry.details.heldBy case final value?) ('Held By', value),
  if (entry.details.greeting case final value?) ('Greeting', value),
  if (entry.details.contacts case final value?) ('Contacts', value),
  if (entry.details.commitment case final value?) ('Commitment', value),
  if (entry.details.socketAddrV4 case final value?) ('Socket Address (IPv4)', value),
  if (entry.details.socketAddrV6 case final value?) ('Socket Address (IPv6)', value),
  if (entry.details.socketAddrHost case final value?) ('Host', value),
  if (entry.details.xpubkey case final value?) ('Public Key', value),
  if (entry.details.paymailFeeSats case final value?)
    ('Paymail Fee (sats)', grouped ? formatWithThousandSpacers(value) : '$value'),
];

Future<void> showBitnameDetails(BuildContext context, BitnameEntry entry) async {
  await Future.microtask(() async {
    if (!context.mounted) return;
    return showThemedDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return PopScope(
          canPop: true,
          child: SailModal(
            constraints: const BoxConstraints(maxWidth: 800),
            child: SailCard(
              title: 'BitName Details',
              subtitle: entry.hash,
              withCloseButton: true,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SailDetailGroup(children: _detailLines(entry)),
                    if (entry.details.commitment != null) ...[
                      const SizedBox(height: SailStyleValues.padding16),
                      ResolvedCommitment(bitname: entry.hash),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  });
  return;
}

class _LabelWithHelp extends StatelessWidget {
  final String label;
  final String message;

  const _LabelWithHelp({required this.label, required this.message});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SailText.primary13(label, bold: true),
        const SizedBox(width: SailStyleValues.padding04),
        SailTooltip(
          message: message,
          child: SailSVG.fromAsset(
            SailSVGAsset.circleHelp,
            color: SailTheme.of(context).colors.textSecondary,
            width: 12,
          ),
        ),
      ],
    );
  }
}

/// The data that the address of a BitName serves, checked against the commitment on the chain.
class ResolvedCommitment extends StatefulWidget {
  final String bitname;

  const ResolvedCommitment({super.key, required this.bitname});

  @override
  State<ResolvedCommitment> createState() => _ResolvedCommitmentState();
}

class _ResolvedCommitmentState extends State<ResolvedCommitment> {
  late final Future<ResolveCommitResult> _result = GetIt.I.get<BitnamesRPC>().resolveCommit(widget.bitname);

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return FutureBuilder<ResolveCommitResult>(
      future: _result,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }

        if (snapshot.hasError) {
          return _CheckLine(ok: false, text: 'Could not read the data: ${snapshot.error}');
        }

        final result = snapshot.data!;
        if (!theme.isClassic) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              const ModernGroupTitle('Data from Address'),
              ModernText(result.dataJson, size: 14, maxLines: 100),
              _CheckLine(ok: result.matches, text: _matchText(result)),
            ],
          );
        }
        return SailColumn(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailText.primary13('Data from Address', bold: true),
            Container(
              padding: const EdgeInsets.all(SailStyleValues.padding12),
              decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
              child: SailText.primary12(result.dataJson, monospace: true, overflow: TextOverflow.visible),
            ),
            _CheckLine(ok: result.matches, text: _matchText(result)),
          ],
        );
      },
    );
  }
}

String _matchText(ResolveCommitResult result) => result.matches
    ? 'This data hashes to the commitment on the chain.'
    : 'This data does not match the commitment on the chain.';

class _CheckLine extends StatelessWidget {
  final bool ok;
  final String text;

  const _CheckLine({required this.ok, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final color = ok ? theme.colors.success : theme.colors.error;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailSVG.fromAsset(ok ? SailSVGAsset.check : SailSVGAsset.x, color: color, width: 14),
        const SizedBox(width: SailStyleValues.padding08),
        Expanded(
          child: theme.isClassic
              ? SailText.primary12(text, color: color, overflow: TextOverflow.visible)
              : ModernText(text, size: 14, color: color, maxLines: 10),
        ),
      ],
    );
  }
}

/// What the side panel of the BitNames tab shows.
enum BitnamesPanel { form, details, closed }

/// The form in the side panel.
enum BitnamesForm { reserve, register }

class BitnamesViewModel extends BaseViewModel {
  final NotificationProvider notificationProvider = GetIt.I.get<NotificationProvider>();
  final BitnamesProvider provider = GetIt.I.get<BitnamesProvider>();
  final BitnamesRPC bitnamesRPC = GetIt.I.get<BitnamesRPC>();

  String? reserveError;
  bool reserveLoading = false;

  final TextEditingController searchController = TextEditingController();
  final TextEditingController mySearchController = TextEditingController();
  final TextEditingController reserveNameController = TextEditingController();
  final TextEditingController registerNameController = TextEditingController();
  final TextEditingController commitmentController = TextEditingController();
  final TextEditingController ipv4Controller = TextEditingController();
  final TextEditingController ipv6Controller = TextEditingController();
  final TextEditingController paymailFeeController = TextEditingController();

  // Keys
  String? xpubkey;

  // Register state
  bool registerLoading = false;
  String? registerError;
  String? postageError;

  BitnamesPanel panel = BitnamesPanel.form;
  BitnamesForm form = BitnamesForm.register;
  BitnameEntry? detailsEntry;

  // New state variables
  bool useXpubkey = false;

  // The JSON the address served, and the state of that read
  String? commitmentData;
  bool readLoading = false;
  String? readError;

  // The address the digest describes. A later edit makes the digest stale.
  String? commitmentAddress;

  // The address fields as the read left them. The chain holds these, and the
  // domain does not, so an edit to either one makes the digest stale.
  String? commitmentFields;

  // A bare domain gets the sidechain RPC port, which is 6000 + sidechain 2.
  static const int defaultDataPort = 6002;

  final TextEditingController websiteController = TextEditingController();
  final TextEditingController greetingController = TextEditingController();
  final TextEditingController contactsController = TextEditingController();

  bool get hasCommitments => bitnamesRPC.hasCommitments;

  BitnamesViewModel() {
    searchController.addListener(notifyListeners);
    mySearchController.addListener(notifyListeners);
    paymailFeeController.addListener(() {
      if (postageError == null) return;
      postageError = null;
      notifyListeners();
    });
    provider.addListener(notifyListeners);
    // The fetch notifies, which a build does not allow.
    scheduleMicrotask(provider.fetch);
    reserveNameController.addListener(() {
      reserveError = null;
      notifyListeners();
    });
    websiteController.addListener(dropStaleCommitment);
    ipv4Controller.addListener(dropStaleCommitment);
    ipv6Controller.addListener(dropStaleCommitment);

    generateKeysWithRetry();
  }

  Future<void> generateKeysWithRetry() async {
    if (!hasCommitments) return;
    xpubkey = null;

    while (xpubkey == null) {
      try {
        xpubkey = await bitnamesRPC.getNewXpubkey();
        notifyListeners();
      } catch (e) {
        // If there's an error, wait a bit before retrying
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  List<BitnameEntry> get entries => _search(provider.entries, searchController.text);

  List<BitnameEntry> _search(List<BitnameEntry> list, String text) {
    final query = text.trim();
    if (query.isEmpty) {
      return list;
    }
    final searchText = query.toLowerCase();
    final searchHash = provider.hashOf(query);

    return list.where((entry) {
      if (entry.hash.toLowerCase() == searchHash) {
        if (entry.plaintextName == null) {
          unawaited(provider.saveHashNameMapping(query));
        }
        return true;
      }
      if (entry.plaintextName?.toLowerCase().contains(searchText) ?? false) {
        return true;
      }

      // Search in hash
      if (entry.hash.toLowerCase().contains(searchText)) {
        return true;
      }
      // Search in sequence ID
      if (entry.details.seqId.toLowerCase().contains(searchText)) {
        return true;
      }
      // Search in public key
      if (entry.details.xpubkey?.toLowerCase().contains(searchText) ?? false) {
        return true;
      }
      // Search in paymail fee
      if (entry.details.paymailFeeSats?.toString().contains(searchText) ?? false) {
        return true;
      }
      return false;
    }).toList();
  }

  List<BitnameEntry> get myEntries => ownedEntries(mySearchController.text);

  /// The BitNames of the wallet that match [query].
  List<BitnameEntry> ownedEntries(String query) =>
      _search(provider.entries.where((entry) => provider.ownedHashes.contains(entry.hash)).toList(), query);

  /// Tells if the chain has [name]. Null while there is no name or no list.
  String? stateOf(String name) {
    if (name.trim().isEmpty || !provider.initialized) {
      return null;
    }
    final entry = provider.byHash(provider.hashOf(name.trim()));
    if (entry == null) return 'Not registered';
    return entry.details.preRegistered ? 'Pre-Registered' : 'Registered';
  }

  void setUseXpubkey(bool value) {
    useXpubkey = value;
    notifyListeners();
  }

  /// Opens [form] in the side panel.
  void openForm(BitnamesForm next) {
    panel = BitnamesPanel.form;
    form = next;
    notifyListeners();
  }

  void closePanel() {
    panel = BitnamesPanel.closed;
    detailsEntry = null;
    notifyListeners();
  }

  /// Shows [entry] in the side panel, or in a dialog on a phone.
  Future<void> showDetails(BuildContext context, BitnameEntry entry) async {
    if (SailStyleValues.phoneLayout(context)) {
      await showBitnameDetails(context, entry);
      return;
    }
    panel = BitnamesPanel.details;
    detailsEntry = entry;
    notifyListeners();
  }

  bool get isLoading => provider.isLoading;
  String? get loadError => provider.error;

  Future<void> reserveBitname(BuildContext context) async {
    final name = reserveNameController.text.trim();
    if (name.isEmpty) {
      reserveError = 'Name cannot be empty';
      notifyListeners();
      return;
    }
    reserveLoading = true;
    reserveError = null;
    notifyListeners();
    try {
      final txid = await bitnamesRPC.reserveBitName(name);
      await provider.saveHashNameMapping(name);
      reserveLoading = false;
      notifyListeners();
      if (context.mounted) {
        notificationProvider.add(
          title: 'Success',
          content: 'Bitname "$name" reserved successfully in $txid!',
          dialogType: DialogType.success,
        );
      }
      await provider.fetch();
      reserveNameController.clear();
    } catch (e) {
      reserveError = e.toString();
      reserveLoading = false;
      notifyListeners();
    }
  }

  Future<void> registerBitname(BuildContext context) async {
    // A slow read leaves the button live, and a second press sends a second
    // registration transaction.
    if (registerLoading) {
      return;
    }
    registerLoading = true;
    registerError = null;
    postageError = null;
    notifyListeners();
    try {
      await _registerBitname(context);
    } finally {
      registerLoading = false;
      notifyListeners();
    }
    // generateKeysWithRetry never gives up, so it runs after the button frees.
    // The checkbox stays off until it answers, so no stale key reaches a form.
    if (registerError == null && postageError == null) {
      useXpubkey = false;
      notifyListeners();
      await generateKeysWithRetry();
    }
  }

  Future<void> _registerBitname(BuildContext context) async {
    final name = registerNameController.text.trim();
    if (name.isEmpty) {
      registerError = 'Name cannot be empty';
      notifyListeners();
      return;
    }

    final address = dataAddress();
    if (hasCommitments && address.isNotEmpty && commitmentAddress != address) {
      await readCommitmentFromServer();
      if (readError != null) {
        registerError = readError;
        notifyListeners();
        return;
      }
      if (commitmentAddress != address || commitmentFields != addressFields()) {
        registerError = 'The address changed while the read ran. Press Register again.';
        notifyListeners();
        return;
      }
    }

    final commitment = commitmentController.text.trim().isEmpty ? null : commitmentController.text.trim();
    final ipv4 = ipv4Controller.text.trim().isEmpty ? null : ipv4Controller.text.trim();
    final ipv6 = ipv6Controller.text.trim().isEmpty ? null : ipv6Controller.text.trim();

    final commitmentError = hasCommitments
        ? validateCommitment(commitment: commitment, website: null, ipv4: ipv4, ipv6: ipv6)
        : null;
    if (commitmentError != null) {
      registerError = commitmentError;
      notifyListeners();
      return;
    }

    final paymailFeeText = paymailFeeController.text.trim();
    int? paymailFeeSats;
    if (paymailFeeText.isNotEmpty) {
      paymailFeeSats = int.tryParse(paymailFeeText);
      if (paymailFeeSats == null || paymailFeeSats < 0) {
        postageError = 'Paymail fee must be a whole number of sats, and zero or more';
        notifyListeners();
        return;
      }
    }

    try {
      final txid = await bitnamesRPC.registerBitName(
        name,
        BitNameData(
          commitment: commitment,
          xpubkey: useXpubkey ? xpubkey : null,
          paymailFeeSats: paymailFeeSats,
          socketAddrV4: ipv4,
          socketAddrV6: ipv6,
          greeting: _text(greetingController),
          contacts: _text(contactsController),
        ),
      );
      await provider.saveHashNameMapping(name);
      if (context.mounted) {
        notificationProvider.add(
          title: 'Success',
          content: 'Bitname "$name" registered successfully in $txid!',
          dialogType: DialogType.success,
        );
      }
      await provider.fetch();
      registerNameController.clear();
      websiteController.clear();
      commitmentController.clear();
      ipv4Controller.clear();
      ipv6Controller.clear();
      paymailFeeController.clear();
      greetingController.clear();
      contactsController.clear();
      useXpubkey = false;
      commitmentData = null;
      readError = null;
    } catch (e) {
      registerError = e.toString();
    }
  }

  static String? _text(TextEditingController controller) => switch (controller.text.trim()) {
    '' => null,
    final text => text,
  };

  /// The fields the chain holds, as one value. A digest describes these.
  String addressFields() => '${ipv4Controller.text.trim()}|${ipv6Controller.text.trim()}';

  /// A digest describes one address. An edit makes it describe nothing.
  void dropStaleCommitment() {
    if (commitmentAddress == null) {
      return;
    }

    if (dataAddress() == commitmentAddress && addressFields() == commitmentFields) {
      return;
    }

    commitmentAddress = null;
    commitmentFields = null;
    commitmentData = null;
    commitmentController.clear();
    notifyListeners();
  }

  /// The address the lookup reads from. The domain wins, because the button
  /// looks a domain up. A typed address serves when no domain is set.
  String dataAddress() {
    final domain = hostWithPort(websiteController.text, defaultDataPort);
    if (domain != null) {
      return domain;
    }
    return dataServerAddress(
      website: '',
      ipv4: ipv4Controller.text,
      ipv6: ipv6Controller.text,
      defaultPort: defaultDataPort,
    );
  }

  Future<void> readCommitmentFromServer() async {
    final address = dataAddress();
    // A lookup owns the address fields only when it starts from a domain. A
    // typed address is the user's own, so the read leaves it alone.
    final fromDomain = hostWithPort(websiteController.text, defaultDataPort) != null;

    if (address.isEmpty) {
      readError = 'Set a website or an address first';
      notifyListeners();
      return;
    }

    readLoading = true;
    readError = null;
    notifyListeners();

    try {
      final result = await bitnamesRPC.readCommitment(address);
      // An edit during the read leaves the digest describing an address the
      // fields no longer hold.
      if (dataAddress() != address) {
        return;
      }
      // The chain holds a socket address, so the lookup writes what it reached
      // into the fields the user sends. A family the lookup did not reach must
      // not keep the address of a server the user left behind. Both writes run
      // before the digest, because each one drops a stale digest.
      if (fromDomain) {
        ipv4Controller.text = result.socketAddrV4;
        ipv6Controller.text = result.socketAddrV6;
      }
      commitmentData = result.dataJson;
      commitmentAddress = address;
      commitmentFields = addressFields();
      commitmentController.text = result.commitment;
    } catch (e) {
      if (dataAddress() != address) {
        return;
      }
      commitmentAddress = null;
      commitmentFields = null;
      commitmentData = null;
      commitmentController.clear();
      readError = e.toString();
    } finally {
      readLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    mySearchController.dispose();
    reserveNameController.dispose();
    registerNameController.dispose();
    websiteController.dispose();
    greetingController.dispose();
    contactsController.dispose();
    commitmentController.dispose();
    ipv4Controller.dispose();
    ipv6Controller.dispose();
    paymailFeeController.dispose();
    provider.removeListener(notifyListeners);
    super.dispose();
  }
}
