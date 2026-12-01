import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  test('the Sail dark theme fills panels, pills and icon buttons with a neutral grey', () {
    final fill = SailColor.darkTheme(SailColorScheme.orange).formField;
    final channels = [fill.r, fill.g, fill.b];
    final spread = channels.reduce((a, b) => a > b ? a : b) - channels.reduce((a, b) => a < b ? a : b);

    expect(spread * 255, lessThan(8));
    expect(fill.computeLuminance(), lessThan(0.05));
  });
}
