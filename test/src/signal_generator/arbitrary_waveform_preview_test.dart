import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/widgets/arbitrary_waveform_preview.dart';

void main() {
  test('grid cells are square for the dialog aspect ratio', () {
    const size = Size(688, 140);
    final columns = arbPreviewVerticalDivisions(size);
    final cellWidth = size.width / columns;
    const cellHeight = 140.0 / 4;
    expect((cellWidth - cellHeight).abs(), lessThan(1.0));
  });

  test('typical widths use the expected number of columns', () {
    expect(arbPreviewVerticalDivisions(const Size(688, 140)), 20);
    expect(arbPreviewVerticalDivisions(const Size(320, 140)), 9);
  });

  test('degenerate sizes return at least one division', () {
    expect(arbPreviewVerticalDivisions(Size.zero), 1);
    expect(arbPreviewVerticalDivisions(const Size(0, 140)), 1);
  });
}
