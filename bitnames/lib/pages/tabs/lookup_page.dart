import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:bitnames/providers/address_book.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/utils/paymail.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class LookupTabPage extends StatefulWidget {
  const LookupTabPage({super.key});

  @override
  State<LookupTabPage> createState() => _LookupTabPageState();
}

class _LookupTabPageState extends State<LookupTabPage> {
  final provider = GetIt.I.get<BitnamesProvider>();
  final chain = GetIt.I.get<BitNamesChain>();
  final book = GetIt.I.get<AddressBook>();
  final search = TextEditingController();
  final paymailFocus = FocusNode();
  String? selected;
  int subtab = 0;

  @override
  void initState() {
    super.initState();
    for (final l in [provider, chain, book, search]) {
      l.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final l in [provider, chain, book]) {
      l.removeListener(_changed);
    }
    search.dispose();
    paymailFocus.dispose();
    super.dispose();
  }

  bool _matches(BitnameEntry e, String q, BitnameEntry? exact) =>
      q.isEmpty ||
      e == exact ||
      (e.plaintextName?.toLowerCase().contains(q) ?? false) ||
      e.hash.startsWith(q) ||
      e.details.seqId.contains(q) ||
      (book.contacts[e.hash]?.notes.toLowerCase().contains(q) ?? false);

  /// Names narrowed by the search, newest first; [onlyBook] keeps your contacts.
  List<BitnameEntry> rows({bool onlyBook = false}) {
    final q = search.text.trim().toLowerCase();
    final exact = provider.find(q);
    // Nobody has a pre-registered name yet, and there are thousands.
    bool listed(BitnameEntry e) => onlyBook ? book.contains(e.hash) : q.isNotEmpty || !e.details.preRegistered;
    final list = provider.entries.where((e) => listed(e) && _matches(e, q, exact)).toList();
    int height(BitnameEntry e) => chain.registrations[e.hash]?.height ?? 1 << 30;
    list.sort((a, b) => height(b).compareTo(height(a)));
    return list;
  }

  List<SailMenuEntity> _menu(String id) {
    final entry = provider.byHash(id);
    return [
      SailMenuItem(
        onSelected: () => setState(() => selected = id),
        child: SailText.primary12('Look up their away message'),
      ),
      SailMenuItem(
        onSelected: () {
          setState(() => selected = id);
          paymailFocus.requestFocus();
        },
        child: SailText.primary12('Send them PayMail'),
      ),
      if (book.contains(id))
        SailMenuItem(onSelected: () => book.remove(id), child: SailText.primary12('Remove from Address Book'))
      else if (entry != null)
        SailMenuItem(
          onSelected: () => book.add(id, entry.plaintextName ?? provider.label(id)),
          child: SailText.primary12('Add to Address Book'),
        ),
    ];
  }

