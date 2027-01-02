import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitnames/providers/address_book.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/utils/bitnames_letter.dart';
import 'package:bitnames/utils/paymail.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

enum DecodeMode { encode, decode }

/// Plaintext on the left, ciphertext on the right; whichever you type converts to the other.
@RoutePage()
class ClipboardTabPage extends StatefulWidget {
  const ClipboardTabPage({super.key});

  @override
  State<ClipboardTabPage> createState() => _ClipboardTabPageState();
}

class _ClipboardTabPageState extends State<ClipboardTabPage> {
  final provider = GetIt.I.get<BitnamesProvider>();
  final rpc = GetIt.I.get<BitnamesRPC>();
  final plaintext = TextEditingController();
  final ciphertext = TextEditingController();
  final password = TextEditingController();
  final addRecipient = TextEditingController();

  DecodeMode mode = DecodeMode.encode;
  String? from;
  bool sign = false;
  bool usePassword = false;
  final List<String> recipients = [];

  String? error;
  String? status;
  int _run = 0;

  /// The editable box's text at the last conversion; a cursor move changes nothing.
  String? _lastInput;

  @override
  void initState() {
    super.initState();
    provider.addListener(_refresh);
    plaintext.addListener(() => mode == DecodeMode.encode ? _typed(plaintext.text) : null);
    ciphertext.addListener(() => mode == DecodeMode.decode ? _typed(ciphertext.text) : null);
    password.addListener(_schedule);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    provider.removeListener(_refresh);
    for (final c in [plaintext, ciphertext, password, addRecipient]) {
      c.dispose();
    }
    super.dispose();
  }

  void _typed(String text) {
    if (text == _lastInput) return;
    _lastInput = text;
    _schedule();
  }

  /// Converts the editable box into the other; a newer conversion discards this one.
  void _schedule() => unawaited(_convert());

  Future<void> _convert() async {
    final run = ++_run;
    final encode = mode == DecodeMode.encode;
    final output = encode ? ciphertext : plaintext;
    String out;
    try {
      out = encode ? await _encode() : await _decode();
    } catch (e) {
      if (run != _run) return;
      status = null;
      out = '[ERROR] ${e.toString().replaceFirst('FormatException: ', '').replaceFirst('Exception: ', '')}';
    }
    if (run != _run || !mounted) return;
    output.text = out;
    setState(() => error = null);
  }

  Future<String> _encode() async {
    if (plaintext.text.isEmpty) {
      status = null;
      return '';
    }
    final signer = sign ? provider.signingKeys.where((k) => k.name == from).firstOrNull : null;
    if (sign && signer == null) {
      throw const FormatException('Pick one of your names to sign as.');
    }
    final keys = <BitNameKey>[];
    for (final name in recipients) {
      final key = provider.find(name)?.details.xpubkey;
      if (key == null) throw FormatException('$name has no public key.');
      keys.add((name: name, xpubkey: key));
    }
    var out = await sealLetter(rpc: rpc, text: plaintext.text, signer: signer, recipients: keys);
    if (usePassword) {
      if (password.text.isEmpty) throw const FormatException('Type a password.');
      out = await lockWithPassword(out, password.text);
    }
    status = [
      if (signer != null) 'Signed as ${signer.name}',
      if (keys.isNotEmpty) 'Encrypted to ${recipients.join(', ')}',
      if (usePassword) 'Locked with a password',
      if (signer == null && keys.isEmpty && !usePassword) 'Neither signed nor encrypted',
    ].join(' · ');
    return out;
  }

  Future<String> _decode() async {
    var letter = ciphertext.text.trim();
    if (letter.isEmpty) {
      status = null;
      return '';
    }
    final steps = <String>[];
    if (needsPassword(letter)) {
      if (password.text.isEmpty) {
        usePassword = true;
        throw const FormatException('This message needs a password.');
      }
      letter = await unlockWithPassword(letter, password.text);
      steps.add('Password OK');
    }
    final opened = await openLetter(rpc: rpc, letter: letter, mine: provider.myKeys, keyOf: provider.keyOf);
    if (opened.readAs != null) steps.add('Decrypted as ${opened.readAs}');
    if (opened.signer != null) {
      if (!opened.signatureValid) {
        throw FormatException('The signature does not match the key of ${opened.signer}.');
      }
      steps.add('Signed by ${opened.signer} ✓');
    }
    if (steps.isEmpty) steps.add('Not signed, not encrypted');
    status = steps.join(' · ');
    return opened.text;
  }

