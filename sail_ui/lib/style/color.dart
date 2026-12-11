import 'package:flutter/material.dart';

class SailColor {
  final Color background;
  final Color backgroundSecondary;
  final Color backgroundActionModal;
  final Color popoverBackground;

  final Color formField;
  final Color border;
  final Color divider;
  final Color shadow;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color textHint;
  final Color primary;
  final Color icon;
  final Color iconHighlighted;
  final Color error;
  final Color success;
  final Color info;
  final Color warning;
  final Color warningLight;
  final Color orange;
  final Color orangeLight;
  final Color disabledBackground;

  // Categorical series colors for charts and analytics
  final List<Color> chartPalette;

  final Color actionHeader;
  final Color chip;

  // Button-specific colors
  final Color primaryButtonBackground;
  final Color primaryButtonText;
  final Color primaryButtonHover;

  final Color secondaryButtonBackground;
  final Color secondaryButtonText;
  final Color secondaryButtonHover;

  final Color destructiveButtonBackground;
  final Color destructiveButtonText;
  final Color destructiveButtonHover;

  final Color outlineButtonText;
  final Color outlineButtonBorder;
  final Color outlineButtonHover;

  final Color ghostButtonText;
  final Color ghostButtonHover;

  final Color linkButtonText;

  final Color activeNavText;
  final Color inactiveNavText;
  final Color inactiveSubNavText;

  final Color avatarBackground;

  SailColor({
    required this.background,
    required this.backgroundSecondary,
    required this.backgroundActionModal,
    required this.popoverBackground,
    required this.formField,
    required this.border,
    required this.divider,
    required this.shadow,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.textHint,
    required this.primary,
    required this.iconHighlighted,
    required this.icon,
    required this.error,
    required this.success,
    required this.info,
    required this.warning,
    required this.warningLight,
    required this.chartPalette,
    required this.orange,
    required this.orangeLight,
    required this.actionHeader,
    required this.chip,
    required this.disabledBackground,
    required this.primaryButtonBackground,
    required this.primaryButtonText,
    required this.primaryButtonHover,
    required this.secondaryButtonBackground,
    required this.secondaryButtonText,
    required this.secondaryButtonHover,
    required this.destructiveButtonBackground,
    required this.destructiveButtonText,
    required this.destructiveButtonHover,
    required this.outlineButtonText,
    required this.outlineButtonBorder,
    required this.outlineButtonHover,
    required this.ghostButtonText,
    required this.ghostButtonHover,
    required this.linkButtonText,
    required this.activeNavText,
    required this.inactiveNavText,
    required this.inactiveSubNavText,
    required this.avatarBackground,
  });
}
