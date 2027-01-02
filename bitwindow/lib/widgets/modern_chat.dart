import 'dart:async';

import 'package:bitwindow/models/chat_models.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/chat_page.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/providers/chat_provider.dart';
import 'package:bitwindow/providers/nickname_payments.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

String _sats(int sats) => '${formatWithThousandSpacers(sats)} ${activeTicker.subunit}';

/// The chats with other BitNames, and the names of this wallet.
class ModernChatPage extends StatefulWidget {
  const ModernChatPage({super.key});

  @override
  State<ModernChatPage> createState() => _ModernChatPageState();
}

class _ModernChatPageState extends State<ModernChatPage> {
  final NicknamePayments _payments = NicknamePayments();

  @override
  void dispose() {
    _payments.removeListener(_changed);
    _payments.dispose();
    super.dispose();
  }

  int get _paid => _payments.payments.isEmpty ? 0 : 1;

  @override
  void initState() {
    super.initState();
    _payments.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ChatViewModel>.reactive(
    viewModelBuilder: ChatViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => ModernToolPage(
      title: 'Chat',
      actions: (context) => [
        if (model.isConnected)
          ModernRoundButton(
            icon: SailSVGAsset.plus,
            tooltip: 'Add Contact',
            onTap: () => ModernColumns.show(
              context,
              id: 'add_contact',
              ofWallet: true,
              (_, close) => _AddContactPanel(chat: model, close: close),
            ),
          ),
      ],
      children: (_) => [
        if (!model.isConnected)
          const _NotConnected()
        else ...[
          ModernListSliver(
            title: 'Chats',
            error: model.chatError ?? _payments.error,
            emptyText: 'No contacts yet. You pay a name to reach it. They keep the postage.',
            itemCount: _paid + model.contacts.length,
            itemBuilder: (_, i) =>
                i < _paid ? _PaymentsRow(_payments) : _ContactRow(model: model, contact: model.contacts[i - _paid]),
          ),
          _BitNamesCard(model: model),
        ],
      ],
    ),
  );
}

class _NotConnected extends StatelessWidget {
  const _NotConnected();

  @override
  Widget build(BuildContext context) => const ModernCard(
    title: 'BitNames II Required',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernFactRow(
          icon: SailSVGAsset.iconWarning,
          title: 'BitNames II sidechain is not connected',
          subtitle: 'Chat requires the BitNames II sidechain to be running',
        ),
        SizedBox(height: 8),
        ModernText(
          'To use the Chat feature, you need to:\n'
          '1. Go to the Sidechains tab\n'
          '2. Download and start BitNames II\n'
          '3. Register at least one BitName identity',
          maxLines: 10,
        ),
      ],
    ),
  );
}

class _ContactRow extends StatelessWidget {
  final ChatViewModel model;
  final ChatContact contact;

  const _ContactRow({required this.model, required this.contact});

  @override
  Widget build(BuildContext context) {
    final last = model.lastMessage(contact);
    final waits = last?.isPending ?? false;
    final unread = model.unreadCount(contact.id);
    return ModernRow(
      icon: SailSVGAsset.atSign,
      accent: waits,
      title: contact.displayName,
      subtitle: waits ? 'Waiting for a block' : last?.content.replaceAll('\n', ' '),
      trailing: ModernAmount(
        last == null ? '' : shortTime(last.timestamp),
        unread > 0 ? '$unread unread' : _sats(contact.paymailFeeSats ?? ChatProvider.defaultPostageSats),
        chevron: true,
      ),
      onTap: () {
        model.selectContact(contact);
        return ModernColumns.show(
          context,
          id: 'chat_${contact.id}',
          phonePage: true,
          (_, close) => ModernPanelStack(
            home: (_) => _ConversationPanel(model: model, contactId: contact.id, close: close),
          ),
        );
      },
    );
  }
}

class _BitNamesCard extends StatelessWidget {
  final ChatViewModel model;

  const _BitNamesCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final owned = model.myIdentities.length;
    return ModernCard(
      title: 'BitNames',
      child: Column(
        children: [
          for (final status in model.statusMessages)
            ModernFactRow(icon: SailSVGAsset.clock, accent: true, title: status.message),
          ModernRow(
            icon: SailSVGAsset.atSign,
            title: 'Your BitNames',
            subtitle: owned == 0 ? 'No BitNames owned' : '$owned owned',
            onTap: owned == 0
                ? null
                : () => ModernColumns.show(
                    context,
                    id: 'chat_identity',
                    ofWallet: true,
                    (_, close) => _IdentityPanel(model: model, close: close, onSelected: close),
                  ),
          ),
          if (model.hasSufficientBalance)
            ModernRow(
              icon: SailSVGAsset.plus,
              title: 'Register BitName',
              subtitle: 'Registering a BitName costs ${activeTicker.subunit} on the BitNames II sidechain',
              onTap: model.isClaiming
                  ? null
                  : () => ModernColumns.show(
                      context,
                      id: 'register_bitname',
                      ofWallet: true,
                      (_, close) => _RegisterPanel(model: model, close: close),
                    ),
            )
          else if (GetIt.I.get<BitcoinConfProvider>().networkSupportsSidechains)
            ModernRow(
              icon: SailSVGAsset.arrowDown,
              title: 'Deposit to BitNames II',
              subtitle: 'You need BitNames II sidechain balance to register a BitName',
              onTap: () => showDepositModal(context, BitNamesII().slot, 'BitNames II'),
            ),
        ],
      ),
    );
  }
}