  Widget _table(List<BitnameEntry> list, {required bool notes, required String empty}) => SailSkeletonizer(
    description: 'Loading names...',
    enabled: provider.isLoading,
    child: SailTable(
      getRowId: (i) => list[i].hash,
      selectedRowId: selected,
      onSelectedRow: (id) => setState(() => selected = id),
      headerBuilder: (_) => [
        if (!notes) const SailTableHeaderCell(name: 'Registered'),
        const SailTableHeaderCell(name: 'Name'),
        const SailTableHeaderCell(name: 'Phone'),
        if (notes) const SailTableHeaderCell(name: 'Notes'),
      ],
      rowBuilder: (context, row, _) {
        final e = list[row];
        final note = book.contacts[e.hash]?.notes.replaceAll('\n', ' ') ?? '';
        return [
          if (!notes) SailTableCell(value: shortDate(chain.registrations[e.hash]?.time)),
          SailTableCell(
            value: '${e.plaintextName ?? provider.label(e.hash)}${!notes && book.contains(e.hash) ? ' ★' : ''}',
            copyValue: e.hash,
          ),
          SailTableCell(value: e.details.seqId, monospace: true),
          if (notes) SailTableCell(value: note),
        ];
      },
      contextMenuItems: _menu,
      rowCount: list.length,
      emptyPlaceholder: empty,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final entry = (selected == null ? null : provider.byHash(selected!)) ?? provider.find(search.text);
    final searchBox = SizedBox(
      width: 260,
      child: SailTextField(hintText: 'alice, 1739-0029, or a hash', controller: search),
    );
    return QtPage(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: InlineTabBar(
              selectedIndex: subtab,
              onTabChanged: (i) => setState(() => subtab = i),
              tabs: [
                TabItem(
                  label: 'Everyone',
                  child: SailCard(
                    title: 'Everyone',
                    subtitle: 'Find anyone by name, hash or phone number (XXXX-XXXX). Right-click to add them to your Address Book.',
                    error: provider.error,
                    widgetHeaderEnd: searchBox,
                    child: _table(rows(), notes: false, empty: search.text.isEmpty ? 'No names yet' : 'Nobody matches'),
                  ),
                ),
                TabItem(
                  label: 'Address Book',
                  child: SailCard(
                    title: 'Address Book',
                    subtitle: 'Your shortlist, with your notes on who each person is.',
                    widgetHeaderEnd: searchBox,
                    child: _table(
                      rows(onlyBook: true),
                      notes: true,
                      empty: book.contacts.isEmpty
                          ? 'Right-click anyone in Everyone to add them here'
                          : 'Nobody matches',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SailStyleValues.padding12),
          SizedBox(
            width: 440,
            child: entry == null
                ? const SailCard(
                    title: 'Nobody selected',
                    subtitle: 'Pick a name to see who they are and send them PayMail.',
                    child: SizedBox.shrink(),
                  )
                : SingleChildScrollView(
                    child: SailColumn(
                      spacing: SailStyleValues.padding12,
                      children: [
                        _Profile(key: ValueKey('profile_${entry.hash}'), entry: entry),
                        _Notes(key: ValueKey('notes_${entry.hash}'), entry: entry),
                        _IntroduceYourself(key: ValueKey('paymail_${entry.hash}'), entry: entry, focus: paymailFocus),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Your notes on a contact, or a button to make one.
class _Notes extends StatefulWidget {
  final BitnameEntry entry;

  const _Notes({super.key, required this.entry});

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  final book = GetIt.I.get<AddressBook>();
  late final notes = TextEditingController(text: book.contacts[widget.entry.hash]?.notes ?? '');

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hash = widget.entry.hash;
    if (!book.contains(hash)) {
      return SailCard(
        title: 'Address Book',
        subtitle: 'Not on your shortlist.',
        child: SailButton(
          label: 'Add to Address Book',
          variant: ButtonVariant.outline,
          onPressed: () => book.add(hash, widget.entry.plaintextName ?? GetIt.I.get<BitnamesProvider>().label(hash)),
        ),
      );
    }
    return SailCard(
      title: 'Notes',
      subtitle: 'Who is this person? Only you see this.',
      widgetHeaderEnd: SailButton(
        label: 'Remove',
        variant: ButtonVariant.outline,
        small: true,
        onPressed: () => book.remove(hash),
      ),
      child: SailTextField(
        controller: notes,
        hintText: 'Met at the conference; runs a node in Austin...',
        minLines: 3,
        maxLines: 8,
        onChanged: (text) => book.setNotes(hash, text),
      ),
    );
  }
}

/// Who a name is: its phone number, key, fee, and the profile its server serves.
class _Profile extends StatefulWidget {
  final BitnameEntry entry;

  const _Profile({super.key, required this.entry});

  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  late final Future<ResolveCommitResult>? _profile = widget.entry.details.commitment == null
      ? null
      : GetIt.I.get<BitnamesRPC>().resolveCommit(widget.entry.hash);

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BitnamesProvider>();
    final registered = GetIt.I.get<BitNamesChain>().registrations[widget.entry.hash];
    final d = widget.entry.details;
    return SailCard(
      title: widget.entry.plaintextName ?? provider.label(widget.entry.hash),
      subtitle: d.preRegistered
          ? 'Set aside for its namesake. Nobody has it yet.'
          : registered == null
          ? 'Registered before the blocks read so far'
          : 'Registered ${shortDate(registered.time)} in block ${registered.height}',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.primary24(d.seqId, bold: true),
          SailDetailGroup(
            children: [
              SailStackedDetail(
                label: 'PayMail fee',
                value: d.paymailFeeSats == null ? 'Takes no PayMail' : '${d.paymailFeeSats} sats',
              ),
              if (d.states.isNotEmpty) SailStackedDetail(label: 'Status', value: d.states.join(', ')),
              SailStackedDetail(label: 'Public key', value: d.xpubkey ?? 'None'),
              if (d.heldBy ?? (d.payTo == null ? provider.owners[widget.entry.hash] : null) case final holder?)
                SailStackedDetail(label: 'Held by', value: holder),
              if (d.greeting case final greeting?) SailStackedDetail(label: 'Greeting', value: greeting),
              if (d.contacts case final contacts?) SailStackedDetail(label: 'Contacts', value: contacts),
              SailStackedDetail(label: 'Hash', value: widget.entry.hash),
            ],
          ),
          if (_profile != null)
            FutureBuilder<ResolveCommitResult>(
              future: _profile,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return SailText.secondary12('Asking their server for their profile...');
                }
                if (snap.hasError || snap.data == null) {
                  return SailText.secondary12('Their server did not answer.');
                }
                return _ProfileFields(result: snap.data!);
              },
            )
          else if (GetIt.I.get<BitnamesRPC>().hasCommitments)
            SailText.secondary12('No profile: this name commits to no data.'),
        ],
      ),
    );
  }
}

class _ProfileFields extends StatelessWidget {
  final ResolveCommitResult result;

  const _ProfileFields({required this.result});

  static const _known = {'welcome': 'Away message', 'telegram': 'Telegram', 'nostr': 'Nostr'};

  @override
  Widget build(BuildContext context) {
    Map<String, dynamic> fields = {};
    try {
      final decoded = jsonDecode(result.dataJson);
      if (decoded is Map<String, dynamic>) fields = decoded;
    } catch (_) {}
    final rest = fields.keys.where((k) => !_known.containsKey(k.toLowerCase())).toList();
    return SailDetailGroup(
      children: [
        for (final e in _known.entries)
          SailStackedDetail(
            label: e.value,
            value: fields.entries
                .firstWhere((f) => f.key.toLowerCase() == e.key, orElse: () => const MapEntry('', '-'))
                .value
                .toString(),
          ),
        for (final k in rest) SailStackedDetail(label: k, value: fields[k].toString()),
        if (fields.isEmpty) SailStackedDetail(label: 'Profile', value: result.dataJson),
        SailStackedDetail(
          label: 'Checked',
          value: result.matches ? 'Matches the commitment on the chain' : 'Does NOT match the commitment on the chain',
        ),
      ],
    );
  }
}

/// A box to pay a name its PayMail fee with a note.
class _IntroduceYourself extends StatefulWidget {
  final BitnameEntry entry;
  final FocusNode focus;

  const _IntroduceYourself({super.key, required this.entry, required this.focus});

  @override
  State<_IntroduceYourself> createState() => _IntroduceYourselfState();
}

class _IntroduceYourselfState extends State<_IntroduceYourself> {
  final text = TextEditingController();
  String? from;
  String? error;
  String? sent;
  bool sending = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final provider = GetIt.I.get<BitnamesProvider>();
    final name = widget.entry.plaintextName;
    if (name == null) {
      setState(() => error = 'Search this name by its plaintext first, so the message can name it.');
      return;
    }
    setState(() {
      sending = true;
      error = null;
      sent = null;
    });
    try {
      final txid = await sendPaymail(
        rpc: GetIt.I.get<BitnamesRPC>(),
        recipient: widget.entry,
        recipientName: name,
        text: text.text,
        from: provider.signingKeys.where((k) => k.name == from).firstOrNull,
      );
      text.clear();
      setState(() => sent = 'Sent $txid. It arrives in the next block.');
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mine = GetIt.I.get<BitnamesProvider>().signingKeys;
    final fee = widget.entry.details.paymailFeeSats;
    return SailCard(
      title: 'PayMail: Introduce Yourself!',
      subtitle: fee == null
          ? 'This name takes no PayMail.'
          : 'Costs $fee sats to them, plus $paymailNetworkFeeSats sats of network fee.',
      error: error,
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailDropdownButton<String?>(
            value: from,
            hint: 'From: nobody (unsigned)',
            items: [
              const SailDropdownItem<String?>(value: null, label: 'From: nobody (unsigned)'),
              for (final k in mine) SailDropdownItem<String?>(value: k.name, label: 'From: ${k.name}'),
            ],
            onChanged: (v) => setState(() => from = v),
          ),
          SailTextField(
            controller: text,
            focusNode: widget.focus,
            hintText: 'Hi! I found you on BitNames...',
            minLines: 4,
            maxLines: 8,
          ),
          if (sent != null) SailText.secondary12(sent!),
          SailButton(
            label: 'Send PayMail',
            loading: sending,
            disabled: fee == null,
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}
