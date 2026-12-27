import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/core/cover_image.dart';

/// What the user asked for in the edit dialog.
class EditWalletResult {
  /// The name the wallet carries after the dialog.
  final String name;

  /// A new picture the user placed, as PNG bytes.
  final Uint8List? picture;

  /// True when the user asked for the generated avatar back.
  final bool removePicture;

  /// True when the user asked to delete the wallet.
  final bool delete;

  const EditWalletResult({required this.name, this.picture, this.removePicture = false, this.delete = false});
}

/// Edits a wallet's name and picture, and offers to delete it. Returns null
/// when the user backs out. A [deleteBlockedReason] turns Delete off and shows
/// the reason under it.
Future<EditWalletResult?> showEditWalletDialog(
  BuildContext context, {
  required String currentName,
  required WalletGradient gradient,
  required Future<Uint8List?> Function() onChangePicture,
  required Future<bool> Function(BuildContext context) onConfirmDelete,
  String? deleteBlockedReason,
}) {
  return showModernStep<EditWalletResult>(
    context: context,
    builder: (context) => _EditWalletDialog(
      currentName: currentName,
      gradient: gradient,
      onChangePicture: onChangePicture,
      onConfirmDelete: onConfirmDelete,
      deleteBlockedReason: deleteBlockedReason,
    ),
  );
}

class _EditWalletDialog extends StatefulWidget {
  final String currentName;
  final WalletGradient gradient;
  final Future<Uint8List?> Function() onChangePicture;
  final Future<bool> Function(BuildContext context) onConfirmDelete;
  final String? deleteBlockedReason;

  const _EditWalletDialog({
    required this.currentName,
    required this.gradient,
    required this.onChangePicture,
    required this.onConfirmDelete,
    required this.deleteBlockedReason,
  });

  @override
  State<_EditWalletDialog> createState() => _EditWalletDialogState();
}

