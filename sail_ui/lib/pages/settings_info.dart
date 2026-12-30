import 'dart:io';

import 'package:auto_updater/auto_updater.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// About/version section shared by all apps; pass the app's AppVersion fields.
class SettingsInfo extends StatefulWidget {
  final String appName;
  final String versionString;
  final String buildDate;
  final String commitFull;
  final String applicationName;

  const SettingsInfo({
    super.key,
    required this.appName,
    required this.versionString,
    required this.buildDate,
    required this.commitFull,
    required this.applicationName,
  });

  @override
  State<SettingsInfo> createState() => _SettingsInfoState();
}

class _SettingsInfoState extends State<SettingsInfo> {
  UpdateProvider get _updateProvider => GetIt.I.get<UpdateProvider>();

  @override
  void initState() {
    super.initState();
    _updateProvider.addListener(_onUpdateProviderChanged);
  }

  @override
  void dispose() {
    _updateProvider.removeListener(_onUpdateProviderChanged);
    super.dispose();
  }

  void _onUpdateProviderChanged() {
    setState(() {});
  }

  Future<void> _checkForUpdates() async {
    if (Platform.isLinux) {
      await _updateProvider.checkNow();
    } else {
      await autoUpdater.checkForUpdates();
    }
  }

  Future<void> _performUpdate() async {
    if (!Platform.isLinux) {
      return;
    }

    final title = 'Update ${widget.appName}?';
    final text =
        'The application will download and install version ${_updateProvider.latestVersion}, then restart automatically.';
    final confirmed = context.sailTheme.isClassic
        ? await showThemedDialog<bool>(
            context: context,
            builder: (context) => SailAlertCard(
              title: title,
              subtitle: text,
              onConfirm: () async => Navigator.of(context).pop(true),
            ),
          )
        : await confirmInPanel(context, title: title, text: text, action: 'Confirm');

    if (confirmed != true) {
      return;
    }

    try {
      await _updateProvider.performUpdate();
    } catch (e) {
      if (mounted) {
        showSailToast(
          context,
          'Update failed: $e',
          variant: SailToastVariant.destructive,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final checking = _updateProvider.checking || _updateProvider.updating;
    final canInstall = _updateProvider.updateAvailable && Platform.isLinux;
    const check = 'Check for Updates';
    const install = 'Install';

    return SailSettingsBody(
      children: [
        SailSettingsGroup(
          title: 'Build',
          children: [
            SailSettingsFact(label: 'Application', value: widget.applicationName),
            SailSettingsFact(label: 'Version', value: widget.versionString),
            SailSettingsFact(label: 'Build Date', value: widget.buildDate),
            SailSettingsFact(label: 'Commit', value: widget.commitFull),
          ],
        ),
        SailSettingsGroup(
          title: 'Updates',
          children: [
            SailSettingsRow(
              label: 'Application Updates',
              description:
                  _updateProvider.errorMessage ??
                  (_updateProvider.updateAvailable
                      ? 'Update available: v${_updateProvider.latestVersion}'
                      : 'You are on the newest version'),
              descriptionColor: _updateProvider.errorMessage != null ? theme.colors.error : null,
              trailing: !theme.isClassic
                  ? null
                  : SailRow(
                      spacing: SailStyleValues.padding08,
                      children: [
                        SailButton(
                          label: check,
                          small: true,
                          variant: ButtonVariant.secondary,
                          loading: checking,
                          onPressed: _checkForUpdates,
                        ),
                        if (canInstall) SailButton(label: install, small: true, onPressed: _performUpdate),
                      ],
                    ),
              child: theme.isClassic
                  ? null
                  : ModernFieldPair(
                      children: [
                        ModernButton(check, secondary: true, loading: checking, onPressed: _checkForUpdates),
                        if (canInstall)
                          ModernTaskButton(install, onPressed: _updateProvider.updating ? null : _performUpdate),
                      ],
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
