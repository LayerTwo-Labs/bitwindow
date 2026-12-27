import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The style and the mode of [theme], such as "BitWindow · Light".
String appearanceText(SailThemeData theme) =>
    '${sailBundleFor(theme.style).displayName} · ${theme.isLightMode() ? 'Light' : 'Dark'}';

/// Appearance section shared by every app.
class SettingsAppearance extends StatefulWidget {
  const SettingsAppearance({super.key});

  @override
  State<SettingsAppearance> createState() => _SettingsAppearanceState();
}

class _SettingsAppearanceState extends State<SettingsAppearance> {
  final _settingsProvider = GetIt.I.get<SettingsProvider>();

  @override
  void initState() {
    super.initState();
    _settingsProvider.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    _settingsProvider.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SailSettingsBody(
      children: [
        SailSettingsGroup(
          title: 'Theme',
          children: [
            if (context.sailTheme.isClassic)
              SailSettingsRow(label: _modeLabel, description: _modeDescription, trailing: ToggleThemeButton())
            else
              const _ModeSelect(),
            SailSettingsSelect<SailThemeStyle>(
              label: 'Style',
              description: 'Applies to all clients',
              value: sailBundleForId(_settingsProvider.bitwindowSettings.themeStyle).style,
              options: {for (final bundle in sailThemeBundles.values) bundle.style: bundle.displayName},
              onChanged: (style) async {
                await _settingsProvider.updateThemeStyle(style);
                if (context.mounted) {
                  await SailApp.of(context).loadStyle(style);
                }
              },
            ),
          ],
        ),
        SailSettingsGroup(
          title: 'Text',
          children: [
            SailSettingsSelect<SailFontValues>(
              label: 'Font',
              value: _settingsProvider.font,
              options: {
                SailFontValues.inter: SailTheme.of(context).chrome.sansName,
                SailFontValues.ibmMono: 'IBM Plex Mono',
              },
              onChanged: (font) async {
                await _settingsProvider.updateFont(font);
                if (context.mounted) {
                  await SailApp.of(context).loadFont(font);
                }
              },
            ),
            SailSettingsRow(
              label: 'Size',
              description: 'Scales text across the whole app',
              wideTrailing: true,
              trailing: FontSizeSlider(settingsProvider: _settingsProvider),
            ),
          ],
        ),
        SailSettingsGroup(
          title: 'Amounts',
          children: [
            SailSettingsSelect<BitcoinUnit>(
              label: 'Unit',
              description: 'How the app shows amounts',
              value: _settingsProvider.bitcoinUnit,
              options: {BitcoinUnit.btc: activeTicker.symbol, BitcoinUnit.sats: activeTicker.subunitLabel},
              onChanged: _settingsProvider.updateBitcoinUnit,
            ),
          ],
        ),
      ],
    );
  }
}

const _modeLabel = 'Mode';
const _modeDescription = 'Switch between light and dark';

/// Selects the light mode, the dark mode, or the mode of the system.
class _ModeSelect extends StatefulWidget {
  const _ModeSelect();

  @override
  State<_ModeSelect> createState() => _ModeSelectState();
}

class _ModeSelectState extends State<_ModeSelect> {
  final _settings = GetIt.I.get<ClientSettings>();
  SailThemeValues? _mode;
  SailThemeValues? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = context.sailTheme.type;
    if (shown != _shown) {
      _shown = shown;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final stored = await _settings.getValue(ThemeSetting());
    if (mounted) {
      setState(() => _mode = stored.value);
    }
  }

  Future<void> _select(SailThemeValues mode) async {
    final app = SailApp.of(context);
    setState(() => _mode = mode);
    await _settings.setValue(ThemeSetting().withValue(mode));
    await app.loadTheme(mode);
  }

  @override
  Widget build(BuildContext context) => SailSettingsSelect<SailThemeValues>(
    label: _modeLabel,
    description: _modeDescription,
    value: _mode,
    options: const {
      SailThemeValues.light: 'Light',
      SailThemeValues.dark: 'Dark',
      SailThemeValues.system: 'System',
    },
    onChanged: _select,
  );
}
