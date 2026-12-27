import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/modern_address_book.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

String addressBookLabel(AddressBookEntry entry) => entry.label.isEmpty ? '(no label)' : entry.label;

String deleteAddressText(AddressBookEntry entry) =>
    'Are you sure you want to delete "${entry.label.isEmpty ? entry.address : entry.label}"?';

/// [entries] by the 'label' or 'address' [column].
List<AddressBookEntry> sortAddressBook(
  List<AddressBookEntry> entries, {
  required String column,
  required bool ascending,
}) {
  String key(AddressBookEntry e) => column == 'address' ? e.address : e.label;
  return [...entries]..sort((a, b) => ascending ? key(a).compareTo(key(b)) : key(b).compareTo(key(a)));
}

class AddressBookViewModel extends BaseViewModel {
  final AddressBookProvider _provider = GetIt.I.get<AddressBookProvider>();
  final TextEditingController labelController = TextEditingController();
  final TextEditingController addressController = TextEditingController();
  final TextEditingController editLabelController = TextEditingController();

  Direction direction = Direction.DIRECTION_SEND;

  AddressBookViewModel() {
    _provider.addListener(notifyListeners);
    labelController.addListener(notifyListeners);
    addressController.addListener(notifyListeners);
    editLabelController.addListener(notifyListeners);
  }

  List<AddressBookEntry> get entries =>
      direction == Direction.DIRECTION_SEND ? _provider.sendEntries : _provider.receiveEntries;

  /// Why the last read of the book failed.
  String? get readError => _provider.error;

  void prepareEdit(AddressBookEntry entry) {
    editLabelController.text = entry.label;
  }

  void clearError(String key) {
    setErrorForObject(key, null);
    notifyListeners();
  }

  void setDirection(Direction newDirection) {
    direction = newDirection;
    notifyListeners();
  }

  /// Saves the typed address in the book of [to], or in the shown book when [to] is null.
  Future<void> createEntry({Direction? to}) async {
    if (labelController.text.isEmpty || addressController.text.isEmpty) {
      return;
    }

    try {
      setBusy(true);
      setErrorForObject('create', null);
      notifyListeners();

      await _provider.createEntry(
        labelController.text,
        addressController.text,
        to ?? direction,
      );
      labelController.clear();
      addressController.clear();
    } catch (e) {
      setErrorForObject('create', errorText(e));
      notifyListeners();
      rethrow;
    } finally {
      setBusy(false);
    }
  }

  Future<void> updateLabel(Int64 id) async {
    if (editLabelController.text.isEmpty) {
      return;
    }

    try {
      setBusy(true);
      setErrorForObject('edit', null);
      notifyListeners();

      await _provider.updateLabel(id, editLabelController.text);
      editLabelController.clear();
    } catch (e) {
      setErrorForObject('edit', errorText(e));
      notifyListeners();
      rethrow;
    } finally {
      setBusy(false);
    }
  }

  Future<void> deleteEntry(Int64 id) async {
    try {
      setBusy(true);
      setErrorForObject('delete', null);
      notifyListeners();

      await _provider.deleteEntry(id);
    } catch (e) {
      setErrorForObject('delete', errorText(e));
      notifyListeners();
      rethrow;
    } finally {
      setBusy(false);
    }
  }

  Future<void> exportLabels(BuildContext context) async {
    setErrorForObject('labels', null);
    try {
      setBusy(true);

      final jsonl = await _provider.exportLabels();
      if (jsonl.isEmpty) {
        if (context.mounted) {
          showSailToast(context, 'No labels to export');
        }
        return;
      }

      final defaultFileName = 'bitwindow-labels-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.jsonl';
      final result = await FilePicker.saveFile(
        dialogTitle: 'Export Labels (BIP329)',
        fileName: defaultFileName,
        bytes: Uint8List.fromList(utf8.encode(jsonl)),
      );
      if (result == null) {
        return;
      }

      if (context.mounted) {
        showSailToast(context, 'Labels exported to ${result.toFilePath()}');
      }
    } catch (e) {
      setErrorForObject('labels', 'Export failed: ${errorReason(e)}');
    } finally {
      setBusy(false);
    }
  }

  Future<void> importLabels(BuildContext context) async {
    setErrorForObject('labels', null);
    try {
      setBusy(true);

      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jsonl'],
        dialogTitle: 'Import Labels (BIP329)',
      );
      if (result?.path == null) {
        return;
      }

      final jsonl = await File(result!.path!).readAsString();
      final summary = await _provider.importLabels(jsonl);

      final imported = summary.importedAddresses + summary.importedTransactions + summary.importedOutputs;
      if (context.mounted) {
        showSailToast(
          context,
          'Imported $imported labels, skipped ${summary.skipped}',
        );
      }
    } catch (e) {
      setErrorForObject('labels', 'Import failed: ${errorReason(e)}');
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    _provider.removeListener(notifyListeners);
    labelController.removeListener(notifyListeners);
    addressController.removeListener(notifyListeners);
    editLabelController.removeListener(notifyListeners);
    labelController.dispose();
    addressController.dispose();
    editLabelController.dispose();
    super.dispose();
  }
}

