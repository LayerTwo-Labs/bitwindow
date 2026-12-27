import 'package:bitassets/pages/tabs/reserve_register_page.dart';
import 'package:bitassets/widgets/asset_format.dart';
import 'package:bitassets/widgets/asset_issuance_wizard.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/publish_key_panel.dart';

/// The forms that reserve and register a BitAsset, and the guide that does both.
class AssetFormPanel extends StatefulWidget {
  final BitAssetsViewModel model;
  final AssetIssuanceWizardViewModel guide;

  /// The page under the panel, which shows the result after the panel closes.
  final BuildContext page;
  final Future<void> Function() close;

  const AssetFormPanel({
    super.key,
    required this.model,
    required this.guide,
    required this.page,
    required this.close,
  });

  @override
  State<AssetFormPanel> createState() => _AssetFormPanelState();
}

class _AssetFormPanelState extends State<AssetFormPanel> {
  bool _reserving = false;

  BitAssetsViewModel get model => widget.model;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      model,
      widget.guide,
      model.registerNameController,
      model.commitmentController,
      model.ipv4Controller,
      model.ipv6Controller,
    ]),
    builder: (context, _) => ModernPanelStack(home: (context) => _reserving ? _reserve(context) : _register(context)),
  );

  void _push(BuildContext context, Widget panel) => ModernPanelStack.of(context).push((_) => panel);

  List<SailMenuEntity> _menu(BuildContext context) => [
    SailMenuItem(
      onSelected: () => ModernPanelStack.of(context).push(
        (_) => IssuancePanel(model: widget.guide, close: widget.close),
      ),
      child: SailText.primary13('Create BitAsset Step by Step'),
    ),
  ];

  Widget _tabs() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ModernPillTabs(
      labels: const ['Reserve', 'Register'],
      selected: _reserving ? 0 : 1,
      onChanged: (index) => setState(() => _reserving = index == 0),
    ),
  );

  Widget _reserve(BuildContext context) => ModernPanel(
    title: 'Reserve',
    close: widget.close,
    menuItems: () => _menu(context),
    busy: model.reserveLoading,
    footer: ModernButton(
      'Reserve',
      loading: model.reserveLoading,
      onPressed: () => model.reserveBitname(widget.page),
    ),
    children: [
      _tabs(),
      ModernField(
        controller: model.reserveNameController,
        label: 'Plaintext Name',
        hint: 'Enter name to reserve',
        error: model.reserveError,
      ),
      ModernSumRow('State', model.stateOf(model.reserveNameController.text) ?? '—'),
      ModernSumRow('Network Fee', networkFeeEstimate),
      const ModernNote('Reserve a name before registering'),
    ],
  );

  Widget _register(BuildContext context) {
    final commitment = model.commitmentController.text.trim();
    final addresses = [
      for (final field in [model.ipv4Controller, model.ipv6Controller])
        if (field.text.trim().isNotEmpty) field.text.trim(),
    ];
    return ModernPanel(
      title: 'Register',
      close: widget.close,
      menuItems: () => _menu(context),
      busy: model.registerLoading,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.registerError case final error?) ModernFormError(error),
          ModernButton(
            'Register',
            loading: model.registerLoading,
            onPressed: () => model.registerBitAsset(widget.page),
          ),
        ],
      ),
      children: [
        _tabs(),
        ModernField(
          controller: model.registerNameController,
          label: 'Plaintext Name',
          hint: 'Enter name to register',
        ),
        ModernSumRow('State', model.stateOf(model.registerNameController.text) ?? '—'),
        const SizedBox(height: 4),
        ModernField(
          controller: model.initialSupplyController,
          label: 'Initial Supply',
          hint: 'Enter initial supply',
          keyboardType: TextInputType.number,
        ),
        const ModernGroupTitle('Optional'),
        ModernRow(
          icon: SailSVGAsset.clipboardPaste,
          title: 'Commitment',
          subtitle: commitment.isEmpty ? null : shortId(commitment),
          onTap: () async => _push(
            context,
            _FieldsPanel(
              title: 'Commitment',
              close: widget.close,
              fields: [
                ModernField(
                  controller: model.commitmentController,
                  label: 'Commitment',
                  hint: '64-character hex Blake3 hash',
                  lines: 3,
                ),
              ],
            ),
          ),
        ),
        ModernRow(
          icon: SailSVGAsset.layers,
          title: 'IPv4 and IPv6 Address',
          subtitle: addresses.join(' · '),
          onTap: () async => _push(
            context,
            _FieldsPanel(
              title: 'IPv4 and IPv6 Address',
              close: widget.close,
              fields: [
                ModernField(controller: model.ipv4Controller, label: 'IPv4 Address', hint: 'Enter IPv4 address'),
                ModernField(controller: model.ipv6Controller, label: 'IPv6 Address', hint: 'Enter IPv6 address'),
              ],
            ),
          ),
        ),
        _keyRow(
          context,
          title: 'Encryption Pubkey',
          icon: SailSVGAsset.shield,
          value: () => model.useEncryptionKey,
          onChanged: model.setUseEncryptionKey,
          pubkey: () => model.encryptionKey,
        ),
        _keyRow(
          context,
          title: 'Signing Pubkey',
          icon: SailSVGAsset.badgeCheck,
          value: () => model.useSigningKey,
          onChanged: model.setUseSigningKey,
          pubkey: () => model.signingKey,
        ),
      ],
    );
  }

  Widget _keyRow(
    BuildContext context, {
    required String title,
    required SailSVGAsset icon,
    required bool Function() value,
    required ValueChanged<bool> onChanged,
    required String? Function() pubkey,
  }) => ModernRow(
    icon: icon,
    title: title,
    trailing: ModernAmount(value() ? 'On' : 'Off', '', chevron: true),
    onTap: () async => ModernPanelStack.of(context).push(
      (_) => PublishKeyPanel(
        title: title,
        icon: icon,
        value: value(),
        onChanged: onChanged,
        keyLabel: title,
        pubkey: pubkey(),
        close: widget.close,
      ),
    ),
  );
}

