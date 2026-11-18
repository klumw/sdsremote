import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/models.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_coordinator.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_launcher.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';

import 'fake_jds6600_transport.dart';

class _FakeHandle implements MultiWindowHandle {
  _FakeHandle(this.windowId, this.arguments);

  @override
  final String windowId;

  @override
  final String arguments;

  Map<String, dynamic>? lastState;

  @override
  Future<void> show() async {}

  @override
  Future<void> focus() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> invoke(String method, [Map<String, dynamic>? arguments]) async {
    if (method == 'state') lastState = arguments;
  }
}

class _FakeBackend implements MultiWindowBackend {
  final List<_FakeHandle> windows = <_FakeHandle>[];
  final StreamController<void> _changes = StreamController<void>.broadcast();
  int createCount = 0;

  @override
  Stream<void> get windowChanges => _changes.stream;

  @override
  Future<List<MultiWindowHandle>> listWindows() async =>
      List<MultiWindowHandle>.of(windows);

  @override
  Future<MultiWindowHandle> createWindow(String arguments) async {
    createCount++;
    final handle = _FakeHandle('win-$createCount', arguments);
    windows.add(handle);
    _changes.add(null);
    return handle;
  }

  Future<void> dispose() => _changes.close();
}

Future<void> _settle() async {
  for (var index = 0; index < 8; index++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pushes the new family snapshot after a service replacement', () async {
    final backend = _FakeBackend();
    final first = SignalGeneratorService(
      transportFactory: (_) => FakeJds6600Transport(),
      pollInterval: Duration.zero,
    );
    var service = first;
    var family = SiggenFamily.jds6600;
    final coordinator = SigGenWindowCoordinator(
      readService: () => service,
      readFamily: () => family,
      canMutate: () => true,
      canOpen: () => true,
      isBodeRunning: () => false,
      onOpenChanged: (_) {},
      backend: backend,
    );

    coordinator.ensureSupport();
    await coordinator.openOrFocus();
    await _settle();

    final handle = backend.windows.single;
    expect(handle.lastState?['generator']['family'], 'jds6600');

    final second = SignalGeneratorService(
      transportFactory: (_) => FakeJds6600Transport(),
      pollInterval: Duration.zero,
    );
    service = second;
    family = SiggenFamily.fy6900;
    coordinator.ensureSupport();
    await _settle();

    expect(handle.lastState?['generator']['family'], 'fy6900');
    expect(handle.lastState?['generator']['connected'], isFalse);

    coordinator.disposeSupport(closeWindow: true);
    coordinator.disposeServer();
    await first.shutdown();
    await second.shutdown();
    await backend.dispose();
  });
}