class AddressBookTable extends StatefulWidget {
  const AddressBookTable({super.key});

  @override
  State<AddressBookTable> createState() => _AddressBookTableState();
}

class _AddressBookTableState extends State<AddressBookTable> {
  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<AddressBookViewModel>.reactive(
      viewModelBuilder: () => AddressBookViewModel(),
      builder: (context, model, child) {
        if (!context.sailTheme.isClassic) {
          return AddressBookView(model: model);
        }
        final content = AddressBookContent(viewModel: model);

        return SailPadding(
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          child: InlineTabBar(
            tabs: [
              TabItem(label: 'Send', child: content),
              TabItem(label: 'Receive', child: content),
            ],
            initialIndex: model.direction == Direction.DIRECTION_SEND ? 0 : 1,
            onTabChanged: (index) {
              final newDirection = index == 0 ? Direction.DIRECTION_SEND : Direction.DIRECTION_RECEIVE;
              model.setDirection(newDirection);
            },
          ),
        );
      },
    );
  }
}

class SendTableView extends ViewModelWidget<AddressBookViewModel> {
  const SendTableView({super.key});

  @override
  Widget build(BuildContext context, AddressBookViewModel viewModel) {
    return AddressBookContent(viewModel: viewModel);
  }
}

class ReceiveTableView extends ViewModelWidget<AddressBookViewModel> {
  const ReceiveTableView({super.key});

  @override
  Widget build(BuildContext context, AddressBookViewModel viewModel) {
    return AddressBookContent(viewModel: viewModel);
  }
}

class AddressBookContent extends StatefulWidget {
  final AddressBookViewModel viewModel;

  const AddressBookContent({super.key, required this.viewModel});

  @override
  State<AddressBookContent> createState() => _AddressBookContentState();
}

class _AddressBookContentState extends State<AddressBookContent> {
  String sortColumn = 'label';
  bool sortAscending = true;

  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_onViewModelChanged);
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_onViewModelChanged);
    super.dispose();
  }

  void _onViewModelChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final direction = widget.viewModel.direction;
    final entries = sortAddressBook(widget.viewModel.entries, column: sortColumn, ascending: sortAscending);
    final phone = SailStyleValues.phoneLayout(context);
    final buttons = SailRow(
      spacing: SailStyleValues.padding08,
      children: [
        if (direction == Direction.DIRECTION_SEND)
          SailButton(
            label: 'Add Address',
            onPressed: () async => unawaited(_showCreateDialog(context)),
          ),
        SailRowMenuButton(
          items: () => [
            SailMenuItem(
              onSelected: () => unawaited(widget.viewModel.importLabels(context)),
              child: SailText.primary12('Import'),
            ),
            SailMenuItem(
              onSelected: () => unawaited(widget.viewModel.exportLabels(context)),
              child: SailText.primary12('Export'),
            ),
          ],
        ),
      ],
    );

    return SailCard(
      key: Key('address-book-$direction'),
      title: direction == Direction.DIRECTION_SEND ? 'Sending Addresses' : 'Receiving Addresses',
      subtitle: widget.viewModel.error('create') ?? widget.viewModel.error('edit') ?? widget.viewModel.error('delete'),
      error: widget.viewModel.error('labels')?.toString(),
      widgetHeaderEnd: phone ? null : buttons,
      bottomPadding: false,
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                buttons,
                const SizedBox(height: SailStyleValues.padding08),
                Flexible(
                  child: _PhoneAddressList(
                    entries: entries,
                    menuItems: (entry) => _rowMenu(context, entry),
                  ),
                ),
              ],
            )
          : SailTable(
              getRowId: (index) => entries[index].id.toString(),
              headerBuilder: (context) => [
                const SailTableHeaderCell(name: 'Label'),
                const SailTableHeaderCell(name: 'Address'),
              ],
              rowBuilder: (context, row, selected) {
                final entry = entries[row];

                return [
                  SailTableCell(
                    value: addressBookLabel(entry),
                    italic: entry.label == '',
                  ),
                  SailTableCell(
                    value: displayAddress(entry.address),
                    copyValue: displayAddress(entry.address),
                    monospace: true,
                  ),
                ];
              },
              rowCount: entries.length,
              emptyPlaceholder: 'No addresses yet',
              contextMenuItems: (rowId) => _rowMenu(
                context,
                entries.firstWhere((e) => e.id.toString() == rowId),
              ),
              sortColumnIndex: ['label', 'address'].indexOf(sortColumn),
              sortAscending: sortAscending,
              onSort: (columnIndex, ascending) => setState(() {
                sortColumn = ['label', 'address'][columnIndex];
                sortAscending = ascending;
              }),
            ),
    );
  }

  List<SailMenuEntity> _rowMenu(BuildContext context, AddressBookEntry entry) => [
    SailMenuItem(
      onSelected: () => unawaited(_showEditDialog(context, entry)),
      child: SailText.primary12('Edit Label'),
    ),
    SailMenuItem(
      onSelected: () => unawaited(_showDeleteConfirmation(context, entry)),
      child: SailText.primary12(
        'Delete',
        color: context.sailTheme.colors.error,
      ),
    ),
  ];

  Future<void> _showEditDialog(
    BuildContext context,
    AddressBookEntry entry,
  ) async {
    widget.viewModel.prepareEdit(entry);
    await showThemedDialog(
      context: context,
      builder: (context) => _EditDialog(viewModel: widget.viewModel, entry: entry),
    );
    if (mounted) {
      widget.viewModel.clearError('edit');
    }
  }

  Future<void> _showCreateDialog(BuildContext context) async {
    await showThemedDialog(
      context: context,
      builder: (context) => _CreateDialog(viewModel: widget.viewModel),
    );
    if (mounted) {
      widget.viewModel.clearError('create');
    }
  }

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    AddressBookEntry entry,
  ) async {
    await showThemedDialog(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) => SailModal(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SailCard(
            title: 'Delete Address',
            subtitle: '',
            withCloseButton: true,
            error: widget.viewModel.error('delete'),
            child: SailColumn(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: SailStyleValues.padding16,
              mainAxisSize: MainAxisSize.min,
              children: [
                SailText.secondary13(
                  deleteAddressText(entry),
                ),
                SailDialogActionButton(
                  action: SailDialogAction(
                    label: 'Delete',
                    variant: ButtonVariant.destructive,
                    onPressed: () async {
                      try {
                        await widget.viewModel.deleteEntry(entry.id);
                        if (context.mounted) {
                          Navigator.pop(context);
                        }
                      } catch (e) {
                        // Error is handled by the model
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      widget.viewModel.clearError('delete');
    }
  }
}

class _PhoneAddressList extends StatelessWidget {
  final List<AddressBookEntry> entries;
  final List<SailMenuEntity> Function(AddressBookEntry entry) menuItems;

  const _PhoneAddressList({required this.entries, required this.menuItems});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          vertical: SailStyleValues.padding16,
        ),
        child: SailText.secondary13('No addresses yet'),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: entries.length,
      separatorBuilder: (context, index) => Container(height: 1, color: theme.colors.divider),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SailText.primary13(
                      addressBookLabel(entry),
                      bold: true,
                      italic: entry.label == '',
                    ),
                    const SizedBox(height: 2),
                    SailText.secondary12(
                      entry.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: SailStyleValues.padding08),
              SailRowMenuButton(filled: false, items: () => menuItems(entry)),
            ],
          ),
        );
      },
    );
  }
}

