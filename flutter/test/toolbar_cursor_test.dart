// Unit tests for the toolbar cursor options and the Linux virtual display path.
// Checks that the three cursor toggles (show remote cursor / follow remote
// cursor / follow remote window focus) still exist and still carry the
// Wayland guard, and that the Linux virtual display support lives in Rust.
//
// Run with: dart test/toolbar_cursor_test.dart
// (from the flutter/ directory)

import 'dart:io';

int _passed = 0;
int _failed = 0;

void expect(bool condition, String description) {
  if (condition) {
    _passed++;
    print('  PASS: $description');
  } else {
    _failed++;
    print('  FAIL: $description');
  }
}

void group(String name, void Function() body) {
  print('\n=== $name ===');
  body();
}

void test(String name, void Function() body) {
  print('  [$name]');
  body();
}

void main() {
  final toolbarFile = File('lib/common/widgets/toolbar.dart');
  if (!toolbarFile.existsSync()) {
    print('ERROR: toolbar.dart not found. Run from flutter/ directory.');
    exit(1);
  }
  final toolbarSource = toolbarFile.readAsStringSync();

  // =====================================================================
  // Cursor options keep their Wayland guards
  // =====================================================================

  group('Cursor options keep the Wayland guard', () {
    test('show remote cursor block guards isWayland', () {
      final idx = toolbarSource.indexOf('// show remote cursor');
      expect(idx != -1, '"// show remote cursor" comment exists');

      final blockEnd = toolbarSource.indexOf('{', idx);
      final block = toolbarSource.substring(idx, blockEnd);

      expect(block.contains('isWayland'),
          'show remote cursor condition still guards isWayland');
      expect(block.contains('cursorEmbedded'),
          'show remote cursor still checks cursorEmbedded');
      expect(block.contains('kPeerPlatformAndroid'),
          'show remote cursor still checks Android platform');
    });

    test('follow remote cursor block guards isWayland', () {
      final idx = toolbarSource.indexOf('// follow remote cursor');
      expect(idx != -1, '"// follow remote cursor" comment exists');

      final blockEnd = toolbarSource.indexOf('{', idx);
      final block = toolbarSource.substring(idx, blockEnd);

      expect(block.contains('isWayland'),
          'follow remote cursor condition still guards isWayland');
      expect(block.contains('cursorEmbedded'),
          'follow remote cursor still checks cursorEmbedded');
    });

    test('follow remote window block guards isWayland', () {
      final idx = toolbarSource.indexOf('// follow remote window focus');
      expect(idx != -1, '"// follow remote window focus" comment exists');

      final blockEnd = toolbarSource.indexOf('{', idx);
      final block = toolbarSource.substring(idx, blockEnd);

      expect(block.contains('isWayland'),
          'follow remote window condition still guards isWayland');
      expect(block.contains('cursorEmbedded'),
          'follow remote window still checks cursorEmbedded');
    });
  });

  // =====================================================================
  // Linux virtual display support lives in the Rust backend
  // =====================================================================

  group('Linux virtual display lives in the Rust backend', () {
    test('GNOME/Mutter DisplayConfig is driven from src/platform/linux.rs', () {
      final f = File('../src/platform/linux.rs');
      expect(f.existsSync(), 'src/platform/linux.rs exists');
      final source = f.readAsStringSync();
      expect(source.contains('org.gnome.Mutter.DisplayConfig'),
          'Mutter DisplayConfig D-Bus interface is used');
    });

    test('virtual display manager handles Wayland compositors', () {
      final f = File('../src/virtual_display_manager.rs');
      expect(f.existsSync(), 'src/virtual_display_manager.rs exists');
      final source = f.readAsStringSync();
      expect(source.contains('Mutter'), 'Mutter is handled');
      expect(source.contains('KScreen'), 'KScreen (KDE) is handled');
    });

    test('toolbar keeps isWayland guards for cursor features', () {
      // Wayland cannot warp the cursor, so these guards must stay.
      final lines = toolbarSource.split('\n');
      int waylandCount = 0;
      for (final line in lines) {
        if (line.contains('isWayland') && !line.trimLeft().startsWith('//')) {
          waylandCount++;
        }
      }
      expect(waylandCount >= 3,
          'isWayland guards kept for cursor features, found: $waylandCount');
    });
  });

  // =====================================================================
  // Summary
  // =====================================================================

  print('\n========================================');
  print('Results: $_passed passed, $_failed failed');
  print('========================================');

  if (_failed > 0) {
    exit(1);
  }
}