  void _setMode(DecodeMode next) {
    setState(() {
      mode = next;
      status = null;
      error = null;
      _lastInput = (next == DecodeMode.encode ? plaintext : ciphertext).text;
    });
    _schedule();
  }

  void _add() {
    final entry = provider.find(addRecipient.text);
    final name = entry?.plaintextName;
    if (name == null) {
      setState(() => error = 'No name ${addRecipient.text} on the chain, or its plaintext is unknown.');
      return;
    }
    setState(() {
      if (!recipients.contains(name)) recipients.add(name);
      addRecipient.clear();
    });
    _schedule();
  }

  /// A name with its phone number and the date it registered.
  String _who(String name) {
    final entry = provider.find(name);
    if (entry == null) return name;
    final date = GetIt.I.get<BitNamesChain>().registrations[entry.hash]?.time;
    return '$name (${entry.details.seqId}${date == null ? '' : ', ${shortDate(date)}'})';
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final mine = provider.signingKeys;
    final encode = mode == DecodeMode.encode;
    return QtPage(
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Section(
                  label: 'From',
                  enabled: encode,
                  child: SailRow(
                    spacing: SailStyleValues.padding12,
                    children: [
                      Expanded(
                        child: SailDropdownButton<String?>(
                          value: from,
                          hint: mine.isEmpty ? 'You hold no names' : 'Pick a name',
                          enabled: mine.isNotEmpty,
                          items: [for (final k in mine) SailDropdownItem<String?>(value: k.name, label: _who(k.name))],
                          onChanged: (v) {
                            setState(() {
                              from = v;
                              sign = v != null;
                            });
                            _schedule();
                          },
                        ),
                      ),
                      SailCheckbox(
                        value: sign,
                        label: 'Sign message',
                        onChanged: (v) {
                          setState(() => sign = v);
                          _schedule();
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
              Expanded(
                child: _Section(
                  label: 'To',
                  child: SailColumn(
                    spacing: SailStyleValues.padding08,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Dimmed(
                        enabled: encode,
                        child: Wrap(
                          spacing: SailStyleValues.padding08,
                          runSpacing: SailStyleValues.padding08,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final r in recipients)
                              SailButton(
                                label: '${_who(r)}  ×',
                                variant: ButtonVariant.outline,
                                small: true,
                                onPressed: () async {
                                  setState(() => recipients.remove(r));
                                  _schedule();
                                },
                              ),
                            SizedBox(
                              width: 260,
                              child: _RecipientField(
                                controller: addRecipient,
                                exclude: recipients,
                                onPick: (name) {
                                  addRecipient.text = name;
                                  _add();
                                },
                                onSubmitted: _add,
                              ),
                            ),
                            SailButton(
                              label: 'Add',
                              variant: ButtonVariant.outline,
                              small: true,
                              onPressed: () async => _add(),
                            ),
                          ],
                        ),
                      ),
                      SailRow(
                        spacing: SailStyleValues.padding12,
                        children: [
                          SailCheckbox(
                            value: usePassword,
                            label: 'Password',
                            onChanged: (v) {
                              setState(() => usePassword = v);
                              _schedule();
                            },
                          ),
                          if (usePassword)
                            SizedBox(
                              width: 260,
                              child: SailTextField(controller: password, hintText: 'Password', obscureText: true),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (error != null)
            SailText.primary12(error!, color: theme.colors.error)
          else if (status != null)
            SailText.primary12(status!, color: theme.colors.success),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Box(
                    title: 'Plaintext',
                    controller: plaintext,
                    editable: encode,
                    hint: encode ? 'Type your message here' : 'What the message says shows here',
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: _DirectionSwitch(
                    encode: encode,
                    onChanged: (e) => _setMode(e ? DecodeMode.encode : DecodeMode.decode),
                  ),
                ),
                Expanded(
                  child: _Box(
                    title: 'Ciphertext',
                    controller: ciphertext,
                    editable: !encode,
                    hint: encode ? 'What you send shows here' : 'Paste a BitNames message here',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One side of the clipboard: typed into, or greyed out while the other side drives it.
class _Box extends StatelessWidget {
  final String title;
  final TextEditingController controller;
  final bool editable;
  final String hint;

  const _Box({required this.title, required this.controller, required this.editable, required this.hint});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: editable ? '$title: type here' : '$title (read only)',
      child: Opacity(
        opacity: editable ? 1 : 0.5,
        child: SailTextField(controller: controller, readOnly: !editable, hintText: hint, expands: true),
      ),
    );
  }
}

/// The one switch between the boxes: left to right encrypts and signs, right to left decrypts and verifies.
class _DirectionSwitch extends StatelessWidget {
  final bool encode;
  final ValueChanged<bool> onChanged;

  const _DirectionSwitch({required this.encode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    Widget label(String text, bool on) =>
        SailText.primary13(text, bold: on, color: on ? null : theme.colors.textSecondary, textAlign: TextAlign.center);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        label('Encrypt / Sign', encode),
        const SizedBox(height: SailStyleValues.padding08),
        SailText.primary40(encode ? '→' : '←', bold: true),
        const SizedBox(height: SailStyleValues.padding08),
        SailSwitch(value: !encode, onChanged: (decode) => onChanged(!decode)),
        const SizedBox(height: SailStyleValues.padding08),
        label('Decrypt / Verify', !encode),
      ],
    );
  }
}

/// A contact the To field offers.
typedef _Suggestion = ({String name, String phone, String notes});

/// The To field, which suggests contacts from your address book as you type.
class _RecipientField extends StatefulWidget {
  final TextEditingController controller;
  final List<String> exclude;
  final ValueChanged<String> onPick;
  final VoidCallback onSubmitted;

  const _RecipientField({
    required this.controller,
    required this.exclude,
    required this.onPick,
    required this.onSubmitted,
  });

  @override
  State<_RecipientField> createState() => _RecipientFieldState();
}

class _RecipientFieldState extends State<_RecipientField> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Iterable<_Suggestion> _options(TextEditingValue value) {
    final book = GetIt.I.get<AddressBook>();
    final provider = GetIt.I.get<BitnamesProvider>();
    final q = value.text.trim().toLowerCase();
    return [
          for (final e in book.contacts.entries)
            if (!widget.exclude.contains(e.value.name))
              (name: e.value.name, phone: provider.byHash(e.key)?.details.seqId ?? '', notes: e.value.notes),
        ]
        .where(
          (c) =>
              q.isEmpty || c.name.toLowerCase().contains(q) || c.phone.contains(q) || c.notes.toLowerCase().contains(q),
        )
        .take(8);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return RawAutocomplete<_Suggestion>(
      textEditingController: widget.controller,
      focusNode: focus,
      optionsBuilder: _options,
      displayStringForOption: (c) => c.name,
      onSelected: (c) => widget.onPick(c.name),
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => SailTextField(
        controller: controller,
        focusNode: focusNode,
        hintText: 'Add a name or phone',
        onSubmitted: (_) {
          if (_options(controller.value).isEmpty) {
            widget.onSubmitted();
          } else {
            onFieldSubmitted();
          }
        },
      ),
      optionsViewBuilder: (context, onSelected, options) {
        final highlighted = AutocompleteHighlightedOption.of(context);
        final list = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Container(
            width: 380,
            constraints: const BoxConstraints(maxHeight: 260),
            decoration: BoxDecoration(
              color: theme.colors.popoverBackground,
              border: Border.all(color: theme.colors.border),
            ),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (context, i) {
                final c = list[i];
                return GestureDetector(
                  onTap: () => onSelected(c),
                  child: Container(
                    color: i == highlighted ? theme.colors.formField : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: SailStyleValues.padding08,
                      vertical: SailStyleValues.padding04,
                    ),
                    child: SailColumn(
                      spacing: 2,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailText.primary12('${c.name}  ${c.phone}', bold: true),
                        if (c.notes.isNotEmpty) SailText.secondary12(c.notes.replaceAll('\n', ' '), maxLines: 1),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// A labelled box with a black border; greyed out and inert unless [enabled].
class _Section extends StatelessWidget {
  final String label;
  final Widget child;
  final bool enabled;

  const _Section({required this.label, required this.child, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      decoration: BoxDecoration(
        color: theme.colors.background,
        border: Border.all(color: theme.colors.text),
      ),
      child: _Dimmed(
        enabled: enabled,
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [SailText.primary13('$label:', bold: true), child],
        ),
      ),
    );
  }
}

/// Greys out [child] and ignores its input unless [enabled].
class _Dimmed extends StatelessWidget {
  final bool enabled;
  final Widget child;

  const _Dimmed({required this.enabled, required this.child});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !enabled,
    child: Opacity(opacity: enabled ? 1 : 0.4, child: child),
  );
}