class _EditWalletDialogState extends State<_EditWalletDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.currentName);
  final FocusNode _focus = FocusNode();
  Uint8List? _picture;
  bool _removePicture = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _focus.requestFocus();
    _name.selection = TextSelection(baseOffset: 0, extentOffset: _name.text.length);
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _hasPicture => (widget.gradient.picturePath ?? '').isNotEmpty;

  bool get _showsPicture => _picture != null || (_hasPicture && !_removePicture);

  void _submit() {
    final next = _name.text.trim();
    if (next.isEmpty) {
      return;
    }
    Navigator.of(context).pop(EditWalletResult(name: next, picture: _picture, removePicture: _removePicture));
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      return _buildModern(context);
    }

    return SailModal(
      constraints: const BoxConstraints(maxWidth: 440),
      child: SailCard(
        title: 'Edit Wallet',
        withCloseButton: true,
        child: SailColumn(
          mainAxisSize: MainAxisSize.min,
          spacing: SailStyleValues.padding20,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailRow(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _avatar(),
                Expanded(
                  child: SailColumn(
                    mainAxisSize: MainAxisSize.min,
                    spacing: SailStyleValues.padding08,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailRow(
                        spacing: SailStyleValues.padding08,
                        children: [
                          SailButton(
                            label: 'Change Picture',
                            variant: ButtonVariant.outline,
                            small: true,
                            onPressed: _pick,
                          ),
                          if (_showsPicture)
                            SailButton(
                              label: 'Remove',
                              variant: ButtonVariant.ghost,
                              small: true,
                              onPressed: () async => _dropPicture(),
                            ),
                        ],
                      ),
                      SailText.secondary12('Set your own picture avatar to remember this wallet by.'),
                    ],
                  ),
                ),
              ],
            ),
            SailTextField(
              label: 'Wallet Name',
              controller: _name,
              focusNode: _focus,
              hintText: 'Wallet name',
              size: TextFieldSize.small,
              onSubmitted: (_) => _submit(),
            ),
            Divider(height: 1, thickness: 1, color: theme.colors.divider),
            if (SailStyleValues.phoneLayout(context))
              SailRow(
                spacing: SailStyleValues.padding08,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SailButton(
                    label: 'Delete Wallet',
                    variant: ButtonVariant.destructive,
                    disabled: widget.deleteBlockedReason != null,
                    onPressed: () => _delete(context),
                  ),
                  SailRow(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailButton(
                        label: 'Cancel',
                        variant: ButtonVariant.secondary,
                        onPressed: () async => Navigator.of(context).pop(),
                      ),
                      SailButton(label: 'Save', disabled: _name.text.trim().isEmpty, onPressed: () async => _submit()),
                    ],
                  ),
                ],
              )
            else
              SailRow(
                spacing: SailStyleValues.padding08,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SailButton(
                    label: 'Delete Wallet',
                    variant: ButtonVariant.ghost,
                    textColor: theme.colors.error,
                    small: true,
                    disabled: widget.deleteBlockedReason != null,
                    onPressed: () => _delete(context),
                  ),
                  SailRow(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailButton(
                        label: 'Cancel',
                        variant: ButtonVariant.outline,
                        small: true,
                        onPressed: () async => Navigator.of(context).pop(),
                      ),
                      SailButton(
                        label: 'Save',
                        small: true,
                        disabled: _name.text.trim().isEmpty,
                        onPressed: () async => _submit(),
                      ),
                    ],
                  ),
                ],
              ),
            if (widget.deleteBlockedReason case final reason?) SailText.secondary12(reason),
          ],
        ),
      ),
    );
  }

  Widget _buildModern(BuildContext context) {
    final canSave = _name.text.trim().isNotEmpty;
    return ModernStep(
      title: 'Edit Wallet',
      onBack: ModernStep.closer(context),
      buttons: [ModernButton('Save', onPressed: canSave ? () async => _submit() : null)],
      children: [
        Align(alignment: Alignment.centerLeft, child: _avatar(72)),
        const SizedBox(height: 16),
        ModernField(
          controller: _name,
          focusNode: _focus,
          label: 'Wallet Name',
          hint: 'Wallet name',
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 8),
        ModernRow(
          icon: SailSVGAsset.iconPen,
          title: 'Change Picture',
          subtitle: 'Your own picture for this wallet',
          onTap: _pick,
        ),
        ModernRow(
          icon: SailSVGAsset.x,
          title: 'Remove Picture',
          trailing: const SizedBox.shrink(),
          onTap: _showsPicture ? () async => _dropPicture() : null,
        ),
        Builder(
          builder: (row) => ModernRow(
            icon: SailSVGAsset.trash,
            iconColor: SailTheme.of(context).colors.error,
            title: 'Delete Wallet',
            titleColor: SailTheme.of(context).colors.error,
            onTap: widget.deleteBlockedReason == null ? () => _delete(row) : null,
          ),
        ),
        if (widget.deleteBlockedReason case final reason?) ModernText(reason, size: 14, maxLines: 6),
      ],
    );
  }

  void _dropPicture() => setState(() {
    _picture = null;
    _removePicture = true;
  });

  /// Shows what the wallet looks like after the dialog: the picture the user
  /// just placed, or the avatar the wallet falls back to.
  Widget _avatar([double size = 48]) {
    final picture = _picture;
    if (picture != null) {
      return ClipOval(
        child: Image(
          image: CoverResizeImage(
            MemoryImage(picture),
            width: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
            height: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    final gradient = _removePicture ? widget.gradient.withoutPicture() : widget.gradient;
    return WalletBlobAvatar(gradient: gradient, size: size);
  }

  Future<void> _pick() async {
    final picked = await widget.onChangePicture();
    if (picked == null) {
      return;
    }
    setState(() {
      _picture = picked;
      _removePicture = false;
    });
  }

  Future<void> _delete(BuildContext from) async {
    final go = await widget.onConfirmDelete(from);
    if (!go || !mounted) {
      return;
    }
    Navigator.of(context).pop(EditWalletResult(name: widget.currentName, delete: true));
  }
}