class _ConversationPanel extends StatefulWidget {
  final ChatViewModel model;
  final String contactId;
  final Future<void> Function() close;

  const _ConversationPanel({required this.model, required this.contactId, required this.close});

  @override
  State<_ConversationPanel> createState() => _ConversationPanelState();
}

class _ConversationPanelState extends State<_ConversationPanel> {
  ChatViewModel get model => widget.model;

  @override
  void dispose() {
    // A closed conversation marks no new message as read.
    final (model, id) = (widget.model, widget.contactId);
    scheduleMicrotask(() {
      if (model.selectedContact?.id == id) {
        model.closeConversation();
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, model.messageController]),
    builder: (context, _) {
      final contact = model.selectedContact;
      if (contact == null) {
        return ModernPanel(
          title: 'Chat',
          close: widget.close,
          children: const [ModernEmpty('Select a contact to start chatting')],
        );
      }
      final identity = model.selectedIdentity;
      return ModernPanel(
        title: contact.displayName,
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.sendError case final error?) ModernFormError(error),
            ModernButton(
              'Send · ${_sats(model.messageCostSats)}',
              loading: model.isSending,
              onPressed: model.messageController.text.isEmpty ? null : model.sendMessage,
            ),
          ],
        ),
        children: [
          _Messages(model.currentConversation),
          const SizedBox(height: 8),
          ModernField(
            key: const ValueKey('chat_message'),
            controller: model.messageController,
            hint: 'Type a message...',
            lines: 3,
            onSubmitted: (_) => model.sendMessage(),
          ),
          const SizedBox(height: 8),
          ModernSumRow(
            'Chatting As',
            identity == null ? 'No BitNames owned' : bitNameLabel(identity),
            onTap: identity == null
                ? null
                : () async => ModernPanelStack.of(context).push(
                    (context) => _IdentityPanel(
                      model: model,
                      close: widget.close,
                      onSelected: () async => ModernPanelStack.of(context).pop(),
                    ),
                  ),
          ),
          ModernSumRow('Postage, Which They Keep', _sats(model.postageSats)),
          ModernSumRow('Network Fee', _sats(ChatProvider.networkFeeSats)),
        ],
      );
    },
  );
}

class _Messages extends StatelessWidget {
  final List<ChatMessage> messages;

  const _Messages(this.messages);

  @override
  Widget build(BuildContext context) {
    if (messages.isEmpty) {
      return const ModernEmpty('No messages yet. Say hello!');
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
      child: ListView.separated(
        shrinkWrap: true,
        reverse: true,
        padding: EdgeInsets.zero,
        itemCount: messages.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _Bubble(messages[messages.length - 1 - i]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;

  const _Bubble(this.message);

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final own = message.isOutgoing;
    return Column(
      crossAxisAlignment: own ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: own ? colors.primaryButtonBackground : colors.background,
            borderRadius: BorderRadius.circular(20),
          ),
          child: ModernText(message.content, color: own ? colors.primaryButtonText : null, maxLines: 1000),
        ),
        const SizedBox(height: 4),
        ModernText(
          [
            formatTime(message.timestamp),
            if (message.valueSats case final sats?) _sats(sats),
            if (message.isPending) 'waiting for a block',
          ].join(' · '),
          size: 14,
          color: colors.textSecondary,
          align: own ? TextAlign.end : TextAlign.start,
          maxLines: 2,
        ),
      ],
    );
  }
}

/// Selects the BitName that the messages come from.
class _IdentityPanel extends StatefulWidget {
  final ChatViewModel model;
  final Future<void> Function() close;
  final Future<void> Function() onSelected;

  const _IdentityPanel({required this.model, required this.close, required this.onSelected});

  @override
  State<_IdentityPanel> createState() => _IdentityPanelState();
}

class _IdentityPanelState extends State<_IdentityPanel> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, _search]),
    builder: (context, _) {
      final found = widget.model.myIdentities.where((entry) => matchesBitName(entry, _search.text)).toList();
      return ModernPanel(
        title: 'Your BitNames',
        close: widget.close,
        children: [
          ModernField(
            key: const ValueKey('identity_search'),
            controller: _search,
            hint: 'Search by name or hash...',
          ),
          const SizedBox(height: 8),
          if (found.isEmpty) const ModernEmpty('No matching identities found'),
          for (final entry in found)
            ModernChoiceRow(
              icon: SailSVGAsset.atSign,
              title: bitNameLabel(entry),
              subtitle: '${entry.hash.substring(0, 16)}...',
              selected: entry.hash == widget.model.selectedIdentity?.hash,
              onTap: () {
                widget.model.selectIdentity(entry);
                return widget.onSelected();
              },
            ),
        ],
      );
    },
  );
}