/// A panel with only fields. The form under it reads them.
class _FieldsPanel extends StatelessWidget {
  final String title;
  final List<Widget> fields;
  final Future<void> Function() close;

  const _FieldsPanel({required this.title, required this.fields, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: title,
    close: close,
    children: [ModernFields(children: fields)],
  );
}

/// The guide that reserves a name, then registers the asset.
class IssuancePanel extends StatelessWidget {
  final AssetIssuanceWizardViewModel model;
  final Future<void> Function() close;

  const IssuancePanel({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => switch (model) {
      _ when model.isSuccess => _done(context),
      _ when model.currentStep == 0 => _name(),
      _ => _asset(context),
    },
  );

  Widget _footer(ModernButton button, {Widget? second}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (model.errorMessage case final error?) ModernFormError(error),
      button,
      if (second != null) ...[const SizedBox(height: 8), second],
    ],
  );

  Widget _name() => ModernPanel(
    title: 'Reserve Name',
    close: close,
    busy: model.isLoading,
    footer: _footer(
      ModernButton(
        'Reserve Name',
        loading: model.isLoading,
        onPressed: model.canReserve ? model.reserveName : null,
      ),
    ),
    children: [
      ModernField(
        controller: model.nameController,
        label: 'Asset Name',
        hint: 'Enter a unique name for your asset',
        detail: 'Choose a memorable name. This will be the plaintext identifier for your asset.',
      ),
      const SizedBox(height: 4),
      ModernSumRow('Reservation Fee', networkFeeEstimate),
      const ModernNote(
        'Step 1: Reserve a unique name for your BitAsset. This creates a commitment '
        'that prevents others from registering the same name. After reservation, '
        'you can proceed to register the asset with its initial supply.',
      ),
    ],
  );

  Widget _asset(BuildContext context) => ModernPanel(
    title: 'Register Asset',
    close: close,
    busy: model.isLoading,
    footer: _footer(
      ModernButton(
        'Register Asset',
        loading: model.isLoading,
        onPressed: model.canRegister ? model.registerAsset : null,
      ),
      second: model.isLoading
          ? null
          : ModernButton('Change the Name', secondary: true, onPressed: () async => model.previousStep()),
    ),
    children: [
      ModernSumRow('Name Reserved', model.nameController.text),
      if (model.reservationTxid case final txid?)
        ModernValueRow('Txid', txid, onTap: () => copyValue(context, 'Txid', txid)),
      ModernField(
        controller: model.supplyController,
        label: 'Initial Supply',
        hint: 'Total number of tokens to create',
        keyboardType: TextInputType.number,
        detail: 'The total supply of tokens. This is the maximum that will ever exist unless you mint more later.',
      ),
      const SizedBox(height: 4),
      ModernSumRow('Registration Fee', networkFeeEstimate),
      ModernGroupTitle(model.showAdvancedOptions ? 'Optional Metadata for Your Asset' : 'Optional'),
      if (!model.showAdvancedOptions)
        ModernRow(
          icon: SailSVGAsset.settings,
          title: 'Advanced Options',
          onTap: () async => model.toggleAdvancedOptions(),
        )
      else
        ModernFields(
          children: [
            ModernField(
              controller: model.commitmentController,
              label: 'Commitment Hash',
              hint: '64-character hex string',
            ),
            ModernField(
              controller: model.encryptionPubkeyController,
              label: 'Encryption Public Key',
              hint: 'Public key for encrypted messages',
            ),
            ModernField(
              controller: model.signingPubkeyController,
              label: 'Signing Public Key',
              hint: 'Public key for signature verification',
            ),
            ModernField(
              controller: model.socketAddrV4Controller,
              label: 'IPv4 Socket Address',
              hint: 'e.g., 192.168.1.1:8080',
            ),
            ModernField(
              controller: model.socketAddrV6Controller,
              label: 'IPv6 Socket Address',
              hint: 'e.g., [::1]:8080',
            ),
          ],
        ),
    ],
  );

  Widget _done(BuildContext context) {
    final txid = model.registrationTxid!;
    return ModernPanel(
      title: 'Create BitAsset',
      close: close,
      footer: ModernButton('Create Another Asset', secondary: true, onPressed: () async => model.reset()),
      children: [
        ModernDone(
          title: 'Asset Created!',
          rows: [
            ModernValueRow('Asset Name', model.nameController.text),
            ModernValueRow('Transaction ID', txid, onTap: () => copyValue(context, 'Transaction ID', txid)),
          ],
        ),
      ],
    );
  }
}
