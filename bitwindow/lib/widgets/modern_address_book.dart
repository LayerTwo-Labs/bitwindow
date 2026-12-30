import 'package:bitwindow/widgets/address_list.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The addresses that the user sends to and receives at, with their labels.
class AddressBookView extends StatefulWidget {
  final AddressBookViewModel model;

  const AddressBookView({super.key, required this.model});

  @override
  State<AddressBookView> createState() => _AddressBookViewState();
}

class _AddressBookViewState extends State<AddressBookView> {
  String _sort = 'label';
  bool _ascending = true;

  AddressBookViewModel get _model => widget.model;

  void _sortBy(String column) => setState(() {
    _ascending = column != _sort || !_ascending;
    _sort = column;
  });

  @override
  Widget build(BuildContext context) {
    final sends = _model.direction == Direction.DIRECTION_SEND;
    final entries = sortAddressBook(_model.entries, column: _sort, ascending: _ascending);
    return ModernToolPage(
      title: 'Address Book',
      tabs: ModernPillTabs(
        labels: const ['Send', 'Receive'],
        selected: sends ? 0 : 1,
        onCard: false,
        onChanged: (index) => _model.setDirection(index == 0 ? Direction.DIRECTION_SEND : Direction.DIRECTION_RECEIVE),
      ),
      menuItems: (_) => [
        ...sortMenuItems(
          const {'label': 'Label', 'address': 'Address'},
          selected: _sort,
          ascending: _ascending,
          onSelected: _sortBy,
        ),
        const SailMenuItemDivider(),
        SailMenuItem(onSelected: () => _model.importLabels(context), child: SailText.primary12('Import')),
        SailMenuItem(onSelected: () => _model.exportLabels(context), child: SailText.primary12('Export')),
      ],
      actions: (context) => [
        if (sends)
          ModernRoundButton(
            key: const ValueKey('address_book_add'),
            icon: SailSVGAsset.plus,
            tooltip: 'Add Address',
            onTap: () {
              _model.clearError('create');
              return ModernColumns.show(
                context,
                id: 'address_book_add',
                ofWallet: true,
                (_, close) => _FormPanel(
                  model: _model,
                  title: 'New Sending Address',
                  error: 'create',
                  action: 'Create',
                  fields: [
                    ModernField(
                      controller: _model.addressController,
                      label: 'Address',
                      hint: 'Enter a Bitcoin address',
                    ),
                    ModernField(
                      controller: _model.labelController,
                      label: 'Label',
                      hint: 'Enter a label for this address',
                    ),
                  ],
                  run: () => _model.createEntry(to: Direction.DIRECTION_SEND),
                  close: close,
                ),
              );
            },
          ),
      ],
      children: (context) => [
        ModernListSliver(
          title: sends ? 'Sending Addresses' : 'Receiving Addresses',
          error: (_model.error('labels') ?? _model.readError)?.toString(),
          emptyText: 'No addresses yet',
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return ModernRow(
              key: ValueKey('address_book_${entry.id}'),
              icon: SailSVGAsset.atSign,
              title: addressBookLabel(entry),
              subtitle: displayAddress(entry.address),
              subtitleLines: 2,
              onTap: () => ModernColumns.show(
                context,
                id: 'address_book_${entry.id}',
                ofWallet: true,
                (_, close) => ModernPanelStack(
                  home: (context) => _EntryPanel(model: _model, entry: entry, close: close),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// One address of the book: a copy, a new label, and its removal.
class _EntryPanel extends StatelessWidget {
  final AddressBookViewModel model;
  final AddressBookEntry entry;
  final Future<void> Function() close;

  const _EntryPanel({required this.model, required this.entry, required this.close});

  @override
  Widget build(BuildContext context) {
    final address = displayAddress(entry.address);
    void open(WidgetBuilder panel) => ModernPanelStack.of(context).push(panel);
    return ModernPanel(
      title: addressBookLabel(entry),
      close: close,
      children: [
        ModernAddress(address),
        const SizedBox(height: 8),
        ModernRow(
          icon: SailSVGAsset.iconCopy,
          title: 'Copy Address',
          trailing: const SizedBox.shrink(),
          onTap: () => copyValue(context, 'Address', address),
        ),
        ModernRow(
          icon: SailSVGAsset.iconPen,
          title: 'Edit Label',
          onTap: () async {
            model
              ..clearError('edit')
              ..prepareEdit(entry);
            open(
              (_) => _FormPanel(
                model: model,
                title: 'Edit Label',
                error: 'edit',
                action: 'Update',
                fields: [
                  ModernField(controller: model.editLabelController, label: 'Label', hint: 'Enter a new label'),
                ],
                run: () => model.updateLabel(entry.id),
                close: close,
              ),
            );
          },
        ),
        ModernRow(
          icon: SailSVGAsset.iconDelete,
          iconColor: SailTheme.of(context).colors.error,
          title: 'Delete',
          titleColor: SailTheme.of(context).colors.error,
          onTap: () async {
            model.clearError('delete');
            open(
              (_) => _FormPanel(
                model: model,
                title: 'Delete Address',
                text: deleteAddressText(entry),
                error: 'delete',
                action: 'Delete',
                destructive: true,
                run: () => model.deleteEntry(entry.id),
                close: close,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// A change of the book. It closes when the change is saved, and shows why it failed.
class _FormPanel extends StatefulWidget {
  final AddressBookViewModel model;
  final String title;
  final String text;

  /// The key of the failure in [model].
  final String error;
  final String action;
  final bool destructive;

  /// The action waits for a text in each field.
  final List<ModernField> fields;
  final Future<void> Function() run;
  final Future<void> Function() close;

  const _FormPanel({
    required this.model,
    required this.title,
    this.text = '',
    required this.error,
    required this.action,
    this.destructive = false,
    this.fields = const [],
    required this.run,
    required this.close,
  });

  @override
  State<_FormPanel> createState() => _FormPanelState();
}

class _FormPanelState extends State<_FormPanel> {
  Future<void> _save() async {
    try {
      await widget.run();
    } catch (_) {
      // The model holds the error, and the panel shows it.
      return;
    }
    if (mounted) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) => ModernPanel(
      title: widget.title,
      close: widget.close,
      busy: widget.model.isBusy,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.model.error(widget.error) case final error?) ModernFormError('$error'),
          ModernButton(
            widget.action,
            destructive: widget.destructive,
            loading: widget.model.isBusy,
            onPressed: widget.fields.any((field) => field.controller.text.isEmpty) ? null : _save,
          ),
        ],
      ),
      children: [
        if (widget.text.isNotEmpty) ModernText(widget.text, maxLines: 8),
        if (widget.fields.isNotEmpty) ModernFields(children: widget.fields),
      ],
    ),
  );
}
