import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

enum CovenantOpcode { ctv, cat }

/// What the enforcer does with a covenant opcode. There is no wallet flow
/// for these yet; the vault uses OP_CTV under the hood.
class CovenantTab extends StatelessWidget {
  final CovenantOpcode opcode;

  const CovenantTab({super.key, required this.opcode});

  @override
  Widget build(BuildContext context) {
    final (title, bip, byte, summary, rules) = switch (opcode) {
      CovenantOpcode.ctv => (
        'OP_CHECKTEMPLATEVERIFY',
        'BIP 119',
        '0xfd',
        'Locks a coin to a spending transaction fixed in advance: the outputs, '
            'the sequence numbers and the input count are hashed into the script.',
        [
          'The top stack element must be the 32-byte DefaultCheckTemplateVerifyHash of the spending transaction.',
          'The hash is checked in place and not popped, matching the BIP 119 NOP semantics.',
          'The vault uses it: a triggered withdrawal commits to its final destination.',
        ],
      ),
      CovenantOpcode.cat => (
        'OP_CAT',
        'BIP 347',
        '0xfe',
        'Concatenates the top two stack elements. With the signature opcodes it '
            'lets a script inspect the transaction it is in.',
        [
          'Fails if the result is longer than 520 bytes.',
          'Enforced inside Taproot v1 script-path leaves; a stock node treats the opcode as OP_SUCCESS.',
          'No wallet flow uses it yet.',
        ],
      ),
    };
    return SailCard(
      title: title,
      subtitle: '$bip, tapscript opcode $byte. Enforced by the BIP360+ enforcer from its activation height.',
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        children: [
          SailText.primary13(summary, overflow: TextOverflow.visible),
          for (final rule in rules) SailText.secondary13('• $rule'),
        ],
      ),
    );
  }
}