class _AddContactPanel extends StatelessWidget {
  final ChatViewModel chat;
  final Future<void> Function() close;

  const _AddContactPanel({required this.chat, required this.close});

  Future<void> _add(BuildContext context, AddContactViewModel model, BitnameEntry entry) async {
    if (await model.add(entry) case final problem?) {
      if (context.mounted) {
        showSailToast(context, problem);
      }
      return;
    }
    await close();
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<AddContactViewModel>.reactive(
    viewModelBuilder: () => AddContactViewModel(chat),
    builder: (context, model, _) {
      final match = model.match;
      return ModernPanel(
        title: 'Add Contact',
        close: close,
        locked: model.isBusy,
        footer: ModernButton(
          'Add',
          loading: model.isBusy,
          onPressed: match == null ? null : () => _add(context, model, match),
        ),
        children: [
          ModernField(
            key: const ValueKey('contact_search'),
            controller: model.searchController,
            hint: 'Type a name to find its hash...',
          ),
          ModernGroupTitle('${model.found.length} BitName${model.found.length == 1 ? '' : 's'}'),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: model.found.length,
              itemBuilder: (_, i) {
                final entry = model.found[i];
                return ModernChoiceRow(
                  icon: SailSVGAsset.atSign,
                  title: entry.plaintextName ?? '(encrypted)',
                  subtitle: entry.hash,
                  selected: entry.hash == match?.hash,
                  onTap: () => _add(context, model, entry),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class _RegisterPanel extends StatefulWidget {
  final ChatViewModel model;
  final Future<void> Function() close;

  const _RegisterPanel({required this.model, required this.close});

  @override
  State<_RegisterPanel> createState() => _RegisterPanelState();
}

class _RegisterPanelState extends State<_RegisterPanel> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _register() {
    unawaited(widget.model.claimIdentity(_name.text));
    return widget.close();
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Register BitName',
    close: widget.close,
    footer: ListenableBuilder(
      listenable: _name,
      builder: (_, _) => ModernButton('Register', onPressed: _name.text.isEmpty ? null : _register),
    ),
    children: [
      ModernField(
        key: const ValueKey('bitname'),
        controller: _name,
        label: 'BitName',
        hint: 'e.g., alice',
      ),
      const ModernNote('This will reserve and register the name on the BitNames II sidechain.'),
    ],
  );
}

String _paymentsTitle() => '${activeTicker.name} payments';

/// The chat of the L1 deposits to the BitNames of the wallet.
class _PaymentsRow extends StatelessWidget {
  final NicknamePayments payments;

  const _PaymentsRow(this.payments);

  @override
  Widget build(BuildContext context) => ModernRow(
    key: const ValueKey('chat_payments'),
    icon: SailSVGAsset.layers,
    title: _paymentsTitle(),
    subtitle: 'Payment received',
    trailing: ModernAmount(shortTime(payments.payments.first.time), '', chevron: true),
    onTap: () => ModernColumns.show(
      context,
      id: 'chat_payments',
      phonePage: true,
      (_, close) => _PaymentsPanel(payments: payments, close: close),
    ),
  );
}

/// The L1 deposits to the BitNames of the wallet: amounts only, with no reply.
class _PaymentsPanel extends StatelessWidget {
  final NicknamePayments payments;
  final Future<void> Function() close;

  const _PaymentsPanel({required this.payments, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: payments,
    builder: (context, _) => ModernPanel(
      title: _paymentsTitle(),
      close: close,
      footer: ModernText(
        'You cannot reply because the payer is unknown.',
        size: 14,
        maxLines: 3,
        align: TextAlign.center,
        color: SailTheme.of(context).colors.textSecondary,
      ),
      children: [
        for (final payment in payments.payments.reversed) ...[_PaymentBubble(payment), const SizedBox(height: 12)],
      ],
    ),
  );
}

class _PaymentBubble extends StatelessWidget {
  final NicknamePayment payment;

  const _PaymentBubble(this.payment);

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final ready = payment.blocks >= nicknameDepositMaturity;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 8,
              children: [
                SailSVG.fromAsset(SailSVGAsset.coins, width: 18, height: 18, color: colors.text),
                ModernText(_sats(payment.sats), size: 18, bold: true),
              ],
            ),
            Row(
              spacing: 6,
              children: [
                SailSVG.fromAsset(
                  ready ? SailSVGAsset.check : SailSVGAsset.clock,
                  width: 14,
                  height: 14,
                  color: colors.textSecondary,
                ),
                ModernText(
                  ready ? 'Ready to spend' : depositWaitText(payment.blocks),
                  size: 14,
                  color: colors.textSecondary,
                ),
              ],
            ),
            ModernText(formatTime(payment.time), size: 14, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}