class _CreateDialog extends StatelessWidget {
  final AddressBookViewModel viewModel;

  const _CreateDialog({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => SailModal(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SailCard(
          title: viewModel.direction == Direction.DIRECTION_SEND ? 'New Sending Address' : 'New Receiving Address',
          subtitle: '',
          withCloseButton: true,
          error: viewModel.error('create'),
          child: SailColumn(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SailStyleValues.padding16,
            mainAxisSize: MainAxisSize.min,
            children: [
              SailTextField(
                label: 'Address',
                controller: viewModel.addressController,
                hintText: 'Enter a Bitcoin address',
                size: TextFieldSize.small,
              ),
              SailTextField(
                label: 'Label',
                controller: viewModel.labelController,
                hintText: 'Enter a label for this address',
                size: TextFieldSize.small,
              ),
              SizedBox(
                width: double.infinity,
                child: SailButton(
                  label: 'Create',
                  onPressed: () async {
                    try {
                      await viewModel.createEntry();
                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    } catch (e) {
                      // Error is handled by the model
                    }
                  },
                  disabled: viewModel.labelController.text.isEmpty || viewModel.addressController.text.isEmpty,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditDialog extends StatelessWidget {
  final AddressBookViewModel viewModel;
  final AddressBookEntry entry;

  const _EditDialog({required this.viewModel, required this.entry});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => SailModal(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SailCard(
          title: 'Edit Label',
          subtitle: '',
          withCloseButton: true,
          error: viewModel.error('edit'),
          child: SailColumn(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SailStyleValues.padding16,
            mainAxisSize: MainAxisSize.min,
            children: [
              SailTextField(
                label: 'Label',
                controller: viewModel.editLabelController,
                hintText: 'Enter a new label',
                size: TextFieldSize.small,
              ),
              SizedBox(
                width: double.infinity,
                child: SailButton(
                  label: 'Update',
                  onPressed: () async {
                    try {
                      await viewModel.updateLabel(entry.id);
                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    } catch (e) {
                      // Error is handled by the model
                    }
                  },
                  disabled: viewModel.editLabelController.text.isEmpty,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
