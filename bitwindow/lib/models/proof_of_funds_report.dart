/// An error in a proof of funds report or in its creation.
class ProofOfFundsException implements Exception {
  final String message;

  ProofOfFundsException(this.message);

  @override
  String toString() => message;
}

/// One signed coin of a proof of funds report.
class ProofOfFundsEntry {
  final String txid;
  final int vout;
  final String address;
  final String message;
  final String signature;
  final int amountSats;
  final String publicKey;

  const ProofOfFundsEntry({
    required this.txid,
    required this.vout,
    required this.address,
    required this.message,
    required this.signature,
    required this.amountSats,
    required this.publicKey,
  });
}

/// Writes and reads the proof of funds CSV file (RFC 4180).
class ProofOfFundsReport {
  static const columns = ['blockchain', 'txid', 'vout', 'address', 'message', 'signature', 'amount', 'publicKey'];

  static const _satsPerBtc = 100000000;
  static const _maxSats = 21000000 * _satsPerBtc;

  static String encode(List<ProofOfFundsEntry> entries) {
    final buffer = StringBuffer()..write('${columns.join(',')}\r\n');
    for (final e in entries) {
      final fields = [
        'BTC',
        e.txid,
        '${e.vout}',
        e.address,
        e.message,
        e.signature,
        _formatBtc(e.amountSats),
        e.publicKey,
      ];
      buffer.write('${fields.map(_quote).join(',')}\r\n');
    }
    return buffer.toString();
  }

  /// Throws [ProofOfFundsException] with the line number of the first bad row.
  static List<ProofOfFundsEntry> decode(String text) {
    final rows = _parse(text);
    if (rows.isEmpty) {
      throw ProofOfFundsException('The file is empty');
    }
    final header = rows.first.fields;
    if (header.join(',') != columns.join(',')) {
      throw ProofOfFundsException('Line 1 is not the header of a proof of funds report: ${columns.join(',')}');
    }

    final entries = <ProofOfFundsEntry>[];
    for (final row in rows.skip(1)) {
      final f = row.fields;
      if (f.length == 1 && f.first.isEmpty) {
        continue;
      }
      if (f.length != columns.length) {
        throw ProofOfFundsException('Line ${row.line} has ${f.length} fields, but a row has ${columns.length}');
      }
      final vout = int.tryParse(f[2]);
      if (vout == null || vout < 0) {
        throw ProofOfFundsException('Line ${row.line} has an invalid output index "${f[2]}"');
      }
      final amountSats = _parseBtc(f[6]);
      if (amountSats == null) {
        throw ProofOfFundsException('Line ${row.line} has an invalid amount "${f[6]}"');
      }
      entries.add(
        ProofOfFundsEntry(
          txid: f[1],
          vout: vout,
          address: f[3],
          message: f[4],
          signature: f[5],
          amountSats: amountSats,
          publicKey: f[7],
        ),
      );
    }
    if (entries.isEmpty) {
      throw ProofOfFundsException('The report holds no coins');
    }
    return entries;
  }

  static String _formatBtc(int sats) => '${sats ~/ _satsPerBtc}.${(sats % _satsPerBtc).toString().padLeft(8, '0')}';

  static int? _parseBtc(String text) {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,8}))?$').firstMatch(text);
    if (match == null) {
      return null;
    }
    final whole = BigInt.parse(match.group(1)!);
    final fraction = BigInt.parse((match.group(2) ?? '').padRight(8, '0'));
    final sats = whole * BigInt.from(_satsPerBtc) + fraction;
    return sats > BigInt.from(_maxSats) ? null : sats.toInt();
  }

  static String _quote(String field) {
    if (!field.contains(RegExp('[",\r\n]'))) {
      return field;
    }
    return '"${field.replaceAll('"', '""')}"';
  }

  static List<_Row> _parse(String text) {
    final rows = <_Row>[];
    var fields = <String>[];
    final field = StringBuffer();
    var line = 1;
    var rowLine = 1;
    var quoted = false;
    var i = 0;

    void endRow() {
      fields.add(field.toString());
      field.clear();
      rows.add(_Row(rowLine, fields));
      fields = <String>[];
    }

    while (i < text.length) {
      final c = text[i];
      if (quoted) {
        if (c == '"' && i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        if (c == '"') {
          quoted = false;
        } else {
          if (c == '\n') {
            line++;
          }
          field.write(c);
        }
        i++;
        continue;
      }
      switch (c) {
        case '"' when field.isEmpty:
          quoted = true;
        case ',':
          fields.add(field.toString());
          field.clear();
        case '\r' when i + 1 < text.length && text[i + 1] == '\n':
          break;
        case '\n':
          endRow();
          line++;
          rowLine = line;
        default:
          field.write(c);
      }
      i++;
    }
    if (quoted) {
      throw ProofOfFundsException('Line $rowLine has a quote with no end');
    }
    if (field.isNotEmpty || fields.isNotEmpty) {
      endRow();
    }
    return rows;
  }
}

class _Row {
  final int line;
  final List<String> fields;

  _Row(this.line, this.fields);
}
