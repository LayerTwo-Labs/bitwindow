import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The dropdown items of [options], each with the colour dot of its network.
List<SailDropdownItem<String>> networkDropdownItems(
  BitcoinConfProvider conf,
  List<NetworkOption> options, {
  String Function(NetworkOption option)? label,
}) => [
  for (final option in options)
    SailDropdownItem<String>(
      value: option.id,
      child: NetworkOptionLabel(
        name: label?.call(option) ?? option.displayName,
        color: conf.networkFromOption(option).toColor(),
      ),
    ),
];

/// A network name after the colour dot of the network.
class NetworkOptionLabel extends StatelessWidget {
  final String name;
  final Color? color;

  const NetworkOptionLabel({super.key, required this.name, this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: SailStyleValues.padding08,
      children: [
        if (color != null)
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        Flexible(child: SailText.primary13(name, maxLines: 1)),
      ],
    );
  }
}
