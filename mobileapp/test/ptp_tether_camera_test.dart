import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobileapp/core/platform/live_camera_capture.dart';
import 'package:mobileapp/core/platform/otg_file_picker.dart';
import 'package:mobileapp/core/platform/ptp_tether_camera.dart';
import 'package:mobileapp/core/platform/ptp_tether_codec.dart';
import 'package:mobileapp/core/platform/ptp_tether_link.dart';
import 'package:mobileapp/core/platform/usb_camera_mode_advisor.dart';

void main() {
  for (final entry in [
    (0x25fb, 0x0179, 'PENTAX K-1', 'NEW.PEF'),
    (0x25fb, 0x210f, 'RICOH GR III', 'NEW.DNG'),
    (0x05ca, 0x0325, 'RICOH Caplio GX', 'NEW.JPG'),
    (0x2756, 0x0002, 'Hasselblad X1D', 'NEW.3FR'),
    (0x2756, 0x0002, 'Hasselblad X1D', 'NEW.FFF'),
    (0x22db, 0x000c, 'Phase One IQ4', 'NEW.IIQ'),
    (0x22db, 0x000d, 'Phase One IQ4', 'NEW.IIQ'),
  ]) {
    test(
      'Standard PTP adapter ${entry.$3} / ${entry.$4} / ${entry.$2} receives a new shot and preserves originals',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = entry.$1
          ..productId = entry.$2
          ..model = entry.$3
          ..additionalOperations.add(0x100e);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('new-family');
          await link.dispose();
        });
        link.addCard(10, const _Photo('OLD.JPG', 24));
        final session = await camera.start('new-family');
        expect(session.baselineCount, 1);
        expect(await camera.pending('new-family'), isEmpty);
        link.addCard(11, _Photo(entry.$4, 32));
        final shot = (await camera.pending('new-family')).single;
        expect(shot.name, entry.$4);
        await camera.download('new-family', shot.id);
        await camera.acknowledge('new-family', [shot.id]);
        expect(link.downloads.single.handle, 11);
        expect(await camera.pending('new-family'), isEmpty);
        expect(
          link.calls.every(
            (c) => const {
              0x1001,
              0x1004,
              0x1007,
              0x1008,
              0x1009,
              0x101b,
            }.contains(c.opcode),
          ),
          isTrue,
        );
        _expectNoCaptureOrLock(link);
      },
    );
  }

  for (final entry in [(0x0a17, 0x00f7), (0x25fb, 0x0179), (0x05ca, 0x0325)]) {
    test('PTP file import alone is insufficient for ${entry.$1}', () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = entry.$1
        ..productId = entry.$2;
      final camera = _transport(link, delay: (_) async {});
      addTearDown(link.dispose);
      await expectLater(
        camera.start('import-only'),
        _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
      );
      expect(link.calls.any((call) => call.opcode == 0x1007), isTrue);
      expect(link.calls.any((call) => call.opcode == 0x100e), isFalse);
      expect(link.closed, ['import-only']);
      _expectNoCaptureOrLock(link);
    });
  }

  for (final entry in [
    (0x2756, 0x0002, 'Hasselblad X1D', 'SHOT.3FR'),
    (0x22db, 0x000c, 'Phase One IQ4', 'SHOT.IIQ'),
    (0x22db, 0x000d, 'Phase One IQ4', 'SHOT.IIQ'),
  ]) {
    test(
      'Medium-format ${entry.$3} proves a new card shot without control commands',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = entry.$1
          ..productId = entry.$2
          ..model = entry.$3;
        link.addCard(1, const _Photo('OLD.JPG', 24));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, _Photo(entry.$4, 32));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('medium-probe');
          await link.dispose();
        });
        final session = await camera.start('medium-probe');
        expect(session.baselineCount, 1);
        expect(session.message, contains('read-only PTP test'));
        expect(session.physicalShutter, 'unknown');
        final shot = (await camera.pending('medium-probe')).single;
        expect(shot.name, entry.$4);
        await camera.download('medium-probe', shot.id);
        await camera.acknowledge('medium-probe', [shot.id]);
        link.addCard(3, const _Photo('NEXT.JPG', 48));
        expect((await camera.pending('medium-probe')).single.name, 'NEXT.JPG');
        expect(link.calls.every((c) => c.opcode < 0x2000), isTrue);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Medium-format ${entry.$3} rejects stale photos and virtual previews',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = entry.$1
          ..productId = entry.$2
          ..model = entry.$3;
        link.addCard(1, const _Photo('OLD.JPG', 24));
        var attempts = 0;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) &&
                ++attempts == 1) {
              link.addCard(
                2,
                const _Photo('PREVIEW.JPG', 24, storage: 0x80000001),
              );
            }
          },
        );
        addTearDown(link.dispose);
        await expectLater(
          camera.start('medium-no-shot'),
          _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
        );
        expect(attempts, 20);
        expect(link.closed, ['medium-no-shot']);
        expect(link.downloads, isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test('Medium-format ${entry.$3} refuses a card replacement', () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = entry.$1
        ..productId = entry.$2
        ..model = entry.$3;
      final camera = _transport(
        link,
        delay: (duration) async {
          if (duration == const Duration(milliseconds: 750)) {
            link.storages.clear();
            link.addCard(
              2,
              _Photo(entry.$4, 32, storage: 0x20001),
              storage: 0x20001,
            );
          }
        },
      );
      addTearDown(link.dispose);
      await expectLater(
        camera.start('medium-card-change'),
        _error('CAMERA_STORAGE_CHANGED'),
      );
      expect(link.downloads, isEmpty);
      expect(link.closed, ['medium-card-change']);
    });
  }

  for (final pid in [0x0003, 0x000b, 0xffff]) {
    test(
      'Phase One rejects non-PTP product $pid despite shutter hint',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = 0x22db
          ..productId = pid
          ..physicalShutter = 'supported';
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('iqp-only'),
          _error('TETHER_CAMERA_UNSUPPORTED'),
        );
        expect(link.calls.map((c) => c.opcode), [0x1001]);
      },
    );
  }

  for (final vendor in [0x25fb, 0x2756, 0x22db]) {
    test(
      'New standard adapters ignore RAM-only preview storage: $vendor',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = vendor
          ..productId = 0x000c
          ..physicalShutter = 'supported'
          ..storages.clear()
          ..addCard(
            9,
            const _Photo('PREVIEW.JPG', 24, storage: 0x80000001),
            storage: 0x80000001,
          );
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('virtual-only'),
          _error('TETHER_CARD_RECORDING_REQUIRED'),
        );
        expect(link.calls.where((c) => c.opcode == 0x1007), isEmpty);
      },
    );
  }

  test(
    'Leica card removal closes the vendor session without deleting originals',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1a98
        ..additionalOperations.addAll([0x9005, 0x9006, 0x100e]);
      final camera = _transport(link);
      addTearDown(link.dispose);
      await camera.start('leica-card-removed');
      link.eventsController.add({
        'sessionId': 'leica-card-removed',
        'type': 'ptpEvent',
        'data': _usbEvent(0x4005, 1),
      });
      await camera.stop('leica-card-removed');
      expect(link.leicaOpened, isFalse);
      expect(link.calls.last.opcode, 0x9006);
    },
  );

  test(
    'Sigma standard shooting capabilities permit read-only receiving on Android',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1003
        ..additionalOperations.add(0x100e);
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('sigma-std');
        await link.dispose();
      });
      final session = await camera.start('sigma-std');
      expect(session.physicalShutter, 'unknown');
      link.addCard(7, const _Photo('NEW.DNG', 24));
      final shot = (await camera.pending('sigma-std')).single;
      expect(shot.name, 'NEW.DNG');
      expect(link.calls.every((c) => c.opcode < 0x2000), isTrue);
    },
  );

  for (final vendor in [0x1a98, 0x1003]) {
    test('PTP-only $vendor refuses a virtual store without a card', () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = vendor
        ..physicalShutter = 'supported'
        ..storages.clear()
        ..addCard(
          7,
          const _Photo('PREVIEW.JPG', 24, storage: 0x80000001),
          storage: 0x80000001,
        );
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(
        camera.start('virtual'),
        _error('TETHER_CARD_RECORDING_REQUIRED'),
      );
      expect(link.calls.where((c) => c.opcode == 0x1007), isEmpty);
      expect(link.downloads, isEmpty);
    });
  }

  test(
    'Leica opens its vendor session, refreshes capabilities and transfers physical shots',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1a98
        ..model = 'LEICA Q3'
        ..additionalOperations.addAll([0x9005, 0x9006, 0x100e])
        ..unavailableOperations.addAll([0x1004, 0x1007, 0x1008, 0x1009])
        ..leicaStorageAfterOpen = true;
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('leica');
        await link.dispose();
      });
      link.addCard(1, const _Photo('OLD.DNG', 24));
      final session = await camera.start('leica');
      expect(session.baselineCount, 1);
      expect(link.calls.take(3).map((c) => c.opcode), [0x1001, 0x9005, 0x1001]);
      link.addCard(2, const _Photo('NEW.DNG', 32));
      final shot = (await camera.pending('leica')).single;
      expect(shot.name, 'NEW.DNG');
      await camera.download('leica', shot.id);
      await camera.acknowledge('leica', [shot.id]);
      expect(await camera.pending('leica'), isEmpty);
      await camera.stop('leica');
      expect(link.leicaOpened, isFalse);
      expect(link.calls.last.opcode, 0x9006);
      _expectNoCaptureOrLock(link);
    },
  );

  test(
    'Leica standard PTP requires shooting evidence and never guesses vendor commands',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1a98
        ..model = 'LEICA M9'
        ..additionalOperations.add(0x100e);
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('leica-std');
        await link.dispose();
      });
      await camera.start('leica-std');
      link.addCard(3, const _Photo('NEW.JPG', 24));
      expect((await camera.pending('leica-std')).single.name, 'NEW.JPG');
      await camera.stop('leica-std');
      expect(
        link.calls.where((c) => c.opcode == 0x9005 || c.opcode == 0x9006),
        isEmpty,
      );
    },
  );

  test(
    'Leica incomplete vendor handshake falls back to passive standard PTP',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1a98
        ..additionalOperations.add(0x9005);
      final camera = _transport(link, delay: (_) async {});
      addTearDown(link.dispose);
      await expectLater(
        camera.start('leica-half'),
        _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
      );
      expect(link.calls.any((call) => call.opcode == 0x9005), isFalse);
      expect(link.calls.any((call) => call.opcode == 0x9006), isFalse);
      expect(link.calls.any((call) => call.opcode == 0x1007), isTrue);
      expect(link.closed, ['leica-half']);
    },
  );

  test(
    'Leica missing post-open card storage still releases vendor session',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1a98
        ..additionalOperations.addAll([0x9005, 0x9006, 0x100e])
        ..storages.clear();
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(
        camera.start('leica-no-card'),
        _error('TETHER_CARD_RECORDING_REQUIRED'),
      );
      expect(link.leicaOpened, isFalse);
      expect(link.calls.last.opcode, 0x9006);
      expect(link.closed, ['leica-no-card']);
    },
  );

  test('Leica failed vendor close reports an error and closes USB', () async {
    final link = _CameraLink(_Brand.unknown)
      ..vendorIdOverride = 0x1a98
      ..additionalOperations.addAll([0x9005, 0x9006, 0x100e])
      ..leicaCloseRejection = 0x2002;
    final camera = _transport(link);
    addTearDown(link.dispose);
    await camera.start('leica-close');
    await expectLater(
      camera.stop('leica-close'),
      _error('TETHER_RELEASE_INCOMPLETE'),
    );
    expect(link.closed, ['leica-close']);
  });

  test(
    'Sigma fp control protocol is never initialized by passive receiver',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1003
        ..model = 'SIGMA fp L'
        ..additionalOperations.addAll([0x9035, 0x901b, 0x901c, 0x100e]);
      final camera = _transport(link, delay: (_) async {});
      addTearDown(link.dispose);
      await expectLater(
        camera.start('sigma-locked'),
        _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
      );
      expect(link.calls.any((call) => call.opcode == 0x9035), isFalse);
      expect(link.calls.any((call) => call.opcode == 0x1007), isTrue);
      expect(link.closed, ['sigma-locked']);
      _expectNoCaptureOrLock(link);
    },
  );

  for (final model in ['SIGMA fp', 'SIGMA fp L']) {
    test(
      '$model passive test detects a fresh shot without vendor initialization',
      () async {
        final link = _CameraLink(_Brand.unknown)
          ..vendorIdOverride = 0x1003
          ..model = model
          ..additionalOperations.addAll([0x9035, 0x902f, 0x902c, 0x9015]);
        link.addCard(1, const _Photo('OLD.DNG', 24));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('TEST.DNG', 32));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('sigma-passive');
          await link.dispose();
        });
        final session = await camera.start('sigma-passive');
        expect(prompted, isTrue);
        expect(session.baselineCount, 1);
        expect(session.physicalShutter, 'unknown');
        expect(session.message, contains('passive test'));
        final testShot = (await camera.pending('sigma-passive')).single;
        expect(testShot.name, 'TEST.DNG');
        await camera.download('sigma-passive', testShot.id);
        await camera.acknowledge('sigma-passive', [testShot.id]);
        link.addCard(3, const _Photo('NEXT.JPG', 48));
        expect((await camera.pending('sigma-passive')).single.name, 'NEXT.JPG');
        expect(link.calls.every((c) => c.opcode < 0x2000), isTrue);
        _expectNoCaptureOrLock(link);
      },
    );
  }

  test(
    'Sigma passive test cannot succeed from old photos or a virtual preview',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1003
        ..model = 'SIGMA fp L'
        ..additionalOperations.addAll([0x9035, 0x902f, 0x902c, 0x9015]);
      link.addCard(1, const _Photo('OLD.DNG', 24));
      var attempts = 0;
      final camera = _transport(
        link,
        delay: (duration) async {
          if (duration == const Duration(milliseconds: 750) &&
              ++attempts == 1) {
            link.addCard(
              2,
              const _Photo('PREVIEW.JPG', 24, storage: 0x80000001),
            );
          }
        },
      );
      addTearDown(link.dispose);
      await expectLater(
        camera.start('sigma-no-shot'),
        _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
      );
      expect(attempts, 20);
      expect(link.downloads, isEmpty);
      expect(link.closed, ['sigma-no-shot']);
      expect(link.calls.every((c) => c.opcode < 0x2000), isTrue);
    },
  );

  test('Sigma passive test refuses a replaced memory card', () async {
    final link = _CameraLink(_Brand.unknown)
      ..vendorIdOverride = 0x1003
      ..model = 'SIGMA fp'
      ..additionalOperations.addAll([0x9035, 0x902f, 0x902c, 0x9015]);
    link.addCard(1, const _Photo('OLD.DNG', 24));
    final camera = _transport(
      link,
      delay: (duration) async {
        if (duration == const Duration(milliseconds: 750)) {
          link.storages.clear();
          link.addCard(
            2,
            const _Photo('OTHER.DNG', 24, storage: 0x20001),
            storage: 0x20001,
          );
        }
      },
    );
    addTearDown(link.dispose);
    await expectLater(
      camera.start('sigma-card-change'),
      _error('CAMERA_STORAGE_CHANGED'),
    );
    expect(link.downloads, isEmpty);
    expect(link.closed, ['sigma-card-change']);
  });

  test(
    'Sigma confirmed standard PTP receives card photos without vendor writes',
    () async {
      final link = _CameraLink(_Brand.unknown)
        ..vendorIdOverride = 0x1003
        ..physicalShutter = 'supported';
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('sigma');
        await link.dispose();
      });
      await camera.start('sigma');
      link.addCard(4, const _Photo('SIGMA.DNG', 32));
      final shot = (await camera.pending('sigma')).single;
      await camera.download('sigma', shot.id);
      await camera.acknowledge('sigma', [shot.id]);
      expect(link.calls.every((c) => c.opcode < 0x2000), isTrue);
      expect(await camera.pending('sigma'), isEmpty);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'unverified USB identity closes with brand guidance before any vendor command',
    () async {
      final link = _CameraLink(_Brand.canon)..vendorIdOverride = 0x1234;
      final camera = _transport(link);
      addTearDown(link.dispose);
      try {
        await camera.start('unverified-identity');
        fail('An unknown USB identity must not inherit Canon control commands');
      } on PlatformException catch (error) {
        expect(error.code, 'PTP_SHOOTING_COMMAND_BLOCKED');
        expect(
          UsbShootingModeAdvice.fromFailure(error)?.nextSteps,
          contains('Photo Import/Remote Control'),
        );
      }
      expect(
        link.calls.map((call) => call.opcode),
        everyElement(lessThan(0x9000)),
      );
      expect(link.closed, ['unverified-identity']);
      expect(link.downloads, isEmpty);
    },
  );

  test(
    'native policy rejection cancels vendor polling and releases USB',
    () async {
      final link = _CameraLink(_Brand.sony);
      final camera = PtpTetherCameraTransport(
        link: link,
        eventPollInterval: const Duration(milliseconds: 25),
        stopGracePeriod: const Duration(milliseconds: 5),
        stagedFileExists: (_) async => true,
      );
      final disconnected = Completer<LiveCameraEvent>();
      final events = camera.eventsForSession('policy').listen((event) {
        if (event.type == 'disconnected' && !disconnected.isCompleted) {
          disconnected.complete(event);
        }
      });
      addTearDown(() async {
        await camera.stop('policy');
        await events.cancel();
        await link.dispose();
      });
      await camera.start('policy');
      link.nativeCommandFailure = PlatformException(
        code: 'PTP_SHOOTING_COMMAND_BLOCKED',
      );
      final event = await disconnected.future.timeout(
        const Duration(seconds: 3),
      );
      expect(event.code, 'PTP_SHOOTING_COMMAND_BLOCKED');
      await camera.stop('policy');
      expect(link.closed, ['policy']);
      final calls = link.calls.length;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(link.calls.length, calls);
      expect(link.downloads, isEmpty);
    },
  );

  test(
    'live USB polls new photos within the one-second cadence without shutter events',
    () async {
      final link = _CameraLink(_Brand.nikon);
      final transport = PtpTetherCameraTransport(
        link: link,
        stopGracePeriod: const Duration(milliseconds: 5),
        stagedFileExists: (_) async => true,
      );
      final received = Completer<String>();
      final capture = LiveCameraCapture(transport: transport, onUpdate: (_) {});
      addTearDown(() async {
        await capture.stop(notify: false);
        await link.dispose();
      });

      expect(transport.cardScanInterval, const Duration(seconds: 1));
      expect(capture.pollInterval, const Duration(milliseconds: 500));
      await capture.start(
        save: (file, _) async {
          if (!received.isCompleted) received.complete(file.name);
        },
      );
      // No PTP ObjectAdded event, catalog hint, or explicit receiver.poll().
      link.addCard(31, const _Photo('NO_EVENT.JPG', 32));
      final savedName = await received.future.timeout(
        const Duration(seconds: 8),
      );
      expect(savedName, 'NO_EVENT.JPG');
      expect(link.downloads.map((item) => item.handle), [31]);
      // The save callback resolves before its asynchronous native ACK.
      for (var i = 0; i < 20 && link.acknowledgements.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(link.acknowledgements, hasLength(1));
      _expectNoCaptureOrLock(link);
    },
  );

  for (final brand in [_Brand.panasonic, _Brand.olympus]) {
    test(
      '${brand.name} receives a shot on the real one-second timer without events',
      () async {
        final link = _CameraLink(brand);
        final transport = PtpTetherCameraTransport(
          link: link,
          stagedFileExists: (_) async => true,
        );
        final received = Completer<String>();
        final capture = LiveCameraCapture(
          transport: transport,
          onUpdate: (_) {},
        );
        addTearDown(() async {
          await capture.stop(notify: false);
          await link.dispose();
        });
        await capture.start(
          save: (file, _) async {
            if (!received.isCompleted) received.complete(file.name);
          },
        );
        link.addCard(31, const _Photo('NO_EVENT.JPG', 32));
        expect(
          await received.future.timeout(const Duration(seconds: 8)),
          'NO_EVENT.JPG',
        );
        expect(link.downloads.map((item) => item.handle), [31]);
        _expectNoCaptureOrLock(link);
      },
    );
  }

  test(
    'fast polling backs off while the camera is saving a physical shot',
    () async {
      final link = _CameraLink(_Brand.nikon);
      var now = DateTime.utc(2026, 11, 7);
      final camera = _transport(link, now: () => now);
      addTearDown(() async {
        await camera.stop('busy');
        await link.dispose();
      });
      await camera.start('busy');
      link.addCard(91, const _Photo('AFTER_BUSY.JPG', 32));
      link.busyStorageResponses = 2;
      expect(await camera.pending('busy'), isEmpty);
      final first = link.calls.length;
      for (var i = 0; i < 10; i++) {
        expect(await camera.pending('busy'), isEmpty);
      }
      expect(link.calls.length, first);
      now = now.add(const Duration(milliseconds: 500));
      expect(await camera.pending('busy'), isEmpty);
      final second = link.calls.length;
      now = now.add(const Duration(milliseconds: 500));
      expect(await camera.pending('busy'), isEmpty);
      expect(link.calls.length, second);
      now = now.add(const Duration(milliseconds: 500));
      expect((await camera.pending('busy')).single.name, 'AFTER_BUSY.JPG');
      _expectNoCaptureOrLock(link);
    },
  );

  test(
    'large card uses slower read-only polling without requiring events',
    () async {
      final link = _CameraLink(_Brand.nikon);
      for (var handle = 1; handle <= 1100; handle++) {
        link.addCard(handle, _Photo('OLD_$handle.JPG', 32));
      }
      var now = DateTime.utc(2026, 11, 6);
      final transport = PtpTetherCameraTransport(
        link: link,
        cardScanInterval: const Duration(seconds: 1),
        eventPollInterval: const Duration(days: 1),
        now: () => now,
        stopGracePeriod: const Duration(milliseconds: 5),
      );
      addTearDown(() async {
        await transport.stop('large-card');
        await link.dispose();
      });

      final session = await transport.start('large-card');
      expect(session.baselineCount, 1100);
      expect(session.message, contains('every 3 second(s)'));
      expect(await transport.pending('large-card'), isEmpty);
      final initialScans = link.calls
          .where((call) => call.opcode == 0x1007)
          .length;
      expect(initialScans, 1);

      // Reading a large object list on *every* timer tick can compete with
      // the physical shutter. No card list is re-enumerated before 3 seconds.
      for (var i = 0; i < 10; i++) {
        expect(await transport.pending('large-card'), isEmpty);
      }
      link.addCard(1101, const _Photo('AFTER_SHUTTER.JPG', 36));
      now = now.add(const Duration(seconds: 2));
      expect(await transport.pending('large-card'), isEmpty);
      expect(
        link.calls.where((call) => call.opcode == 0x1007).length,
        initialScans,
      );

      now = now.add(const Duration(seconds: 1));
      final received = await transport.pending('large-card');
      expect(received.map((photo) => photo.name), ['AFTER_SHUTTER.JPG']);
      expect(
        link.calls.where((call) => call.opcode == 0x1007).length,
        initialScans + 1,
      );
      await transport.download('large-card', received.single.id);
      await transport.acknowledge('large-card', [received.single.id]);
      _expectNoCaptureOrLock(link);
    },
  );

  test(
    'Sony receives a new physical shot by polling without any event',
    () async {
      final link = _CameraLink(_Brand.sony);
      final transport = PtpTetherCameraTransport(
        link: link,
        stagedFileExists: (_) async => true,
      );
      final capture = LiveCameraCapture(transport: transport, onUpdate: (_) {});
      final received = Completer<String>();
      addTearDown(() async {
        await capture.stop(notify: false);
        await link.dispose();
      });
      await capture.start(
        save: (file, _) async {
          if (!received.isCompleted) received.complete(file.name);
        },
      );
      link.sonyMemory.add(const _Photo('SONY_NO_EVENT.JPG', 32));
      expect(
        await received.future.timeout(const Duration(seconds: 8)),
        'SONY_NO_EVENT.JPG',
      );
      expect(link.sonyMemory, isEmpty);
      expect(link.sonyDestination, 17);
      expect(link.sonyPriority, 0);
      expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
      _expectNoCaptureOrLock(link);
    },
  );

  group('physical camera tether workflows', () {
    test(
      'Canon enables EOS events, confirms card recording and imports only new shots',
      () async {
        final link = _CameraLink(_Brand.canon);
        link.addCard(1, const _Photo('OLD.JPG', 4));
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('canon');
          await link.dispose();
        });

        final session = await camera.start('canon');
        expect(session.baselineCount, 1);
        expect(session.uploadMode, LiveCameraUploadMode.newShotsOnly);
        expect(session.physicalShutter, 'unknown');
        expect(link.canonDestination, 2);
        expect(
          link.calls.where((call) => call.opcode == 0x9114).single.params,
          [1],
        );
        expect(
          link.calls.where((call) => call.opcode == 0x9115).single.params,
          [1],
        );
        expect(link.calls.where((call) => call.opcode == 0x9110), isEmpty);
        expect(await camera.pending('canon'), isEmpty);
        expect(link.metadataHandles, isEmpty);

        link.addCard(2, const _Photo('NEW.JPG', 6));
        final shot = (await camera.pending('canon')).single;
        expect(shot.name, 'NEW.JPG');
        final staged = await camera.download('canon', shot.id);
        expect(staged.id, shot.id);
        expect(link.downloads.single.partialOpcode, 0x101b);
        expect(link.acknowledgements, isEmpty);
        await camera.acknowledge('canon', [shot.id]);
        expect(await camera.pending('canon'), isEmpty);
        expect(link.acknowledgements.single.$2, [shot.id]);
        expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
        await camera.stop('canon');
        expect(
          link.calls
              .where((call) => call.opcode == 0x9114)
              .map((call) => call.params),
          [
            [1],
            [0],
            [1],
          ],
        );
        expect(link.calls.where((call) => call.opcode == 0x9115).last.params, [
          0,
        ]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Canon refuses host-only recording without an advertised card choice',
      () async {
        final link = _CameraLink(_Brand.canon)
          ..canonDestination = 4
          ..canonChoices = [4];
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('bad-card'),
          _error('TETHER_CARD_RECORDING_REQUIRED'),
        );
        expect(link.calls.where((call) => call.opcode == 0x9110), isEmpty);
        expect(link.downloads, isEmpty);
        expect(link.closed, contains('bad-card'));
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Canon requires manual card recording and never writes settings',
      () async {
        final link = _CameraLink(_Brand.canon)
          ..canonDestination = 4
          ..acceptPropertyWrites = false;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('unconfirmed'),
          _error('TETHER_CARD_RECORDING_REQUIRED'),
        );
        expect(link.canonDestination, 4);
        expect(link.downloads, isEmpty);
        expect(link.calls.where((call) => call.opcode == 0x1007), isEmpty);
        expect(link.closed, contains('unconfirmed'));
      },
    );

    test(
      'Canon host transfer completion follows the caller durable-save ACK',
      () async {
        final link = _CameraLink(_Brand.canon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('host');
          await link.dispose();
        });
        await camera.start('host');
        link.objects[70] = const _Photo('HOST.JPG', 8);
        link.canonObjectEvents.add(_canonTransfer(70));
        final shot = (await camera.pending('host')).single;
        await camera.download('host', shot.id);
        expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
        expect((await camera.pending('host')).single.id, shot.id);
        await camera.acknowledge('host', [shot.id]);
        expect(
          link.calls.where((call) => call.opcode == 0x9117).single.params,
          [70],
        );
        expect(
          link.timeline.indexOf('download:70'),
          lessThan(link.timeline.indexOf('command:9117')),
        );
        expect(
          link.timeline.indexOf('command:9117'),
          lessThan(link.timeline.indexOf('ack:host')),
        );
      },
    );

    test(
      'verified Canon C186 metadata covers RAM handles that reject ObjectInfo',
      () async {
        for (final response in [0x2009, 0x2005]) {
          final link = _CameraLink(_Brand.canon)
            ..metadataRejections[70] = response;
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('host-metadata');
            await link.dispose();
          });
          await camera.start('host-metadata');
          link.canonObjectEvents.add(_canonTransfer(70));
          final shot = (await camera.pending('host-metadata')).single;
          expect(shot.name, 'HOST.JPG');
          expect(shot.size, 8);
          expect(link.metadataHandles, [70]);
          await camera.download('host-metadata', shot.id);
          // An event-backed RAM object must not repeat the unsupported metadata
          // command before the verified-length native download.
          expect(link.metadataHandles, [70]);
          expect(link.downloads.single.expectedSize, 8);
          expect(link.downloads.single.partialOpcode, 0x101b);
          expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
          await camera.acknowledge('host-metadata', [shot.id]);
          expect(
            link.calls.where((call) => call.opcode == 0x9117).single.params,
            [70],
          );
          await camera.stop('host-metadata');
          await link.dispose();
        }
      },
    );

    test(
      'Canon event metadata cannot bypass access denial or guess a 64-bit object size',
      () async {
        for (final scenario in [(0x200f, 0xc186), (0x2009, 0xc1a9)]) {
          final link = _CameraLink(_Brand.canon)
            ..metadataRejections[70] = scenario.$1;
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('host-denied');
            await link.dispose();
          });
          await camera.start('host-denied');
          final event = _canonTransfer(70);
          ByteData.sublistView(event).setUint32(4, scenario.$2, Endian.little);
          link.canonObjectEvents.add(event);
          await expectLater(
            camera.pending('host-denied'),
            _error('PTP_COMMAND_REJECTED'),
          );
          expect(link.downloads, isEmpty);
          expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
          await camera.stop('host-denied');
          await link.dispose();
        }
      },
    );

    test(
      'Nikon selects body mode zero and reconciles a complete multi-card burst',
      () async {
        final link = _CameraLink(_Brand.nikon);
        link.addCard(1, const _Photo('OLD.JPG', 4));
        link.storages[2] = [];
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('nikon');
          await link.dispose();
        });
        await camera.start('nikon');
        expect(
          link.calls.where((call) => call.opcode == 0x90c2).single.params,
          [0],
        );
        for (var handle = 10; handle < 85; handle++) {
          link.addCard(
            handle,
            _Photo('BURST$handle.JPG', 8),
            storage: handle.isEven ? 1 : 2,
          );
        }
        final shots = await camera.pending('nikon');
        expect(shots, hasLength(75));
        expect(link.metadataHandles.contains(1), isFalse);
        expect(
          (await camera.pending('nikon')).map((shot) => shot.id).toSet(),
          shots.map((shot) => shot.id).toSet(),
        );
        await camera.download('nikon', shots.first.id);
        await camera.acknowledge('nikon', [shots.first.id]);
        expect(await camera.pending('nikon'), hasLength(74));
        expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Nikon 1/older bodies without ChangeCameraMode use passive standard PTP',
      () async {
        final link = _CameraLink(_Brand.nikon)
          ..model = 'Nikon V1'
          ..unavailableOperations.add(0x90c2);
        link.addCard(1, const _Photo('BEFORE.JPG', 8));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('AFTER.JPG', 12));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('nikon-v1-passive');
          await link.dispose();
        });
        final session = await camera.start('nikon-v1-passive');
        expect(session.baselineCount, 1);
        expect(prompted, isTrue);
        expect(
          (await camera.pending('nikon-v1-passive')).single.name,
          'AFTER.JPG',
        );
        expect(link.calls.any((call) => call.opcode == 0x90c2), isFalse);
        expect(link.calls.any((call) => call.opcode == 0x90c7), isFalse);
        expect(link.calls.any((call) => call.opcode == 0x941c), isFalse);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Nikon vendor events produce new card shots without Canon completion commands',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('nikon-events');
          await link.dispose();
        });
        await camera.start('nikon-events');
        link.addCard(9, const _Photo('NIKON.NEF', 12));
        link.nikonEvents.add((0x4002, [9]));
        final shot = (await camera.pending('nikon-events')).single;
        await camera.download('nikon-events', shot.id);
        await camera.acknowledge('nikon-events', [shot.id]);
        expect(link.calls.any((call) => call.opcode == 0x941c), isTrue);
        expect(link.calls.any((call) => call.opcode == 0x9117), isFalse);
      },
    );

    test(
      'Nikon RAM-only capture stops the card workflow without using a Canon ACK',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        final errorCodes = <String?>[];
        final subscription = camera.eventsForSession('nikon-ram').listen((
          event,
        ) {
          if (event.type == 'disconnected') errorCodes.add(event.code);
        });
        addTearDown(() async {
          await camera.stop('nikon-ram');
          await subscription.cancel();
          await link.dispose();
        });
        await camera.start('nikon-ram');
        link.nikonEvents.add((0xc101, [0xffff0001]));
        await expectLater(
          camera.pending('nikon-ram'),
          _error('USB_CAMERA_DISCONNECTED'),
        );
        await Future<void>.value();
        expect(errorCodes, contains('TETHER_MODE_CHANGED'));
        expect(link.metadataHandles, isEmpty);
        expect(link.downloads, isEmpty);
        expect(link.calls.any((call) => call.opcode == 0x9117), isFalse);
      },
    );

    test('Sony SDIO handshake works when 0x9201 is not advertised', () async {
      final link = _CameraLink(_Brand.sony)..hiddenOperations.add(0x9201);
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('sony-hidden-connect');
        await link.dispose();
      });
      await camera.start('sony-hidden-connect');
      expect(
        link.calls
            .where((call) => call.opcode == 0x9201)
            .map((call) => call.params),
        [
          [1, 0, 0],
          [2, 0, 0],
          [3, 0, 0],
        ],
      );
      expect(link.sonyPriority, 0);
      _expectNoCaptureOrLock(link);
    });

    for (final mtpExtension in [6, 0xffffffff]) {
      test(
        'Sony MTP extension 0x${mtpExtension.toRadixString(16)} falls back to passive standard PTP',
        () async {
          final link = _CameraLink(_Brand.sony)
            ..vendorExtensionOverride = mtpExtension
            ..hiddenOperations.add(0x9202);
          link.addCard(1, const _Photo('BEFORE.JPG', 8));
          var prompted = false;
          final camera = _transport(
            link,
            delay: (duration) async {
              if (duration == const Duration(milliseconds: 750) && !prompted) {
                prompted = true;
                link.addCard(2, const _Photo('AFTER.JPG', 12));
              }
            },
          );
          addTearDown(() async {
            await camera.stop('sony-mtp-only');
            await link.dispose();
          });
          final session = await camera.start('sony-mtp-only');
          expect(session.baselineCount, 1);
          expect(prompted, isTrue);
          final pending = await camera.pending('sony-mtp-only');
          expect(pending.single.name, 'AFTER.JPG');
          expect(link.calls.any((call) => call.opcode == 0x9201), isFalse);
          expect(link.calls.any((call) => call.opcode == 0x9205), isFalse);
          await camera.download('sony-mtp-only', pending.single.id);
          expect(link.downloads.single.handle, 2);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'Sony QX uses its dedicated handshake and standard card import on USB',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..model = 'DSC-QX100'
          ..physicalShutter = 'supported'
          ..additionalOperations.addAll([0x96fe, 0x96fd]);
        link.addCard(1, const _Photo('OLD.JPG', 8));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('sony-qx');
          await link.dispose();
        });

        final session = await camera.start('sony-qx');
        expect(session.name, 'DSC-QX100');
        expect(session.baselineCount, 1);
        expect(link.sonyQxPhases, [1, 2, 3]);
        final qxCalls = link.calls
            .where(
              (call) => const {0x96fe, 0x96fd, 0x96f6}.contains(call.opcode),
            )
            .toList();
        expect(qxCalls.map((call) => call.opcode), [
          0x96fe,
          0x96fe,
          0x96fd,
          0x96fe,
          0x96f6,
        ]);
        expect(
          qxCalls
              .where((call) => call.opcode == 0x96fe)
              .map((call) => call.params),
          [
            [1, 0xda01, 0xda01],
            [2, 0xda01, 0xda01],
            [3, 0xda01, 0xda01],
          ],
        );
        expect(qxCalls[2].params, [0xc8]);
        expect(qxCalls.last.params, isEmpty);
        expect(
          link.calls.any(
            (call) => const {0x9201, 0x9202, 0x9209}.contains(call.opcode),
          ),
          isFalse,
        );

        link.addCard(2, const _Photo('NEW.JPG', 12));
        // Fresh shutter photos take priority; the existing-card backlog is
        // delivered immediately after the live shot is durably acknowledged.
        final liveShots = await camera.pending('sony-qx');
        expect(liveShots.map((shot) => shot.name), ['NEW.JPG']);
        await camera.download('sony-qx', liveShots.single.id);
        await camera.acknowledge('sony-qx', [liveShots.single.id]);
        final existingShots = await camera.pending('sony-qx');
        expect(existingShots.map((shot) => shot.name), ['OLD.JPG']);
        await camera.download('sony-qx', existingShots.single.id);
        await camera.acknowledge('sony-qx', [existingShots.single.id]);
        expect(link.downloads.map((download) => download.handle), [2, 1]);
        expect(link.calls.any((call) => call.opcode == 0x96f2), isFalse);
        expect(link.calls.any((call) => call.opcode == 0x96f5), isFalse);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony QX requires a new physical-shutter card object when USB cannot attest to it',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..model = 'DSC-QX10'
          ..additionalOperations.addAll([0x96fe, 0x96fd]);
        link.addCard(1, const _Photo('BEFORE.JPG', 8));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('PHYSICAL.JPG', 12));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('sony-qx-passive');
          await link.dispose();
        });
        final session = await camera.start('sony-qx-passive');
        expect(prompted, isTrue);
        expect(session.message, contains('physical-shutter test photo'));
        final shots = await camera.pending('sony-qx-passive');
        expect(shots.map((shot) => shot.name), ['PHYSICAL.JPG']);
        await camera.download('sony-qx-passive', shots.single.id);
        expect(link.downloads.single.handle, 2);
        expect(link.sonyQxPhases, [1, 2, 3]);
        expect(link.calls.any((call) => call.opcode == 0x100e), isFalse);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony QX malformed vendor-code data aborts before final connect phase',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..model = 'DSC-QX100'
          ..physicalShutter = 'supported'
          ..additionalOperations.addAll([0x96fe, 0x96fd])
          ..sonyQxVendorCodesReply = Uint8List.fromList([0xc8, 0]);
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-qx-malformed'),
          throwsFormatException,
        );
        expect(link.sonyQxPhases, [1, 2]);
        expect(link.calls.any((call) => call.opcode == 0x96f6), isFalse);
        expect(link.downloads, isEmpty);
        expect(link.closed, ['sony-qx-malformed']);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony handshake validates Camera priority and card plus PC without writes',
      () async {
        final link = _CameraLink(_Brand.sony);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony');
          await link.dispose();
        });
        await camera.start('sony');
        expect(
          link.calls
              .where((call) => call.opcode == 0x9201)
              .map((call) => call.params),
          [
            [1, 0, 0],
            [2, 0, 0],
            [3, 0, 0],
          ],
        );
        expect(
          link.calls.where((call) => call.opcode == 0x9202).single.params,
          [0x12c, 1],
        );
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        expect(link.sonyDestination, 17);
        expect(link.sonyPriority, 0);
        await camera.stop('sony');
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony V3 property deltas keep camera priority and destination confirmation',
      () async {
        final link = _CameraLink(_Brand.sony);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-delta');
          await link.dispose();
        });
        await camera.start('sony-delta');
        final queries = link.calls
            .where((call) => call.opcode == 0x9209)
            .toList();
        expect(queries.first.params, [0]);
        expect(queries.skip(1).map((call) => call.params), everyElement([1]));
        link.sonyMemory.add(const _Photo('DELTA.JPG', 8));
        link.sonyPropertyReplies.add(
          Uint8List.fromList([
            ..._u32(1),
            ..._u32(0),
            ..._sonyProperty(0xd215, 4, 0x8001, null, writable: false),
          ]),
        );
        final photo = (await camera.pending('sony-delta')).single;
        expect(photo.name, 'DELTA.JPG');
        await camera.download('sony-delta', photo.id);
        await camera.acknowledge('sony-delta', [photo.id]);
        expect(await camera.pending('sony-delta'), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony V3 accepts parameterless property queries after explicit rejection',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..model = 'ILCE-7RM4'
          ..sonyPropertyParameterRejection = 0x201d;
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-parameterless');
          await link.dispose();
        });
        await camera.start('sony-parameterless');
        final queries = link.calls
            .where((call) => call.opcode == 0x9209)
            .toList();
        expect(queries.first.params, [0]);
        expect(
          queries.skip(1).map((call) => call.params),
          everyElement(isEmpty),
        );
        link.sonyMemory.add(const _Photo('A7R4.ARW', 8));
        final shot = (await camera.pending('sony-parameterless')).single;
        expect(shot.name, 'A7R4.ARW');
        await camera.download('sony-parameterless', shot.id);
        await camera.acknowledge('sony-parameterless', [shot.id]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony empty startup payload is retried and empty delta forces full read',
      () async {
        final link = _CameraLink(_Brand.sony);
        link.sonyPropertyReplies.add(Uint8List(0));
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-empty-property');
          await link.dispose();
        });
        await camera.start('sony-empty-property');
        final queries = link.calls.where((call) => call.opcode == 0x9209);
        expect(queries.take(2).map((call) => call.params), [
          [0],
          [0],
        ]);
        link.sonyPropertyReplies.add(Uint8List(0));
        link.sonyMemory.add(const _Photo('EMPTY_DELTA.JPG', 8));
        final shot = (await camera.pending('sony-empty-property')).single;
        expect(shot.name, 'EMPTY_DELTA.JPG');
        expect(queries.toList().reversed.take(2).map((call) => call.params), [
          [0],
          [1],
        ]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony V3 priority write falls back to single parameter and confirms value',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyPriority = 1
          ..sonyPriorityParameterRejection = 0x201d;
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-priority-argument');
          await link.dispose();
        });
        await camera.start('sony-priority-argument');
        final writes = link.calls.where((call) => call.opcode == 0x9205);
        expect(writes.map((call) => call.params), [
          [0xd25a, 1],
          [0xd25a],
        ]);
        expect(link.sonyPriority, 0);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony property access denied is not retried using a different query',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyPropertyParameterRejection = 0x200f;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-access-denied'),
          _error('PTP_COMMAND_REJECTED'),
        );
        expect(
          link.calls.where((call) => call.opcode == 0x9209).single.params,
          [0],
        );
        expect(link.downloads, isEmpty);
        expect(link.closed, contains('sony-access-denied'));
        _expectNoCaptureOrLock(link);
      },
    );

    for (final legacy in [false, true]) {
      test(
        'Sony ${legacy ? "V2" : "V3"} releases PC priority to the physical body',
        () async {
          final link = _CameraLink(_Brand.sony)..sonyPriority = 1;
          if (legacy) link.sonyV3Rejection = 0x201d;
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('body-priority');
            await link.dispose();
          });
          await camera.start('body-priority');
          final write = link.calls
              .where((call) => call.opcode == 0x9205)
              .single;
          expect(write.params, legacy ? [0xd25a] : [0xd25a, 1]);
          expect(write.data, [0]);
          expect(link.sonyPriority, 0);
          expect(link.sonyDestination, 17);
          link.sonyMemory.add(const _Photo('BODY_SHOT.JPG', 8));
          final shot = (await camera.pending('body-priority')).single;
          await camera.download('body-priority', shot.id);
          await camera.acknowledge('body-priority', [shot.id]);
          await camera.stop('body-priority');
          expect(
            link.calls.where((call) => call.opcode == 0x9205),
            hasLength(1),
          );
          expect(link.sonyPriority, 0);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'Sony release success without priority read-back cannot arm receiving',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyPriority = 1
          ..acceptPropertyWrites = false;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('priority-unconfirmed'),
          _error('TETHER_CAMERA_SETTING_REQUIRED'),
        );
        expect(link.calls.where((call) => call.opcode == 0x9205), hasLength(1));
        expect(link.closed, ['priority-unconfirmed']);
        expect(link.downloads, isEmpty);
      },
    );

    test('Sony read-only priority is never written', () async {
      final link = _CameraLink(_Brand.sony)
        ..sonyPriority = 1
        ..sonyPriorityWritable = false;
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(
        camera.start('priority-readonly'),
        _error('TETHER_CAMERA_SETTING_REQUIRED'),
      );
      expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
      expect(link.closed, ['priority-readonly']);
    });

    test(
      'Sony transient buffer state never downloads and fixed handle gets distinct delivery IDs',
      () async {
        final link = _CameraLink(_Brand.sony);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-queue');
          await link.dispose();
        });
        await camera.start('sony-queue');
        link.sonyMemoryOverride = 1;
        expect(await camera.pending('sony-queue'), isEmpty);
        expect(link.metadataHandles, isEmpty);
        expect(link.downloads, isEmpty);
        link.sonyMemoryOverride = null;
        link.sonyMemory.addAll([
          const _Photo('SAME.JPG', 8),
          const _Photo('SAME.JPG', 8),
        ]);
        final first = (await camera.pending('sony-queue')).single;
        final staged = await camera.download('sony-queue', first.id);
        expect(link.sonyMemory, hasLength(1));
        expect(link.downloads.single.handle, 0xffffc001);
        expect(link.downloads.single.partialOpcode, isNull);
        expect(
          (await camera.download('sony-queue', first.id)).path,
          staged.path,
        );
        expect(link.downloads, hasLength(1));
        expect((await camera.pending('sony-queue')).single.id, first.id);
        await camera.acknowledge('sony-queue', [first.id]);
        final second = (await camera.pending('sony-queue')).single;
        expect(second.id, isNot(first.id));
        expect(second.name, first.name);
        await camera.download('sony-queue', second.id);
        expect(link.downloads, hasLength(2));
        await camera.acknowledge('sony-queue', [second.id]);
        expect(await camera.pending('sony-queue'), isEmpty);
        expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
      },
    );

    test(
      'Sony retries empty warm-up capability replies before arming',
      () async {
        final link = _CameraLink(_Brand.sony);
        link.sonyExtensionReplies.addAll([
          Uint8List(0),
          Uint8List.fromList([
            ..._u16(0x12c),
            ..._array16([]),
            ..._array16([]),
          ]),
        ]);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-warm-up');
          await link.dispose();
        });
        await camera.start('sony-warm-up');
        expect(link.calls.where((call) => call.opcode == 0x9202), hasLength(3));
        expect(link.calls.where((call) => call.opcode == 0x9201).last.params, [
          3,
          0,
          0,
        ]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony V2 body receives physical shots after explicit V3 rejection',
      () async {
        final link = _CameraLink(_Brand.sony)..sonyV3Rejection = 0x201d;
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-v2');
          await link.dispose();
        });
        await camera.start('sony-v2');
        expect(
          link.calls
              .where((call) => call.opcode == 0x9209)
              .map((call) => call.params),
          everyElement(isEmpty),
        );
        expect(
          link.calls
              .where((call) => call.opcode == 0x9202)
              .map((call) => call.params),
          [
            [0x12c, 1],
            [0xc8],
          ],
        );
        link.sonyMemory.add(const _Photo('V2_SHOT.JPG', 8));
        final shot = (await camera.pending('sony-v2')).single;
        await camera.download('sony-v2', shot.id);
        await camera.acknowledge('sony-v2', [shot.id]);
        expect(await camera.pending('sony-v2'), isEmpty);
        expect(link.downloads.single.handle, 0xffffc001);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony slow model waits for busy properties and then receives a shot',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..model = 'ILCE-7M3'
          ..sonyStartupBusyReplies = 9;
        final delays = <Duration>[];
        final camera = PtpTetherCameraTransport(
          link: link,
          eventPollInterval: const Duration(days: 1),
          delay: (duration) async => delays.add(duration),
          stagedFileExists: (_) async => true,
        );
        addTearDown(() async {
          await camera.stop('sony-slow');
          await link.dispose();
        });
        await camera.start('sony-slow');
        expect(delays, contains(const Duration(seconds: 3)));
        expect(link.sonyStartupBusyReplies, 0);
        link.sonyMemory.add(const _Photo('SLOW.JPG', 8));
        final shot = (await camera.pending('sony-slow')).single;
        await camera.download('sony-slow', shot.id);
        await camera.acknowledge('sony-slow', [shot.id]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony unknown model still negotiates capabilities without fixed wait',
      () async {
        final link = _CameraLink(_Brand.sony)..model = 'ILCE-UNKNOWN';
        final delays = <Duration>[];
        final camera = PtpTetherCameraTransport(
          link: link,
          eventPollInterval: const Duration(days: 1),
          delay: (duration) async => delays.add(duration),
          stagedFileExists: (_) async => true,
        );
        addTearDown(() async {
          await camera.stop('sony-unknown');
          await link.dispose();
        });
        await camera.start('sony-unknown');
        expect(delays, isNot(contains(const Duration(seconds: 3))));
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony incomplete readiness fails with stage and model diagnostics',
      () async {
        final link = _CameraLink(_Brand.sony)..model = 'ILCE-7RM4';
        link.sonyPropertyReplies.addAll(List.generate(17, (_) => Uint8List(0)));
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-incomplete'),
          throwsA(
            isA<PlatformException>()
                .having(
                  (error) => error.code,
                  'code',
                  'TETHER_MODE_NOT_CONFIRMED',
                )
                .having(
                  (error) => (error.details as Map)['sonyStage'],
                  'stage',
                  'readiness',
                )
                .having(
                  (error) => (error.details as Map)['sonyProfile'],
                  'model',
                  'ILCE-7RM4',
                )
                .having(
                  (error) => (error.details as Map)['sonyFirmware'],
                  'firmware',
                  '1.0',
                )
                .having(
                  (error) => (error.details as Map)['missingSonyProperties'],
                  'missing',
                  contains('0xd215'),
                ),
          ),
        );
        expect(
          link.calls.where((call) => call.opcode == 0x9209),
          hasLength(17),
        );
        expect(link.downloads, isEmpty);
        expect(link.closed, contains('sony-incomplete'));
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony persistent metadata rejection backs off and stops without consuming RAM',
      () async {
        final link = _CameraLink(_Brand.sony);
        var now = DateTime.utc(2026, 1, 1);
        final camera = _transport(link, now: () => now);
        addTearDown(() async {
          await camera.stop('sony-metadata-exhausted');
          await link.dispose();
        });
        await camera.start('sony-metadata-exhausted');
        link.sonyMemory.add(const _Photo('ORIGINAL.JPG', 8));
        link.metadataRejections[0xffffc001] = 0x2009;
        expect(await camera.pending('sony-metadata-exhausted'), isEmpty);
        expect(await camera.pending('sony-metadata-exhausted'), isEmpty);
        final reads = link.metadataHandles.length;
        expect(await camera.pending('sony-metadata-exhausted'), isEmpty);
        expect(link.metadataHandles, hasLength(reads));
        for (var attempt = 2; attempt < 7; attempt++) {
          now = now.add(const Duration(seconds: 5));
          expect(await camera.pending('sony-metadata-exhausted'), isEmpty);
        }
        now = now.add(const Duration(seconds: 5));
        await expectLater(
          camera.pending('sony-metadata-exhausted'),
          _error('SONY_TRANSFER_RECOVERY_REQUIRED'),
        );
        await camera.stop('sony-metadata-exhausted');
        expect(link.sonyMemory, hasLength(1));
        expect(link.downloads, isEmpty);
        expect(link.closed, contains('sony-metadata-exhausted'));
        _expectNoCaptureOrLock(link);
      },
    );

    test('Sony A7R IV falls back to V2 after empty V3 capabilities', () async {
      final link = _CameraLink(_Brand.sony)..model = 'ILCE-7RM4';
      link.sonyExtensionReplies.addAll(List.generate(20, (_) => Uint8List(0)));
      final delays = <Duration>[];
      final camera = PtpTetherCameraTransport(
        link: link,
        eventPollInterval: const Duration(days: 1),
        delay: (duration) async => delays.add(duration),
        stagedFileExists: (_) async => true,
      );
      addTearDown(() async {
        await camera.stop('sony-r4-v2');
        await link.dispose();
      });
      await camera.start('sony-r4-v2');
      final queries = link.calls.where((call) => call.opcode == 0x9202);
      expect(queries.length, 21);
      expect(queries.last.params, [0xc8]);
      expect(delays, contains(const Duration(seconds: 3)));
      link.sonyMemory.add(const _Photo('A7R4.JPG', 8));
      final shot = (await camera.pending('sony-r4-v2')).single;
      expect(shot.name, 'A7R4.JPG');
      await camera.download('sony-r4-v2', shot.id);
      await camera.acknowledge('sony-r4-v2', [shot.id]);
      _expectNoCaptureOrLock(link);
    });

    test(
      'Sony retries incomplete full property snapshots at startup',
      () async {
        final link = _CameraLink(_Brand.sony)..model = 'ILCE-7RM4';
        link.sonyPropertyReplies.add(
          Uint8List.fromList([..._u32(0), ..._u32(0)]),
        );
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-r4-properties');
          await link.dispose();
        });
        await camera.start('sony-r4-properties');
        final queries = link.calls.where((call) => call.opcode == 0x9209);
        expect(queries.take(2).map((call) => call.params), [
          [0],
          [0],
        ]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony retries transient RAM metadata rejection without consuming a photo',
      () async {
        final link = _CameraLink(_Brand.sony);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('sony-ram-metadata');
          await link.dispose();
        });
        await camera.start('sony-ram-metadata');
        link.sonyMemory.add(const _Photo('RETRY.JPG', 8));
        link.metadataRejections[0xffffc001] = 0x2009;
        expect(await camera.pending('sony-ram-metadata'), isEmpty);
        expect(link.downloads, isEmpty);
        expect(link.sonyMemory, hasLength(1));
        link.metadataRejections.remove(0xffffc001);
        final shot = (await camera.pending('sony-ram-metadata')).single;
        expect(shot.name, 'RETRY.JPG');
        await camera.download('sony-ram-metadata', shot.id);
        await camera.acknowledge('sony-ram-metadata', [shot.id]);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Sony empty capability retries are bounded and never imply ready',
      () async {
        final link = _CameraLink(_Brand.sony);
        link.sonyExtensionReplies.addAll(
          List.generate(40, (_) => Uint8List(0)),
        );
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-empty'),
          _error('TETHER_MODE_NOT_CONFIRMED'),
        );
        expect(
          link.calls.where((call) => call.opcode == 0x9202),
          hasLength(40),
        );
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        expect(link.closed, contains('sony-empty'));
      },
    );

    test(
      'Sony malformed nonempty capabilities fail instead of retrying as empty',
      () async {
        final link = _CameraLink(_Brand.sony);
        link.sonyExtensionReplies.add(Uint8List.fromList([1]));
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-malformed'),
          throwsA(isA<FormatException>()),
        );
        expect(link.calls.where((call) => call.opcode == 0x9202), hasLength(1));
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        expect(link.closed, contains('sony-malformed'));
      },
    );

    test(
      'Sony old RAM photos are never silently read, discarded or uploaded',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyPriority = 1
          ..sonyDestination = 1;
        link.sonyMemory.add(const _Photo('PREVIOUS.JPG', 8));
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('old-sony'),
          _error('TETHER_PREVIOUS_PHOTOS_PENDING'),
        );
        expect(link.sonyMemory, hasLength(1));
        expect(link.metadataHandles, isEmpty);
        expect(link.downloads, isEmpty);
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
      },
    );

    test(
      'Sony in-progress pre-session capture cannot become a clean baseline',
      () async {
        final link = _CameraLink(_Brand.sony)..sonyMemoryOverride = 1;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(camera.start('sony-busy'), _error('CAMERA_BUSY'));
        expect(link.metadataHandles, isEmpty);
        expect(link.downloads, isEmpty);
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
      },
    );

    test(
      'Sony never guesses a destination that is absent from the advertised choices',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyDestination = 1
          ..sonyDestinationChoices = [1, 16];
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-choice'),
          _error('TETHER_CAMERA_SETTING_REQUIRED'),
        );
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        expect(link.downloads, isEmpty);
      },
    );

    test(
      'Sony wrong settings fail without any automatic property changes',
      () async {
        final link = _CameraLink(_Brand.sony)
          ..sonyDestination = 1
          ..acceptPropertyWrites = false;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('sony-readback'),
          _error('TETHER_CAMERA_SETTING_REQUIRED'),
        );
        expect(link.calls.where((call) => call.opcode == 0x9205), isEmpty);
        expect(link.sonyDestination, 1);
        expect(link.closed, contains('sony-readback'));
        expect(link.downloads, isEmpty);
      },
    );

    test(
      'a missing consumed Sony staging file cannot consume the next image',
      () async {
        final link = _CameraLink(_Brand.sony);
        var stagedExists = true;
        final camera = _transport(
          link,
          stagedExists: (_) async => stagedExists,
        );
        addTearDown(() async {
          await camera.stop('sony-missing');
          await link.dispose();
        });
        await camera.start('sony-missing');
        link.sonyMemory.addAll([
          const _Photo('ONE.JPG', 8),
          const _Photo('TWO.JPG', 8),
        ]);
        final first = (await camera.pending('sony-missing')).single;
        await camera.download('sony-missing', first.id);
        stagedExists = false;
        await expectLater(
          camera.download('sony-missing', first.id),
          _error('PTP_STAGED_FILE_MISSING'),
        );
        expect(link.downloads, hasLength(1));
        expect(link.sonyMemory.single.name, 'TWO.JPG');
      },
    );

    test(
      'card file growth refreshes transfer length without changing its delivery ID',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('growth');
          await link.dispose();
        });
        await camera.start('growth');
        link.addCard(5, const _Photo('GROW.JPG', 4));
        final first = (await camera.pending('growth')).single;
        link.objects[5] = const _Photo('GROW.JPG', 16);
        final file = await camera.download('growth', first.id);
        expect(file.id, first.id);
        expect(link.downloads.single.expectedSize, 16);
        final refreshed = (await camera.pending('growth')).single;
        expect(refreshed.id, first.id);
        expect(refreshed.size, 16);
      },
    );

    test(
      'zero-length files remain retryable until camera metadata is complete',
      () async {
        final link = _CameraLink(_Brand.nikon);
        var now = DateTime.utc(2026, 11, 6);
        final camera = _transport(link, now: () => now);
        addTearDown(() async {
          await camera.stop('writing');
          await link.dispose();
        });
        await camera.start('writing');
        link.addCard(5, const _Photo('WRITING.JPG', 0));
        expect(await camera.pending('writing'), isEmpty);
        link.objects[5] = const _Photo('WRITING.JPG', 8);
        now = now.add(const Duration(milliseconds: 500));
        expect((await camera.pending('writing')).single.name, 'WRITING.JPG');
      },
    );

    test(
      'temporary camera-busy responses do not break shutter polling or lose new photos',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        final events = <LiveCameraEvent>[];
        final subscription = camera
            .eventsForSession('camera-writing')
            .listen(events.add);
        addTearDown(() async {
          await subscription.cancel();
          await camera.stop('camera-writing');
          await link.dispose();
        });
        await camera.start('camera-writing');

        // A busy storage response yields to the physical camera. The next
        // allowed poll recovers, without four immediate retries.
        link.busyStorageResponses = 1;
        link.addCard(55, const _Photo('PHYSICAL_SHUTTER.JPG', 24));
        expect(await camera.pending('camera-writing'), isEmpty);
        expect(
          events.any(
            (event) =>
                event.type == 'status' &&
                event.message.contains('saving a shot'),
          ),
          isTrue,
        );
        expect(events.any((event) => event.type == 'error'), isFalse);
        expect(link.closed, isEmpty);

        // Next permitted poll recovers the new shot without needing an event.
        await Future<void>.delayed(const Duration(milliseconds: 510));
        final recovered = await camera.pending('camera-writing');
        expect(recovered.map((shot) => shot.name), ['PHYSICAL_SHUTTER.JPG']);
        await camera.download('camera-writing', recovered.single.id);
        await camera.acknowledge('camera-writing', [recovered.single.id]);
        expect(await camera.pending('camera-writing'), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'temporary filenames retry without blocking other complete photos',
      () async {
        final link = _CameraLink(_Brand.nikon);
        var now = DateTime.utc(2026, 11, 6);
        final camera = _transport(link, now: () => now);
        addTearDown(() async {
          await camera.stop('temporary');
          await link.dispose();
        });
        await camera.start('temporary');
        link.addCard(5, const _Photo('WRITING.TMP', 4));
        link.addCard(6, const _Photo('READY.JPG', 8));
        expect((await camera.pending('temporary')).single.name, 'READY.JPG');
        link.objects[5] = const _Photo('FINISHED.JPG', 12);
        now = now.add(const Duration(milliseconds: 500));
        expect(
          (await camera.pending('temporary')).map((shot) => shot.name).toSet(),
          {'FINISHED.JPG', 'READY.JPG'},
        );
      },
    );

    for (final response in [0x2009, 0x2019]) {
      test(
        'one pending metadata response $response cannot stall the next burst shot',
        () async {
          final link = _CameraLink(_Brand.nikon);
          var now = DateTime.utc(2026, 11, 6);
          final camera = _transport(link, now: () => now);
          addTearDown(() async {
            await camera.stop('metadata-$response');
            await link.dispose();
          });
          await camera.start('metadata-$response');
          link.addCard(5, const _Photo('FIRST.JPG', 8));
          link.addCard(6, const _Photo('READY.JPG', 8));
          link.metadataRejections[5] = response;
          expect(
            (await camera.pending('metadata-$response')).single.name,
            'READY.JPG',
          );
          expect(
            link.metadataHandles.where((handle) => handle == 5),
            hasLength(1),
          );
          // No busy-loop or repeated multi-attempt command while this entry waits.
          await camera.pending('metadata-$response');
          expect(
            link.metadataHandles.where((handle) => handle == 5),
            hasLength(1),
          );
          link.metadataRejections.remove(5);
          now = now.add(const Duration(milliseconds: 500));
          expect(
            (await camera.pending(
              'metadata-$response',
            )).map((shot) => shot.name).toSet(),
            {'FIRST.JPG', 'READY.JPG'},
          );
        },
      );
    }

    test(
      'a stale missing-object event is retired after the next complete card scan',
      () async {
        final link = _CameraLink(_Brand.nikon);
        var now = DateTime.utc(2026, 11, 6);
        final camera = _transport(link, now: () => now);
        addTearDown(() async {
          await camera.stop('stale-object');
          await link.dispose();
        });
        await camera.start('stale-object');
        link.addCard(5, const _Photo('REMOVED.JPG', 8));
        link.metadataRejections[5] = 0x2009;
        expect(await camera.pending('stale-object'), isEmpty);
        link.storages[1]!.remove(5);
        link.objects.remove(5);
        link.addCard(6, const _Photo('NEXT.JPG', 8));
        expect((await camera.pending('stale-object')).single.name, 'NEXT.JPG');
        now = now.add(const Duration(seconds: 20));
        await camera.pending('stale-object');
        expect(
          link.metadataHandles.where((handle) => handle == 5),
          hasLength(1),
        );
      },
    );

    test('a new completion event bypasses incomplete-photo backoff', () async {
      final link = _CameraLink(_Brand.nikon);
      final camera = _transport(link, now: () => DateTime.utc(2026, 11, 6));
      addTearDown(() async {
        await camera.stop('completion-event');
        await link.dispose();
      });
      await camera.start('completion-event');
      link.addCard(5, const _Photo('WRITING.TMP', 0));
      expect(await camera.pending('completion-event'), isEmpty);
      await camera.pending('completion-event');
      expect(link.metadataHandles, [5]);
      link.objects[5] = const _Photo('READY.JPG', 8);
      link.nikonEvents.add((0x4002, [5]));
      expect(
        (await camera.pending('completion-event')).single.name,
        'READY.JPG',
      );
      expect(link.metadataHandles, [5, 5]);
    });

    test(
      'metadata isolation never swallows native transport or framing errors',
      () async {
        for (final code in [
          'PTP_TIMEOUT',
          'PTP_INVALID_RESPONSE',
          'PTP_TRANSPORT_FAILED',
        ]) {
          final link = _CameraLink(_Brand.nikon);
          final camera = _transport(link);
          try {
            await camera.start('fatal-$code');
            link.addCard(5, const _Photo('FIRST.JPG', 8));
            link.addCard(6, const _Photo('SECOND.JPG', 8));
            link.metadataFailures[5] = PlatformException(code: code);
            await expectLater(camera.pending('fatal-$code'), _error(code));
            expect(link.metadataHandles, [5]);
            expect(link.downloads, isEmpty);
          } finally {
            await camera.stop('fatal-$code');
            await link.dispose();
          }
        }
      },
    );

    test(
      'a card swap cannot reinterpret the new card as newly captured photos',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('swap');
          await link.dispose();
        });
        await camera.start('swap');
        link.storages.clear();
        link.addCard(1, const _Photo('OTHER_CARD_OLD.JPG', 8), storage: 2);
        await expectLater(
          camera.pending('swap'),
          _error('CAMERA_STORAGE_CHANGED'),
        );
        expect(link.metadataHandles, isEmpty);
        expect(link.downloads, isEmpty);
      },
    );

    test(
      'a newly inserted empty card is a valid baseline, absence of a card is not',
      () async {
        final link = _CameraLink(_Brand.nikon);
        final camera = _transport(link);
        addTearDown(link.dispose);
        expect((await camera.start('empty')).baselineCount, 0);
        await camera.stop('empty');
        link.storages.clear();
        await expectLater(
          camera.start('missing'),
          _error('TETHER_CARD_RECORDING_REQUIRED'),
        );
      },
    );

    test(
      'unknown cameras without standard PTP stay unsupported; EOS M uses passive PTP',
      () async {
        final unknown = _CameraLink(_Brand.unknown)
          ..unavailableOperations.addAll([0x1004, 0x1007, 0x1008, 0x1009]);
        final unknownCamera = _transport(unknown);
        addTearDown(unknown.dispose);
        await expectLater(
          unknownCamera.start('unsupported-unknown'),
          _error('TETHER_CAMERA_UNSUPPORTED'),
        );
        expect(unknown.calls.map((call) => call.opcode).toSet(), {0x1001});

        final link = _CameraLink(_Brand.canon)..model = 'Canon EOS M50';
        link.addCard(1, const _Photo('BEFORE.JPG', 8));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('AFTER.JPG', 12));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('eos-m-passive');
          await link.dispose();
        });
        await camera.start('eos-m-passive');
        expect(prompted, isTrue);
        expect(
          (await camera.pending('eos-m-passive')).single.name,
          'AFTER.JPG',
        );
        expect(link.calls.any((call) => call.opcode == 0x9114), isFalse);
        expect(link.calls.any((call) => call.opcode == 0x9115), isFalse);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Canon without its EOS remote commands falls back to a physical PTP test',
      () async {
        final link = _CameraLink(_Brand.canon)
          ..unavailableOperations.add(0x9114);
        link.addCard(1, const _Photo('BEFORE.JPG', 8));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('AFTER.JPG', 12));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('canon-standard');
          await link.dispose();
        });
        await camera.start('canon-standard');
        expect(prompted, isTrue);
        expect(
          (await camera.pending('canon-standard')).single.name,
          'AFTER.JPG',
        );
        expect(link.calls.any((call) => call.opcode == 0x9114), isFalse);
        expect(link.calls.any((call) => call.opcode == 0x9115), isFalse);
        _expectNoCaptureOrLock(link);
      },
    );

    for (final vendor in [0x04da, 0x33a2, 0x07b4]) {
      test(
        'brand $vendor without its vendor adapter must prove standard PTP physically',
        () async {
          final link = _CameraLink(_Brand.unknown)..vendorIdOverride = vendor;
          final camera = _transport(link, delay: (_) async {});
          addTearDown(link.dispose);
          await expectLater(
            camera.start('unsupported'),
            _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
          );
          expect(link.calls.any((call) => call.opcode == 0x1007), isTrue);
          expect(link.calls.any((call) => call.opcode == 0x100e), isFalse);
          expect(link.closed, ['unsupported']);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    for (final brand in [_Brand.panasonic, _Brand.olympus]) {
      test(
        '${brand.name} polls card shots and acknowledges without deleting originals',
        () async {
          final link = _CameraLink(brand)
            ..addCard(1, const _Photo('OLD.JPG', 24));
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('vendor');
            await link.dispose();
          });
          expect((await camera.start('vendor')).baselineCount, 1);
          expect(await camera.pending('vendor'), isEmpty);
          link.addCard(2, const _Photo('NEW.JPG', 24));
          final pending = await camera.pending('vendor');
          expect(pending.map((p) => p.name), ['NEW.JPG']);
          await camera.download('vendor', pending.single.id);
          await camera.acknowledge('vendor', [pending.single.id]);
          expect(await camera.pending('vendor'), isEmpty);
          expect(link.objects.keys, containsAll([1, 2]));
          _expectNoCaptureOrLock(link);
          expect(link.calls.where((c) => c.opcode == 0x940b), isEmpty);
          expect(
            link.calls
                .where((c) => c.opcode == 0x1016)
                .every((c) => c.params.single == 0xd052),
            isTrue,
          );
        },
      );

      test('${brand.name} prioritizes new shots over old photos', () async {
        final link = _CameraLink(brand)
          ..addCard(1, const _Photo('OLD.JPG', 24));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('both');
          await link.dispose();
        });
        await camera.start('both');
        link.addCard(2, const _Photo('NEW.JPG', 24));
        expect((await camera.pending('both')).first.name, 'NEW.JPG');
      });

      test(
        '${brand.name} checks recording mode on events between scans',
        () async {
          final link = _CameraLink(brand);
          final camera = _transport(
            link,
            cardScanInterval: const Duration(days: 1),
          );
          addTearDown(() async {
            await camera.stop('event-mode-change');
            await link.dispose();
          });
          await camera.start('event-mode-change');
          link.panasonicTarget = 1;
          link.olympusTarget = 1;
          link.addCard(3, const _Photo('HOST.JPG', 24));
          link.eventsController.add({
            'sessionId': 'event-mode-change',
            'type': 'ptpEvent',
            'data': _usbEvent(brand == _Brand.panasonic ? 0xc108 : 0xc102, 3),
          });
          await expectLater(
            camera.pending('event-mode-change'),
            _error('TETHER_MODE_CHANGED'),
          );
          expect(link.metadataHandles, isNot(contains(3)));
          expect(link.downloads, isEmpty);
        },
      );

      test('${brand.name} stops polling when card recording changes', () async {
        final link = _CameraLink(brand);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('changed');
          await link.dispose();
        });
        await camera.start('changed');
        link.panasonicTarget = 1;
        link.olympusTarget = 1;
        link.addCard(3, const _Photo('HOST.JPG', 24));
        await expectLater(
          camera.pending('changed'),
          _error('TETHER_MODE_CHANGED'),
        );
        expect(link.downloads, isEmpty);
        expect(link.calls.where((c) => c.opcode == 0x940b), isEmpty);
      });
    }

    for (final target in [1, 3, 65535]) {
      test(
        'LUMIX rejects unverified target $target without a setter',
        () async {
          final link = _CameraLink(_Brand.panasonic)..panasonicTarget = target;
          final camera = _transport(link);
          addTearDown(link.dispose);
          await expectLater(
            camera.start('target'),
            _error('TETHER_CAMERA_SETTING_REQUIRED'),
          );
          expect(link.calls.map((c) => c.opcode), [0x1001, 0x940a]);
          expect(link.closed, ['target']);
        },
      );
    }

    test('LUMIX accepts SD + PC without changing the destination', () async {
      final link = _CameraLink(_Brand.panasonic)..panasonicTarget = 2;
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('both-target');
        await link.dispose();
      });
      await camera.start('both-target');
      expect(link.panasonicTarget, 2);
      expect(link.calls.where((c) => c.opcode == 0x940b), isEmpty);
    });

    test('LUMIX GH5 known USB firmware may omit capture capability', () async {
      final link = _CameraLink(_Brand.panasonic)
        ..productId = 0x2382
        ..unavailableOperations.add(0x9404);
      final camera = _transport(link);
      addTearDown(() async {
        await camera.stop('lumix-fixup');
        await link.dispose();
      });
      await camera.start('lumix-fixup');
      link.addCard(41, const _Photo('GH5.JPG', 32));
      final shot = (await camera.pending('lumix-fixup')).single;
      await camera.download('lumix-fixup', shot.id);
      expect(link.downloads.single.handle, 41);
      await camera.acknowledge('lumix-fixup', [shot.id]);
      expect(
        link.calls.where((c) => c.opcode == 0x9404 || c.opcode == 0x940b),
        isEmpty,
      );
    });

    test(
      'LUMIX workaround is not applied to unknown product or RAM target',
      () async {
        for (final link in [
          _CameraLink(_Brand.panasonic)..unavailableOperations.add(0x9404),
          _CameraLink(_Brand.panasonic)
            ..productId = 0x2382
            ..unavailableOperations.add(0x9404)
            ..panasonicTarget = 1,
        ]) {
          final camera = _transport(link, delay: (_) async {});
          await expectLater(
            camera.start('lumix-reject'),
            _error(
              link.productId == 0x2382
                  ? 'TETHER_CAMERA_SETTING_REQUIRED'
                  : 'TETHER_PHYSICAL_SHUTTER_UNVERIFIED',
            ),
          );
          expect(
            link.calls.where((c) => c.opcode == 0x9404 || c.opcode == 0x940b),
            isEmpty,
          );
          await link.dispose();
        }
      },
    );

    test(
      'LUMIX verifies an unadvertised target read without any setter',
      () async {
        final link = _CameraLink(_Brand.panasonic)
          ..hiddenOperations.add(0x940a);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('hidden-lumix');
          await link.dispose();
        });
        await camera.start('hidden-lumix');
        link.addCard(43, const _Photo('NEW.RW2', 24));
        final shot = (await camera.pending('hidden-lumix')).single;
        expect(shot.name, 'NEW.RW2');
        await camera.download('hidden-lumix', shot.id);
        expect(link.downloads.single.handle, 43);
        expect(
          link.calls.where((c) => c.opcode == 0x9404 || c.opcode == 0x940b),
          isEmpty,
        );
      },
    );

    test('LUMIX rejects an unadvertised and unsupported target read', () async {
      final link = _CameraLink(_Brand.panasonic)
        ..hiddenOperations.add(0x940a)
        ..panasonicTargetRejection = 0x2005;
      final camera = _transport(link, delay: (_) async {});
      addTearDown(link.dispose);
      await expectLater(
        camera.start('no-lumix-target'),
        _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
      );
      expect(link.closed, ['no-lumix-target']);
      expect(
        link.calls.where((c) => c.opcode == 0x9404 || c.opcode == 0x940b),
        isEmpty,
      );
    });

    test('LUMIX malformed target data closes without guessing', () async {
      final link = _CameraLink(_Brand.panasonic)..panasonicTargetReply = [0, 0];
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(camera.start('bad'), throwsFormatException);
      expect(link.closed, ['bad']);
    });

    test('vendor RAM/preview hints never become card photographs', () async {
      for (final brand in [_Brand.panasonic, _Brand.olympus]) {
        final link = _CameraLink(brand)..panasonicTarget = 2;
        final camera = _transport(link);
        await camera.start('hints');
        link.eventsController.add({
          'sessionId': 'hints',
          'type': 'ptpEvent',
          'data': _usbEvent(brand == _Brand.panasonic ? 0xc109 : 0xc004, 999),
        });
        expect(await camera.pending('hints'), isEmpty);
        expect(link.metadataHandles, isNot(contains(999)));
        link.addCard(2, const _Photo('CARD.JPG', 24));
        expect((await camera.pending('hints')).single.name, 'CARD.JPG');
        await camera.stop('hints');
        await link.dispose();
      }
    });

    test(
      'OM control-off notification restores and releases the connection',
      () async {
        final link = _CameraLink(_Brand.olympus);
        final camera = _transport(link);
        addTearDown(link.dispose);
        await camera.start('off');
        link.eventsController.add({
          'sessionId': 'off',
          'type': 'ptpEvent',
          'data': _usbEvent(0xc105, 0),
        });
        await camera.stop('off');
        expect(link.olympusControl, 2);
        expect(link.closed, ['off']);
      },
    );

    test(
      'OM waits for delayed control transitions and refreshes real card storage',
      () async {
        final link = _CameraLink(_Brand.olympus)
          ..olympusTransitionReads = 4
          ..olympusPlaceholderStorage = true
          ..olympusRejectPlaceholderHandles = true;
        link.storages.clear();
        link.addCard(
          50,
          const _Photo('OLD.JPG', 24, storage: 0x10001),
          storage: 0x10001,
        );
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('om-delayed');
          await link.dispose();
        });
        final session = await camera.start('om-delayed');
        expect(session.baselineCount, 1);
        expect(link.olympusControl, 1);
        expect(await camera.pending('om-delayed'), isEmpty);
        link.addCard(
          51,
          const _Photo('NEW.JPG', 24, storage: 0x10001),
          storage: 0x10001,
        );
        final shot = (await camera.pending('om-delayed')).single;
        expect(shot.name, 'NEW.JPG');
        await camera.download('om-delayed', shot.id);
        await camera.acknowledge('om-delayed', [shot.id]);
        await camera.stop('om-delayed');
        expect(link.olympusControl, 2);
        expect(
          link.calls.where((c) => c.opcode == 0x1016).map((c) => c.data!.first),
          [1, 2],
        );
      },
    );

    for (final brand in [_Brand.panasonic, _Brand.olympus]) {
      test(
        '${brand.name} ignores virtual store in both scans and object events',
        () async {
          final link = _CameraLink(brand);
          link.addCard(
            60,
            const _Photo('PREVIEW.JPG', 24, storage: 0x80000001),
            storage: 0x80000001,
          );
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('virtual');
            await link.dispose();
          });
          final session = await camera.start('virtual');
          expect(session.baselineCount, 0);
          link.eventsController.add({
            'sessionId': 'virtual',
            'type': 'ptpEvent',
            'data': _usbEvent(brand == _Brand.panasonic ? 0xc108 : 0xc102, 60),
          });
          link.addCard(61, const _Photo('CARD.JPG', 24));
          final photos = await camera.pending('virtual');
          expect(photos.map((photo) => photo.name), ['CARD.JPG']);
          expect(
            link.calls.where(
              (c) => c.opcode == 0x1007 && c.params.first == 0x80000001,
            ),
            isEmpty,
          );
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test('OM restores the original connection mode after stop', () async {
      final link = _CameraLink(_Brand.olympus);
      final camera = _transport(link);
      addTearDown(link.dispose);
      await camera.start('om');
      expect(link.olympusControl, 1);
      await camera.stop('om');
      expect(link.olympusControl, 2);
      final writes = link.calls.where((c) => c.opcode == 0x1016).toList();
      expect(writes.map((c) => c.params), [
        [0xd052],
        [0xd052],
      ]);
      expect(writes.map((c) => c.data!.first), [1, 2]);
      expect(link.closed, ['om']);
    });

    test(
      'OM does not write or restore a connection already in PC mode',
      () async {
        final link = _CameraLink(_Brand.olympus)..olympusControl = 1;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await camera.start('existing-pc');
        await camera.stop('existing-pc');
        expect(link.olympusControl, 1);
        expect(link.calls.where((c) => c.opcode == 0x1016), isEmpty);
      },
    );

    test('OM refuses host-only recording before connection writes', () async {
      final link = _CameraLink(_Brand.olympus)..olympusTarget = 1;
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(
        camera.start('host'),
        _error('TETHER_CAMERA_SETTING_REQUIRED'),
      );
      expect(link.calls.where((c) => c.opcode == 0x1016), isEmpty);
      expect(link.olympusControl, 2);
    });

    for (final rejectValues in [false, true]) {
      test(
        'OM accepts alternate PTP dialect and directly verifies omitted properties: $rejectValues',
        () async {
          final link = _CameraLink(_Brand.olympus)
            ..olympusAlternateDialect = true
            ..olympusAdvertiseProperties = false
            ..olympusRejectPropertyValues = rejectValues;
          if (!rejectValues) link.hiddenOperations.add(0x1015);
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('om-probe');
            await link.dispose();
          });
          await camera.start('om-probe');
          expect(link.olympusControl, 1);
          link.addCard(44, const _Photo('NEW.ORF', 24));
          final shot = (await camera.pending('om-probe')).single;
          expect(shot.name, 'NEW.ORF');
          await camera.download('om-probe', shot.id);
          await camera.acknowledge('om-probe', [shot.id]);
          await camera.stop('om-probe');
          expect(link.olympusControl, 2);
          expect(
            link.calls.where((c) => c.opcode == 0x9481 || c.opcode == 0x948a),
            isEmpty,
          );
        },
      );
    }

    test(
      'OM rejects a host-only target even with descriptor fallback',
      () async {
        final link = _CameraLink(_Brand.olympus)
          ..olympusRejectPropertyValues = true
          ..olympusTarget = 1;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('om-unsafe-descriptor'),
          _error('TETHER_CAMERA_SETTING_REQUIRED'),
        );
        expect(link.calls.where((c) => c.opcode == 0x1016), isEmpty);
      },
    );

    test(
      'OM refuses read-only or non-reversible control descriptors',
      () async {
        for (final link in [
          _CameraLink(_Brand.olympus)..olympusWritable = false,
          _CameraLink(_Brand.olympus)..olympusChoices = [1],
          _CameraLink(_Brand.olympus)
            ..olympusAdvertiseProperties = false
            ..olympusMissingDescriptor = true,
        ]) {
          final camera = _transport(link, delay: (_) async {});
          await expectLater(
            camera.start('unsafe'),
            _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
          );
          expect(link.calls.where((c) => c.opcode == 0x1016), isEmpty);
          await link.dispose();
        }
      },
    );

    test(
      'OM failed connection readback still attempts restoration and closes',
      () async {
        final link = _CameraLink(_Brand.olympus)..olympusAcceptStart = false;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('failed'),
          _error('TETHER_CAMERA_SETTING_REQUIRED'),
        );
        expect(
          link.calls.where((c) => c.opcode == 0x1016).map((c) => c.data!.first),
          [1, 2],
        );
        expect(link.closed, ['failed']);
      },
    );

    test(
      'OM restoration failure is visible and still closes the native session',
      () async {
        final link = _CameraLink(_Brand.olympus)..olympusAcceptRestore = false;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await camera.start('restore');
        await expectLater(
          camera.stop('restore'),
          _error('TETHER_RELEASE_INCOMPLETE'),
        );
        expect(link.closed, ['restore']);
      },
    );

    test(
      'OM physical disconnect never attempts a write to a disconnected body',
      () async {
        final link = _CameraLink(_Brand.olympus);
        final camera = _transport(link);
        addTearDown(link.dispose);
        await camera.start('unplug');
        link.eventsController.add({
          'sessionId': 'unplug',
          'type': 'disconnected',
        });
        await camera.stop('unplug');
        expect(
          link.calls.where((c) => c.opcode == 0x1016).map((c) => c.data!.first),
          [1],
        );
        expect(link.closed, ['unplug']);
      },
    );

    test(
      'Pentax file-only PTP fails unless a physical-shutter card photo appears',
      () async {
        final link = _CameraLink(_Brand.pentax);
        final camera = _transport(link, delay: (_) async {});
        addTearDown(link.dispose);
        await expectLater(
          camera.start('pentax'),
          _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
        );
        expect(link.calls.any((call) => call.opcode == 0x1007), isTrue);
        expect(link.calls.any((call) => call.opcode == 0x100e), isFalse);
        expect(link.closed, ['pentax']);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Pentax capability-confirmed connection uses only read-only card commands',
      () async {
        final link = _CameraLink(_Brand.pentax)..physicalShutter = 'supported';
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('pentax');
          await link.dispose();
        });
        await camera.start('pentax');
        link.addCard(7, const _Photo('IMGP0007.JPG', 24));
        expect((await camera.pending('pentax')).single.name, 'IMGP0007.JPG');
        expect(
          link.calls.every(
            (c) => const {0x1001, 0x1004, 0x1007, 0x1008}.contains(c.opcode),
          ),
          isTrue,
        );
      },
    );

    for (final cameraProfile in [
      ('Samsung NX1', 26),
      ('Parrot camera', 27),
      ('Kodak camera', 1),
      ('Epson camera', 2),
    ]) {
      test(
        '${cameraProfile.$1} standard PTP uses a physical-shutter proof without vendor commands',
        () async {
          final link = _CameraLink(_Brand.unknown)
            ..model = cameraProfile.$1
            ..vendorIdOverride = 0x1234
            ..vendorExtensionOverride = cameraProfile.$2;
          link.addCard(1, const _Photo('BEFORE.JPG', 8));
          var prompted = false;
          final camera = _transport(
            link,
            delay: (duration) async {
              if (duration == const Duration(milliseconds: 750) && !prompted) {
                prompted = true;
                link.addCard(2, const _Photo('AFTER.JPG', 12));
              }
            },
          );
          addTearDown(() async {
            await camera.stop('generic-ptp');
            await link.dispose();
          });
          final session = await camera.start('generic-ptp');
          expect(session.baselineCount, 1);
          expect(prompted, isTrue);
          final pending = await camera.pending('generic-ptp');
          expect(pending.single.name, 'AFTER.JPG');
          expect(link.calls.any((call) => call.opcode == 0x100e), isFalse);
          expect(link.calls.any((call) => call.opcode >= 0x9000), isFalse);
          await camera.download('generic-ptp', pending.single.id);
          expect(link.downloads.single.handle, 2);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'Pentax file-only PTP is accepted only after a physical-shutter card photo',
      () async {
        final link = _CameraLink(_Brand.pentax)..model = 'PENTAX K-3 II';
        link.addCard(1, const _Photo('BEFORE.JPG', 8));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(2, const _Photo('AFTER.JPG', 12));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('pentax-passive');
          await link.dispose();
        });
        final session = await camera.start('pentax-passive');
        expect(session.baselineCount, 1);
        expect(prompted, isTrue);
        final pending = await camera.pending('pentax-passive');
        expect(pending.single.name, 'AFTER.JPG');
        expect(link.calls.every((call) => call.opcode < 0x9000), isTrue);
        await camera.download('pentax-passive', pending.single.id);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm USB tether mode receives a physical-shutter object event',
      () async {
        final link = _CameraLink(_Brand.fuji);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('fuji');
          await link.dispose();
        });
        final session = await camera.start('fuji');
        expect(session.name, contains('X-T5'));
        expect(session.baselineCount, 0);
        expect(
          link.calls.map((call) => call.opcode),
          containsAll([0x1001, 0x1015]),
        );
        // Read-only card polling is preferred when Fuji tether mode exposes
        // card handles, even though vendor notifications remain supported.
        expect(link.calls.any((call) => call.opcode == 0x1004), isTrue);

        link.objects[77] = const _Photo('FUJI0001.JPG', 12);
        link.eventsController.add({
          'sessionId': 'fuji',
          'type': 'ptpEvent',
          'data': _usbEvent(0xc004, 77),
        });
        await Future<void>.delayed(Duration.zero);
        final shot = (await camera.pending('fuji')).single;
        expect(shot.name, 'FUJI0001.JPG');
        await camera.download('fuji', shot.id);
        expect(link.downloads.single.handle, 77);
        expect(link.downloads.single.partialOpcode, isNull);
        await camera.acknowledge('fuji', [shot.id]);
        expect(await camera.pending('fuji'), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm card polling discovers photos without any event support',
      () async {
        final link = _CameraLink(_Brand.fuji)
          ..advertiseFujiEvents = false
          ..advertiseFujiMode = false;
        link.addCard(7, const _Photo('BEFORE.JPG', 16));
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('fuji-poll');
          await link.dispose();
        });
        final session = await camera.start('fuji-poll');
        expect(session.baselineCount, 1);
        // The baseline must never upload as a new photo.
        expect(await camera.pending('fuji-poll'), isEmpty);

        link.addCard(8, const _Photo('AFTER.JPG', 24));
        final found = await camera.pending('fuji-poll');
        expect(found.map((shot) => shot.name), ['AFTER.JPG']);
        await camera.download('fuji-poll', found.single.id);
        await camera.acknowledge('fuji-poll', [found.single.id]);
        expect(await camera.pending('fuji-poll'), isEmpty);
        expect(
          link.calls.where((call) => call.opcode == 0x1007).length,
          greaterThanOrEqualTo(2),
        );
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm refuses a mode without both card listing and photo events',
      () async {
        final link = _CameraLink(_Brand.fuji)
          ..advertiseFujiEvents = false
          ..unavailableOperations.addAll([0x1004, 0x1007]);
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('fuji-no-poll'),
          _error('TETHER_MODE_UNSUPPORTED'),
        );
        expect(link.calls.any((call) => call.opcode == 0x1004), isFalse);
      },
    );

    for (final storage in [0x10000001, 0xffffffff]) {
      test(
        'Fujifilm polls capture store $storage without storage IDs or events',
        () async {
          final link = _CameraLink(_Brand.fuji)
            ..advertiseFujiEvents = false
            ..unavailableOperations.add(0x1004)
            ..fujiPriority = null;
          if (storage == 0xffffffff) {
            link.fujiStoreRejections[0x10000001] = 0x2008;
          }
          link.addCard(11, const _Photo('BEFORE.JPG', 16), storage: storage);
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('fuji-store');
            await link.dispose();
          });
          final session = await camera.start('fuji-store');
          expect(session.baselineCount, 1);
          expect(await camera.pending('fuji-store'), isEmpty);
          link.addCard(12, const _Photo('AFTER.JPG', 24), storage: storage);
          // A stale temporary entry must not stop delivery of another shot.
          link.addCard(13, const _Photo('STALE.JPG', 24), storage: storage);
          link.metadataRejections[13] = 0x200f;
          // All-store listings can also include a preview frame.
          if (storage == 0xffffffff) {
            link.addCard(
              14,
              const _Photo('PREVIEW.JPG', 24, storage: 0x10000002),
              storage: storage,
            );
          }
          final shot = (await camera.pending('fuji-store')).single;
          expect(shot.name, 'AFTER.JPG');
          await camera.download('fuji-store', shot.id);
          expect(link.downloads.single.partialOpcode, isNull);
          await camera.acknowledge('fuji-store', [shot.id]);
          expect(await camera.pending('fuji-store'), isEmpty);
          expect(link.calls.where((c) => c.opcode == 0x1004), isEmpty);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'Fujifilm restores camera priority and confirms the readback',
      () async {
        final link = _CameraLink(_Brand.fuji)..fujiPriority = 2;
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('fuji-priority');
          await link.dispose();
        });
        await camera.start('fuji-priority');
        expect(link.fujiPriority, 1);
        expect(link.calls.where((c) => c.opcode == 0x1016).single.params, [
          0xd207,
        ]);
        _expectNoCaptureOrLock(link);
      },
    );

    test('Fujifilm rejects unconfirmed camera priority', () async {
      final link = _CameraLink(_Brand.fuji)
        ..fujiPriority = 2
        ..fujiAcceptPriorityRelease = false;
      final camera = _transport(link);
      addTearDown(link.dispose);
      await expectLater(
        camera.start('fuji-priority-failed'),
        _error('TETHER_CAMERA_SETTING_REQUIRED'),
      );
      _expectNoCaptureOrLock(link);
    });

    for (final eventType in ['catalogHint', 'catalogAdded']) {
      test(
        'Fujifilm $eventType recovers a missed raw ObjectAdded event',
        () async {
          final link = _CameraLink(_Brand.fuji);
          final camera = _transport(link);
          addTearDown(() async {
            await camera.stop('fuji-catalog');
            await link.dispose();
          });
          await camera.start('fuji-catalog');

          link.objects[91] = const _Photo('FUJI0091.JPG', 16);
          link.eventsController.add({
            'sessionId': 'fuji-catalog',
            'type': eventType,
            'handle': 91,
            'name': 'FUJI0091.JPG',
            'size': 16,
          });
          await Future<void>.delayed(Duration.zero);

          final shot = (await camera.pending('fuji-catalog')).single;
          expect(shot.name, 'FUJI0091.JPG');
          await camera.download('fuji-catalog', shot.id);
          expect(link.downloads.single.handle, 91);
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'catalog removal hint preserves old pending photo and generations a reused handle',
      () async {
        final link = _CameraLink(_Brand.fuji);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('fuji-reuse');
          await link.dispose();
        });
        await camera.start('fuji-reuse');

        link.objects[92] = const _Photo('FIRST.JPG', 10);
        link.eventsController.add({
          'sessionId': 'fuji-reuse',
          'type': 'catalogHint',
          'handle': 92,
          'name': 'FIRST.JPG',
          'size': 10,
        });
        await Future<void>.delayed(Duration.zero);
        final first = (await camera.pending('fuji-reuse')).single;

        link.eventsController.add({
          'sessionId': 'fuji-reuse',
          'type': 'catalogRemoved',
          'handle': 92,
        });
        link.objects[92] = const _Photo('SECOND.JPG', 11);
        link.eventsController.add({
          'sessionId': 'fuji-reuse',
          'type': 'catalogHint',
          'handle': 92,
          'name': 'SECOND.JPG',
          'size': 11,
        });
        await Future<void>.delayed(Duration.zero);

        final pending = await camera.pending('fuji-reuse');
        expect(pending, hasLength(2));
        expect(pending.map((item) => item.id).toSet(), hasLength(2));
        expect(
          pending.map((item) => item.name),
          containsAll(['FIRST.JPG', 'SECOND.JPG']),
        );
        expect(pending.first.id, first.id);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm verifies libgphoto2 D38C PC Mode and never probes D16E',
      () async {
        final link = _CameraLink(_Brand.fuji);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('fuji-pc-mode');
          await link.dispose();
        });
        await camera.start('fuji-pc-mode');
        expect(link.calls.where((call) => call.opcode == 0x1015).first.params, [
          0xd38c,
        ]);
        expect(
          link.calls
              .where((call) => call.opcode == 0x1015)
              .any((call) => call.params.contains(0xd16e)),
          isFalse,
        );
        expect(link.calls.where((call) => call.opcode == 0x1016), isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm rejects non-PC mode without changing camera settings',
      () async {
        final link = _CameraLink(_Brand.fuji)..fujiPcMode = 2;
        final camera = _transport(link);
        addTearDown(link.dispose);
        await expectLater(
          camera.start('fuji-not-pc-mode'),
          _error('TETHER_PHYSICAL_SHUTTER_UNVERIFIED'),
        );
        expect(link.calls.where((call) => call.opcode == 0x1016), isEmpty);
        expect(link.downloads, isEmpty);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm uses a read-only physical-shot fallback when D38C is unavailable',
      () async {
        final link = _CameraLink(_Brand.fuji)..fujiPcMode = null;
        link.addCard(7, const _Photo('BEFORE.JPG', 16));
        var prompted = false;
        final camera = _transport(
          link,
          delay: (duration) async {
            if (duration == const Duration(milliseconds: 750) && !prompted) {
              prompted = true;
              link.addCard(8, const _Photo('AFTER.JPG', 24));
            }
          },
        );
        addTearDown(() async {
          await camera.stop('fuji-d38c-fallback');
          await link.dispose();
        });
        final session = await camera.start('fuji-d38c-fallback');
        expect(session.baselineCount, 1);
        expect(prompted, isTrue);
        final pending = await camera.pending('fuji-d38c-fallback');
        expect(pending.single.name, 'AFTER.JPG');
        expect(
          link.calls.any(
            (call) => call.opcode == 0x1015 && call.params.single == 0xd38c,
          ),
          isTrue,
        );
        expect(link.calls.where((call) => call.opcode == 0x1016), isEmpty);
        await camera.download('fuji-d38c-fallback', pending.single.id);
        expect(link.downloads.single.handle, 8);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Fujifilm combined old-plus-new scope fails before receiving',
      () async {
        final link = _CameraLink(_Brand.fuji);
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(link.dispose);
        await expectLater(
          camera.start('fuji-all'),
          _error('TETHER_EXISTING_PHOTOS_UNAVAILABLE'),
        );
        expect(link.calls.map((call) => call.opcode), [0x1001]);
        expect(link.downloads, isEmpty);
      },
    );

    test(
      'non-Fuji native shutter support retains the standard card adapter',
      () async {
        final link = _CameraLink(_Brand.unknown)..physicalShutter = 'supported';
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('native-card');
          await link.dispose();
        });
        await camera.start('native-card');
        link.addCard(5, const _Photo('NEW.JPG', 8));
        final image = (await camera.pending('native-card')).single;
        await camera.download('native-card', image.id);
        expect(link.downloads.single.partialOpcode, 0x101b);
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'Stop during delayed native open prevents all later camera commands',
      () async {
        final link = _CameraLink(_Brand.nikon)..openGate = Completer<void>();
        final camera = _transport(link);
        addTearDown(link.dispose);
        final starting = camera.start('late');
        final failed = expectLater(starting, _error('LIVE_CAMERA_CANCELLED'));
        await link.openStarted.future;
        await camera.stop('late');
        link.openGate!.complete();
        await failed;
        expect(link.calls, isEmpty);
        expect(link.closed, contains('late'));
        link.openGate = null;
        await camera.start('next');
        expect(link.calls.every((call) => call.session == 'next'), isTrue);
        await camera.stop('next');
      },
    );

    test(
      'an old-session local-save ACK cannot send a completion command into the next camera session',
      () async {
        final link = _CameraLink(_Brand.canon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('next');
          await link.dispose();
        });
        await camera.start('old');
        link.objects[70] = const _Photo('HOST.JPG', 8);
        link.canonObjectEvents.add(_canonTransfer(70));
        final shot = (await camera.pending('old')).single;
        await camera.download('old', shot.id);
        await camera.stop('old');
        await camera.start('next');
        final commandsBeforeAck = link.calls.length;
        await camera.acknowledge('old', [shot.id]);
        expect(link.calls, hasLength(commandsBeforeAck));
        expect(link.acknowledgements.last.$1, 'old');
        expect(link.acknowledgements.last.$2, [shot.id]);
        expect(await camera.pending('next'), isEmpty);
      },
    );

    test(
      'detach prevents new commands but permits exact-token release of a staged photo',
      () async {
        final link = _CameraLink(_Brand.canon);
        final camera = _transport(link);
        addTearDown(() async {
          await camera.stop('detached');
          await link.dispose();
        });
        await camera.start('detached');
        link.addCard(1, const _Photo('NEW.JPG', 8));
        final shot = (await camera.pending('detached')).single;
        await camera.download('detached', shot.id);
        link.eventsController.add({
          'sessionId': 'detached',
          'type': 'disconnected',
        });
        final commandsBeforeAck = link.calls.length;
        await camera.acknowledge('detached', [shot.id]);
        expect(link.calls, hasLength(commandsBeforeAck));
        expect(link.acknowledgements.last.$2, [shot.id]);
        await expectLater(
          camera.pending('detached'),
          _error('USB_CAMERA_DISCONNECTED'),
        );
      },
    );
  });

  group('USB upload modes', () {
    for (final brand in [_Brand.canon, _Brand.nikon]) {
      test(
        '${brand.name} receives existing photos and every later shot in the same shooting session',
        () async {
          final link = _CameraLink(brand);
          link.addCard(1, const _Photo('OLD.JPG', 4));
          link.addCard(2, const _Photo('OLDER.NEF', 8));
          final camera = _transport(
            link,
            uploadMode: LiveCameraUploadMode.existingAndNew,
          );
          addTearDown(() async {
            await camera.stop('all-${brand.name}');
            await link.dispose();
          });
          final id = 'all-${brand.name}';
          final session = await camera.start(id);
          expect(session.uploadMode, LiveCameraUploadMode.existingAndNew);
          expect(session.baselineCount, 2);
          expect(session.message, contains('Existing photos'));
          // Startup enumerates handles without reading every old photo's info.
          expect(link.metadataHandles, isEmpty);
          expect((await camera.pending(id)).map((photo) => photo.name), [
            'OLD.JPG',
            'OLDER.NEF',
          ]);

          link.addCard(3, const _Photo('NEW.JPG', 12));
          final pending = await camera.pending(id);
          expect(pending.map((photo) => photo.name), [
            'NEW.JPG',
            'OLD.JPG',
            'OLDER.NEF',
          ]);
          for (final photo in pending) {
            await camera.download(id, photo.id);
            await camera.acknowledge(id, [photo.id]);
          }
          expect(await camera.pending(id), isEmpty);
          expect(link.downloads.map((photo) => photo.handle), [3, 1, 2]);
          expect(link.acknowledgements, hasLength(3));
          _expectNoCaptureOrLock(link);
        },
      );
    }

    test(
      'large initial cards use bounded batches and give new shots priority',
      () async {
        final link = _CameraLink(_Brand.nikon);
        for (var handle = 1; handle <= 4096; handle++) {
          link.addCard(handle, _Photo('OLD$handle.JPG', 8));
        }
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('large-card');
          await link.dispose();
        });
        final session = await camera.start('large-card');
        expect(session.baselineCount, 4096);
        expect(link.metadataHandles, isEmpty);
        expect(await camera.pending('large-card'), hasLength(8));
        expect(link.metadataHandles, hasLength(8));
        for (var check = 0; check < 6; check++) {
          await camera.pending('large-card');
        }
        // Slow downloads cannot make the timer index all 4,096 photos at once.
        expect(link.metadataHandles, hasLength(32));

        link.addCard(5000, const _Photo('SHUTTER.JPG', 16));
        link.nikonEvents.add((0x4002, [5000]));
        final pending = await camera.pending('large-card');
        expect(pending, hasLength(33));
        expect(pending.first.name, 'SHUTTER.JPG');
        expect(link.metadataHandles.last, 5000);
        await camera.download('large-card', pending.first.id);
        await camera.acknowledge('large-card', [pending.first.id]);
        expect((await camera.pending('large-card')).first.name, 'OLD1.JPG');
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'a pending new download cannot starve the remaining old-photo backlog',
      () async {
        final link = _CameraLink(_Brand.nikon);
        for (var handle = 1; handle <= 12; handle++) {
          link.addCard(handle, _Photo('OLD$handle.JPG', 4));
        }
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('backlog-fairness');
          await link.dispose();
        });
        await camera.start('backlog-fairness');
        final firstBatch = await camera.pending('backlog-fairness');
        expect(firstBatch, hasLength(8));
        link.addCard(20, const _Photo('RETRY_NEW.JPG', 8));
        expect(
          (await camera.pending('backlog-fairness')).first.name,
          'RETRY_NEW.JPG',
        );
        // Leave the new photo pending, as the controller does after a failed
        // download, and finish the old photos already available to it.
        for (final old in firstBatch) {
          await camera.download('backlog-fairness', old.id);
          await camera.acknowledge('backlog-fairness', [old.id]);
        }
        final next = await camera.pending('backlog-fairness');
        expect(next.map((photo) => photo.name), [
          'RETRY_NEW.JPG',
          'OLD9.JPG',
          'OLD10.JPG',
          'OLD11.JPG',
          'OLD12.JPG',
        ]);
      },
    );

    test(
      'a busy existing photo does not block later old files or a new shot',
      () async {
        final link = _CameraLink(_Brand.nikon);
        link.addCard(1, const _Photo('BUSY.JPG', 4));
        link.addCard(2, const _Photo('READY.JPG', 8));
        link.metadataRejections[1] = 0x2019;
        var now = DateTime.utc(2026, 11, 6);
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
          now: () => now,
        );
        addTearDown(() async {
          await camera.stop('old-busy');
          await link.dispose();
        });
        await camera.start('old-busy');
        expect((await camera.pending('old-busy')).single.name, 'READY.JPG');
        await camera.pending('old-busy');
        expect(
          link.metadataHandles.where((handle) => handle == 1),
          hasLength(1),
        );

        link.addCard(3, const _Photo('NEW.JPG', 12));
        final newer = (await camera.pending('old-busy')).first;
        expect(newer.name, 'NEW.JPG');
        await camera.download('old-busy', newer.id);
        await camera.acknowledge('old-busy', [newer.id]);
        link.metadataRejections.remove(1);
        now = now.add(const Duration(milliseconds: 500));
        expect(
          (await camera.pending('old-busy')).map((photo) => photo.name).toSet(),
          {'BUSY.JPG', 'READY.JPG'},
        );
      },
    );

    test(
      'productive non-photo batches continue promptly, retry-only batches do not spin',
      () async {
        final link = _CameraLink(_Brand.nikon);
        for (var handle = 1; handle <= 9; handle++) {
          link.addCard(handle, _Photo('FOLDER$handle', 0, format: 0x3001));
        }
        link.addCard(10, const _Photo('WAITING.JPG', 0));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
          now: () => DateTime.utc(2026, 11, 6),
        );
        final events = <LiveCameraEvent>[];
        final subscription = camera
            .eventsForSession('non-photos')
            .listen(events.add);
        addTearDown(() async {
          await camera.stop('non-photos');
          await subscription.cancel();
          await link.dispose();
        });
        await camera.start('non-photos');
        expect(await camera.pending('non-photos'), isEmpty);
        await Future<void>.delayed(Duration.zero);
        expect(
          events.where((event) => event.type == 'photosAvailable'),
          hasLength(1),
        );
        expect(link.metadataHandles, hasLength(8));
        events.clear();
        expect(await camera.pending('non-photos'), isEmpty);
        expect(await camera.pending('non-photos'), isEmpty);
        await Future<void>.delayed(Duration.zero);
        expect(
          events.where((event) => event.type == 'photosAvailable'),
          isEmpty,
        );
        expect(
          link.metadataHandles.where((handle) => handle == 10),
          hasLength(1),
        );
      },
    );

    test(
      'an oversized old photo is reported once without blocking later old or new files',
      () async {
        final link = _CameraLink(_Brand.nikon);
        link.addCard(1, const _Photo('OVERSIZED.TIF', 512 * 1024 * 1024 + 1));
        link.addCard(2, const _Photo('VALID.JPG', 8));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        final events = <LiveCameraEvent>[];
        final subscription = camera
            .eventsForSession('oversized-old')
            .listen(events.add);
        addTearDown(() async {
          await camera.stop('oversized-old');
          await subscription.cancel();
          await link.dispose();
        });
        await camera.start('oversized-old');
        final valid = (await camera.pending('oversized-old')).single;
        expect(valid.name, 'VALID.JPG');
        await camera.download('oversized-old', valid.id);
        await camera.acknowledge('oversized-old', [valid.id]);
        expect(await camera.pending('oversized-old'), isEmpty);
        await Future<void>.delayed(Duration.zero);
        final failures = events.where(
          (event) => event.code == 'TETHER_FILE_TOO_LARGE',
        );
        expect(failures, hasLength(1));
        expect(failures.single.message, contains('OVERSIZED.TIF'));
        expect(failures.single.message, contains('512 MB'));
        expect(
          link.metadataHandles.where((handle) => handle == 1),
          hasLength(1),
        );
        expect(link.downloads.map((photo) => photo.handle), [2]);
        expect(link.objects.containsKey(1), isTrue);

        link.addCard(3, const _Photo('NEW.JPG', 12));
        expect((await camera.pending('oversized-old')).single.name, 'NEW.JPG');
        _expectNoCaptureOrLock(link);
      },
    );

    test(
      'known sidecar files are ignored while unfinished old photos remain retryable',
      () async {
        final link = _CameraLink(_Brand.nikon);
        link.addCard(1, const _Photo('DSC_0001.XMP', 4));
        link.addCard(2, const _Photo('DSC_0001.THM', 4));
        link.addCard(3, const _Photo('WRITING.TMP', 4));
        link.addCard(4, const _Photo('PHOTO.JPG', 8));
        var now = DateTime.utc(2026, 11, 6);
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
          now: () => now,
        );
        addTearDown(() async {
          await camera.stop('sidecars');
          await link.dispose();
        });
        await camera.start('sidecars');
        expect((await camera.pending('sidecars')).single.name, 'PHOTO.JPG');
        await camera.pending('sidecars');
        expect(link.metadataHandles.where((handle) => handle <= 2), [1, 2]);
        link.objects[3] = const _Photo('FINISHED.JPG', 12);
        now = now.add(const Duration(milliseconds: 500));
        expect(
          (await camera.pending('sidecars')).map((photo) => photo.name).toSet(),
          {'PHOTO.JPG', 'FINISHED.JPG'},
        );
        expect(link.metadataHandles.where((handle) => handle <= 2), [1, 2]);
      },
    );

    test(
      'acknowledging a batch requests the next existing photos immediately',
      () async {
        final link = _CameraLink(_Brand.canon);
        for (var handle = 1; handle <= 10; handle++) {
          link.addCard(handle, _Photo('OLD$handle.JPG', 4));
        }
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        final events = <LiveCameraEvent>[];
        final subscription = camera
            .eventsForSession('backlog-ack')
            .listen(events.add);
        addTearDown(() async {
          await camera.stop('backlog-ack');
          await subscription.cancel();
          await link.dispose();
        });
        await camera.start('backlog-ack');
        final first = (await camera.pending('backlog-ack')).first;
        await camera.download('backlog-ack', first.id);
        await Future<void>.delayed(Duration.zero);
        events.clear();
        await camera.acknowledge('backlog-ack', [first.id]);
        await Future<void>.delayed(Duration.zero);
        expect(
          events.where((event) => event.type == 'photosAvailable'),
          hasLength(1),
        );
        expect(await camera.pending('backlog-ack'), hasLength(9));
        expect(link.downloads, hasLength(1));
        expect(link.calls.where((call) => call.opcode == 0x9117), isEmpty);
      },
    );

    test(
      'reconnecting preserves existing photo IDs and distinguishes a replacement capture',
      () async {
        final link = _CameraLink(_Brand.nikon);
        link.addCard(7, const _Photo('DSC_0001.JPG', 8));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('replacement');
          await link.dispose();
        });
        await camera.start('first');
        final first = (await camera.pending('first')).single;
        await camera.download('first', first.id);
        await camera.acknowledge('first', [first.id]);
        await camera.stop('first');
        await camera.start('reconnect');
        expect((await camera.pending('reconnect')).single.id, first.id);
        await camera.stop('reconnect');

        link.objects[7] = const _Photo(
          'DSC_0001.JPG',
          8,
          captured: '20261106T120000',
        );
        await camera.start('replacement');
        expect(
          (await camera.pending('replacement')).single.id,
          isNot(first.id),
        );
      },
    );

    test(
      'a removed backlog handle can become a later live shot when reused',
      () async {
        final link = _CameraLink(_Brand.nikon);
        for (var handle = 1; handle <= 12; handle++) {
          link.addCard(handle, _Photo('OLD$handle.JPG', 4));
        }
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(() async {
          await camera.stop('reused');
          await link.dispose();
        });
        await camera.start('reused');
        await camera.pending('reused');
        link.storages[1]!.remove(12);
        link.objects.remove(12);
        expect(await camera.pending('reused'), hasLength(11));
        link.addCard(12, const _Photo('REUSED.JPG', 12));
        final pending = await camera.pending('reused');
        expect(pending.first.name, 'REUSED.JPG');
        expect(pending, hasLength(12));
        expect(
          pending.map((photo) => photo.name),
          isNot(contains('OLD12.JPG')),
        );
      },
    );

    test('stop during backlog metadata prevents later camera work', () async {
      final link = _CameraLink(_Brand.nikon);
      for (var handle = 1; handle <= 12; handle++) {
        link.addCard(handle, _Photo('OLD$handle.JPG', 4));
      }
      final gate = Completer<void>();
      final started = Completer<void>();
      link.metadataGates[1] = gate;
      link.onMetadataRequest = (handle) {
        if (!started.isCompleted) started.complete();
      };
      final camera = _transport(
        link,
        uploadMode: LiveCameraUploadMode.existingAndNew,
      );
      addTearDown(link.dispose);
      await camera.start('stop-backlog');
      final pending = camera.pending('stop-backlog');
      final rejected = expectLater(pending, _error('LIVE_CAMERA_CANCELLED'));
      await started.future;
      await camera.stop('stop-backlog');
      gate.complete();
      await rejected;
      expect(link.metadataHandles, [1]);
      expect(link.downloads, isEmpty);
      expect(link.closed, contains('stop-backlog'));
      _expectNoCaptureOrLock(link);
    });

    test(
      'Sony existing-and-new fails before remote writes or consumptive reads',
      () async {
        final link = _CameraLink(_Brand.sony);
        link.addCard(1, const _Photo('OLD.JPG', 8));
        link.sonyMemory.add(const _Photo('PREVIOUS_RAM.JPG', 12));
        final camera = _transport(
          link,
          uploadMode: LiveCameraUploadMode.existingAndNew,
        );
        addTearDown(link.dispose);
        // Advertising generic card operations does not prove that Sony exposes
        // its card filesystem in this PC Remote shooting connection.
        expect(link.operations, containsAll([0x1004, 0x1007, 0x1008, 0x1009]));
        await expectLater(
          camera.start('sony-all'),
          _error('TETHER_EXISTING_PHOTOS_UNAVAILABLE'),
        );
        expect(link.calls.map((call) => call.opcode), [0x1001]);
        expect(link.sonyMemory.single.name, 'PREVIOUS_RAM.JPG');
        expect(link.downloads, isEmpty);
        expect(link.closed, contains('sony-all'));
        _expectNoCaptureOrLock(link);
      },
    );
  });

  group('native channel result validation', () {
    const channel = MethodChannel('airpix/otg_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test(
      'unknown native response codes are preserved but not successful',
      () async {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => <String, Object?>{'responseCode': 0x1001},
        );
        final reply = await MethodChannelPtpTetherLink().command('s', 0x1001);
        expect(reply.responseCode, 0x1001);
        expect(reply.succeeded, isFalse);
      },
    );

    test('a missing response cannot become PTP success', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => <String, Object?>{},
      );
      await expectLater(
        MethodChannelPtpTetherLink().command('s', 0x9114, params: [1]),
        _error('PTP_INVALID_RESPONSE'),
      );
    });

    test(
      'native download length mismatch is rejected with the exact transfer ID preserved',
      () async {
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'downloadPtpTetherObject') {
            return {'path': '/staged/file.jpg', 'size': 7};
          }
          return null;
        });
        final link = MethodChannelPtpTetherLink();
        await expectLater(
          link.download(
            's',
            transferId: 'delivery-17',
            handle: 7,
            name: 'A.JPG',
            expectedSize: 8,
          ),
          _error('CAMERA_IMPORT_FAILED'),
        );
        expect((calls.single.arguments as Map)['transferId'], 'delivery-17');
        await link.acknowledge('s', ['delivery-17']);
        expect(calls.last.method, 'acknowledgePtpTetherFiles');
        expect(calls.last.arguments, {
          'sessionId': 's',
          'ids': ['delivery-17'],
        });
      },
    );
  });
}

PtpTetherCameraTransport _transport(
  _CameraLink link, {
  LiveCameraUploadMode uploadMode = LiveCameraUploadMode.newShotsOnly,
  Future<bool> Function(OtgPickedFile)? stagedExists,
  DateTime Function()? now,
  Duration cardScanInterval = Duration.zero,
  Future<void> Function(Duration)? delay,
}) => PtpTetherCameraTransport(
  link: link,
  uploadMode: uploadMode,
  eventPollInterval: const Duration(days: 1),
  cardScanInterval: cardScanInterval,
  stopGracePeriod: const Duration(milliseconds: 5),
  delay: delay ?? (_) async {},
  stagedFileExists: stagedExists ?? (_) async => true,
  now: now,
);

Matcher _error(String code) => throwsA(
  isA<PlatformException>().having((error) => error.code, 'code', code),
);

void _expectNoCaptureOrLock(_CameraLink link) {
  const forbidden = {
    0x100b, // DeleteObject.
    0x100e, // InitiateCapture.
    0x100f, // InitiateOpenCapture.
    0x1010, // TerminateOpenCapture.
    0x910f, // EOS RemoteRelease.
    0x911b, // EOS SetUILock.
    0x9128, // EOS RemoteReleaseOn.
    0x9151, // EOS InitiateViewfinder.
    0x9207, // Sony shutter/control buttons.
  };
  expect(link.calls.where((call) => forbidden.contains(call.opcode)), isEmpty);
  expect(
    link.calls.where((call) => call.opcode == 0x90c2 && call.params.first != 0),
    isEmpty,
  );
}

enum _Brand { canon, nikon, sony, fuji, panasonic, olympus, pentax, unknown }

class _Photo {
  const _Photo(
    this.name,
    this.size, {
    this.captured = '20261105T120000',
    this.format = 0x3801,
    this.storage = 1,
  });
  final String name;
  final int size;
  final String captured;
  final int format;
  final int storage;
}

class _Call {
  _Call(this.session, this.opcode, this.params, this.data);
  final String session;
  final int opcode;
  final List<int> params;
  final Uint8List? data;
}

class _Download {
  _Download(
    this.session,
    this.transferId,
    this.handle,
    this.expectedSize,
    this.partialOpcode,
  );
  final String session;
  final String transferId;
  final int handle;
  final int expectedSize;
  final int? partialOpcode;
}

/// Deliberately implements a camera's wire responses, not the adapter's methods.
/// Any guessed opcode or unadvertised write makes the test fail immediately.
class _CameraLink implements PtpTetherLink {
  _CameraLink(this.brand)
    : model = switch (brand) {
        _Brand.canon => 'Canon EOS R8',
        _Brand.nikon => 'Nikon Z6',
        _Brand.sony => 'ILCE-7M4',
        _Brand.fuji => 'FUJIFILM X-T5',
        _Brand.panasonic => 'DC-GH5',
        _Brand.olympus => 'OM-1',
        _Brand.pentax => 'PENTAX K-1',
        _Brand.unknown => 'Unprofiled Camera',
      };

  final _Brand brand;
  String model;
  int? vendorIdOverride;
  int productId = 0;
  PlatformException? nativeCommandFailure;
  String physicalShutter = 'unknown';
  final eventsController = StreamController<Map<Object?, Object?>>.broadcast(
    sync: true,
  );
  final calls = <_Call>[];
  final downloads = <_Download>[];
  final acknowledgements = <(String, List<String>)>[];
  final closed = <String>[];
  final timeline = <String>[];
  final metadataHandles = <int>[];
  final metadataRejections = <int, int>{};
  final metadataFailures = <int, PlatformException>{};
  final metadataGates = <int, Completer<void>>{};
  void Function(int handle)? onMetadataRequest;
  final unavailableOperations = <int>{};
  final additionalOperations = <int>{};
  int? leicaCloseRejection;
  bool leicaOpened = false;
  bool leicaStorageAfterOpen = false;
  final hiddenOperations = <int>{};
  int? vendorExtensionOverride;
  final storages = <int, List<int>>{1: []};
  final objects = <int, _Photo>{};
  final canonObjectEvents = <Uint8List>[];
  final nikonEvents = <(int, List<int>)>[];
  final sonyMemory = Queue<_Photo>();
  final sonyExtensionReplies = Queue<Uint8List>();
  final sonyPropertyReplies = Queue<Uint8List>();
  final sonyQxPhases = <int>[];
  Uint8List? sonyQxVendorCodesReply;
  Uint8List? sonyQxPropertiesReply;
  int? sonyV3Rejection;
  int? sonyPropertyParameterRejection;
  int sonyStartupBusyReplies = 0;
  int? sonyPriorityParameterRejection;
  int canonDestination = 2;
  List<int> canonChoices = [1, 2, 4];
  int sonyPriority = 0;
  bool sonyPriorityWritable = true;
  int sonyDestination = 17;
  int? sonyMemoryOverride;
  int? fujiPcMode = 1;
  int? fujiPriority = 1;
  bool fujiAcceptPriorityRelease = true;
  final fujiStoreRejections = <int, int>{};
  int panasonicTarget = 0;
  List<int>? panasonicTargetReply;
  int? panasonicTargetRejection;
  int olympusControl = 2;
  int olympusTransitionReads = 0;
  int olympusTransitionRemaining = 0;
  int? olympusPendingControl;
  bool olympusPlaceholderStorage = false;
  bool olympusRejectPlaceholderHandles = false;
  int olympusTarget = 2;
  bool olympusWritable = true;
  bool olympusAdvertiseProperties = true;
  bool olympusMissingDescriptor = false;
  bool olympusRejectPropertyValues = false;
  bool olympusAlternateDialect = false;
  bool olympusAcceptStart = true;
  bool olympusAcceptRestore = true;
  List<int> olympusChoices = [1, 2];
  bool advertiseFujiEvents = true;
  bool advertiseFujiMode = true;
  int busyStorageResponses = 0;
  List<int> sonyDestinationChoices = [1, 16, 17];
  bool acceptPropertyWrites = true;
  Completer<void>? openGate;
  final openStarted = Completer<void>();

  Set<int> get operations => <int>{
    0x1001,
    0x1004,
    0x1007,
    0x1008,
    0x1009,
    0x101b,
    if (brand == _Brand.canon) ...{0x9110, 0x9114, 0x9115, 0x9116, 0x9117},
    if (brand == _Brand.nikon) ...{0x90c2, 0x90c7, 0x941c},
    if (brand == _Brand.sony) ...{0x9201, 0x9202, 0x9205, 0x9209},
    if (brand == _Brand.fuji) ...{0x1015, 0x1016},
    if (brand == _Brand.panasonic) ...{0x9404, 0x940a},
    if (brand == _Brand.olympus) ...{
      if (olympusAlternateDialect) 0x948a else 0x9486,
      0x1014,
      0x1015,
      0x1016,
    },
    ...additionalOperations,
  }.difference(unavailableOperations);

  void addCard(int handle, _Photo photo, {int storage = 1}) {
    storages.putIfAbsent(storage, () => []).add(handle);
    objects[handle] = photo;
  }

  Future<void> dispose() => eventsController.close();

  @override
  Stream<Map<Object?, Object?>> events(String sessionId) =>
      eventsController.stream;

  @override
  Future<PtpTetherConnection> open(String sessionId) async {
    if (!openStarted.isCompleted) openStarted.complete();
    await openGate?.future;
    return PtpTetherConnection(
      sessionId: sessionId,
      cameraId: 'camera-${brand.name}',
      name: model,
      vendorId:
          vendorIdOverride ??
          (switch (brand) {
            _Brand.canon => 0x04a9,
            _Brand.nikon => 0x04b0,
            _Brand.sony => 0x054c,
            _Brand.fuji => 0x04cb,
            _Brand.panasonic => 0x04da,
            _Brand.olympus => 0x33a2,
            _Brand.pentax => 0x0a17,
            _Brand.unknown => 0,
          }),
      productId: productId,
      physicalShutter: physicalShutter,
    );
  }

  PtpTetherResponse _ok([List<int> data = const []]) =>
      PtpTetherResponse(responseCode: 0x2001, data: Uint8List.fromList(data));

  @override
  Future<PtpTetherResponse> command(
    String sessionId,
    int opcode, {
    List<int> params = const [],
    Uint8List? outData,
  }) async {
    calls.add(_Call(sessionId, opcode, List.of(params), outData));
    timeline.add('command:${opcode.toRadixString(16)}');
    if (nativeCommandFailure != null) throw nativeCommandFailure!;
    if (!operations.contains(opcode)) {
      throw StateError(
        'Unadvertised camera command ${opcode.toRadixString(16)}',
      );
    }
    switch (opcode) {
      case 0x1001:
        return _ok(_deviceInfo());
      case 0x9005:
        expect(vendorIdOverride, 0x1a98);
        expect(params, [0]);
        leicaOpened = true;
        if (leicaStorageAfterOpen) {
          unavailableOperations.removeAll([0x1004, 0x1007, 0x1008, 0x1009]);
        }
        return _ok();
      case 0x9006:
        expect(vendorIdOverride, 0x1a98);
        expect(params, isEmpty);
        if (leicaCloseRejection != null) {
          return PtpTetherResponse(responseCode: leicaCloseRejection!);
        }
        leicaOpened = false;
        return _ok();
      case 0x1004:
        if (busyStorageResponses > 0) {
          busyStorageResponses--;
          return PtpTetherResponse(responseCode: 0x2019);
        }
        if (brand == _Brand.olympus &&
            olympusPlaceholderStorage &&
            olympusControl == 2) {
          return _ok(_array32([1]));
        }
        return _ok(_array32(storages.keys.toList()));
      case 0x1007:
        expect(params.sublist(1), [0, 0]);
        if (brand == _Brand.olympus &&
            olympusRejectPlaceholderHandles &&
            olympusControl == 2 &&
            params.first == 1) {
          return PtpTetherResponse(responseCode: 0x2008);
        }
        final rejection = fujiStoreRejections[params.first];
        if (brand == _Brand.fuji && rejection != null) {
          return PtpTetherResponse(responseCode: rejection);
        }
        return _ok(_array32(storages[params.first] ?? []));
      case 0x1008:
        metadataHandles.add(params.single);
        onMetadataRequest?.call(params.single);
        await metadataGates[params.single]?.future;
        final failure = metadataFailures[params.single];
        if (failure != null) throw failure;
        final rejected = metadataRejections[params.single];
        if (rejected != null) return PtpTetherResponse(responseCode: rejected);
        final photo = params.single == 0xffffc001
            ? sonyMemory.first
            : objects[params.single];
        if (photo == null) return PtpTetherResponse(responseCode: 0x2009);
        return _ok(_objectInfo(photo));
      case 0x9114:
      case 0x9115:
      case 0x9117:
      case 0x90c2:
      case 0x9201:
        return _ok();
      case 0x9116:
        final payload = <int>[
          ..._block(0xc189, [..._u32(0xd11c), ..._u32(canonDestination)]),
          ..._block(0xc18a, [
            ..._u32(0xd11c),
            ..._u32(3),
            ..._u32(canonChoices.length),
            for (final value in canonChoices) ..._u32(value),
          ]),
          for (final event in canonObjectEvents) ...event,
          ..._u32(8),
          ..._u32(0),
        ];
        canonObjectEvents.clear();
        return _ok(payload);
      case 0x9110:
        expect(outData, isNotNull);
        final data = ByteData.sublistView(outData!);
        expect(data.getUint32(0, Endian.little), 12);
        expect(data.getUint32(4, Endian.little), 0xd11c);
        final choice = data.getUint32(8, Endian.little);
        expect(canonChoices, contains(choice));
        if (acceptPropertyWrites) canonDestination = choice;
        return _ok();
      case 0x941c:
        final data = <int>[
          ..._u16(nikonEvents.length),
          0,
          0,
          for (final event in nikonEvents) ...[
            ..._u16(event.$1),
            ..._u16(event.$2.length),
            for (final parameter in event.$2) ..._u32(parameter),
          ],
        ];
        nikonEvents.clear();
        return _ok(data);
      case 0x90c7:
        final data = <int>[
          ..._u16(nikonEvents.length),
          for (final event in nikonEvents) ...[
            ..._u16(event.$1),
            ..._u32(event.$2.first),
          ],
        ];
        nikonEvents.clear();
        return _ok(data);
      case 0x96fe:
        expect(brand, _Brand.sony);
        expect(params.length, 3);
        expect(params.sublist(1), [0xda01, 0xda01]);
        expect([1, 2, 3], contains(params.first));
        sonyQxPhases.add(params.first);
        return _ok();
      case 0x96fd:
        expect(brand, _Brand.sony);
        expect(params, [0xc8]);
        // Upstream QX capability discovery adds advertised vendor operations
        // to DeviceInfo before requesting 0x96F6.
        additionalOperations.add(0x96f6);
        return _ok(
          sonyQxVendorCodesReply ??
              [
                ..._u16(0xc8),
                ..._array16([0x96f6, 0x1001, 0x4002, 0x5001]),
                ..._array16([0x5002]),
              ],
        );
      case 0x96f6:
        expect(brand, _Brand.sony);
        expect(params, isEmpty);
        return _ok(
          sonyQxPropertiesReply ??
              [
                ..._u32(1),
                ..._u32(0),
                ..._u16(0x5001),
                ..._u16(4),
                0,
                2,
                ..._u16(0),
                ..._u16(0),
                0,
              ],
        );
      case 0x9202:
        if (params.length == 2 && sonyV3Rejection != null) {
          return PtpTetherResponse(responseCode: sonyV3Rejection!);
        }
        if (sonyExtensionReplies.isNotEmpty) {
          return _ok(sonyExtensionReplies.removeFirst());
        }
        return _ok([
          ..._u16(params.length == 1 ? 0xc8 : 0x12c),
          ..._array16([0x9205, 0x9209]),
          ..._array16([0xd215, 0xd222, 0xd25a]),
        ]);
      case 0x9209:
        if (sonyStartupBusyReplies > 0) {
          sonyStartupBusyReplies--;
          return PtpTetherResponse(responseCode: 0x2019);
        }
        if (params.isNotEmpty && sonyPropertyParameterRejection != null) {
          return PtpTetherResponse(
            responseCode: sonyPropertyParameterRejection!,
          );
        }
        if (sonyPropertyReplies.isNotEmpty) {
          return _ok(sonyPropertyReplies.removeFirst());
        }
        final memory =
            sonyMemoryOverride ??
            (sonyMemory.isEmpty ? 0 : 0x8000 + sonyMemory.length);
        return _ok([
          ..._u32(3),
          ..._u32(0),
          ..._sonyProperty(0xd25a, 2, sonyPriority, [
            0,
            1,
          ], writable: sonyPriorityWritable),
          ..._sonyProperty(0xd222, 4, sonyDestination, sonyDestinationChoices),
          ..._sonyProperty(0xd215, 4, memory, null, writable: false),
        ]);
      case 0x940a:
        expect(brand, _Brand.panasonic);
        expect(params, [0x08000090]);
        if (panasonicTargetRejection != null) {
          return PtpTetherResponse(responseCode: panasonicTargetRejection!);
        }
        return _ok(
          panasonicTargetReply ??
              [..._u32(0x08000091), ..._u32(2), ..._u16(panasonicTarget)],
        );
      case 0x1014:
        expect(brand, _Brand.olympus);
        expect([0xd052, 0xd0dc], contains(params.single));
        if (olympusMissingDescriptor) {
          return PtpTetherResponse(responseCode: 0x200a);
        }
        if (params.single == 0xd0dc) {
          return _ok([
            ..._u16(0xd0dc),
            ..._u16(4),
            0,
            ..._u16(2),
            ..._u16(olympusTarget),
            0,
          ]);
        }
        if (olympusPendingControl != null) {
          if (olympusTransitionRemaining > 0) {
            olympusTransitionRemaining--;
          } else {
            olympusControl = olympusPendingControl!;
            olympusPendingControl = null;
          }
        }
        return _ok([
          ..._u16(0xd052),
          ..._u16(4),
          olympusWritable ? 1 : 0,
          ..._u16(2),
          ..._u16(olympusControl),
          2,
          ..._u16(olympusChoices.length),
          for (final value in olympusChoices) ..._u16(value),
        ]);
      case 0x1016:
        if (brand == _Brand.fuji) {
          expect(params, [0xd207]);
          expect(outData, [1, 0]);
          if (fujiAcceptPriorityRelease) fujiPriority = 1;
          return _ok();
        }
        expect(brand, _Brand.olympus);
        expect(params, [0xd052]);
        final value = PtpTetherCodec.decodeValue(4, outData!) as int;
        expect([1, 2], contains(value));
        if ((value == 1 && olympusAcceptStart) ||
            (value == 2 && olympusAcceptRestore)) {
          if (olympusTransitionReads > 0) {
            olympusPendingControl = value;
            olympusTransitionRemaining = olympusTransitionReads;
          } else {
            olympusControl = value;
          }
        }
        return _ok();
      case 0x1015:
        if (brand == _Brand.olympus) {
          expect([0xd052, 0xd0dc], contains(params.single));
          if (olympusRejectPropertyValues) {
            return PtpTetherResponse(responseCode: 0x200a);
          }
          return _ok(
            _u16(params.single == 0xd052 ? olympusControl : olympusTarget),
          );
        }
        expect(brand, _Brand.fuji);
        if (params.single == 0xd207) {
          final priority = fujiPriority;
          if (priority == null) return PtpTetherResponse(responseCode: 0x200a);
          return _ok(_u16(priority));
        }
        expect(params, [PtpTetherPropertyCode.fujiPcMode]);
        final mode = fujiPcMode;
        if (mode == null) return PtpTetherResponse(responseCode: 0x200a);
        return _ok(_u16(mode));
      case 0x9205:
        if (params.first == 0xd222) {
          final value = ByteData.sublistView(
            outData!,
          ).getUint16(0, Endian.little);
          expect(sonyDestinationChoices, contains(value));
          if (acceptPropertyWrites) sonyDestination = value;
        } else if (params.first == 0xd25a) {
          expect(outData, [0]);
          if (params.length == 2 && sonyPriorityParameterRejection != null) {
            return PtpTetherResponse(
              responseCode: sonyPriorityParameterRejection!,
            );
          }
          if (acceptPropertyWrites) sonyPriority = 0;
        } else {
          fail('Unimplemented Sony property write');
        }
        return _ok();
      default:
        throw StateError(
          'Unexpected camera command ${opcode.toRadixString(16)}',
        );
    }
  }

  @override
  Future<OtgPickedFile> download(
    String sessionId, {
    required String transferId,
    required int handle,
    required String name,
    required int expectedSize,
    int? partialOpcode,
  }) async {
    downloads.add(
      _Download(sessionId, transferId, handle, expectedSize, partialOpcode),
    );
    timeline.add('download:$handle');
    final sonyStandardFallback =
        brand == _Brand.sony &&
        (vendorExtensionOverride == 6 ||
            vendorExtensionOverride == 0xffffffff ||
            additionalOperations.contains(0x96fe));
    if (brand == _Brand.sony && !sonyStandardFallback) {
      expect(handle, 0xffffc001);
      expect(sonyMemoryOverride, isNull);
      expect(sonyMemory.first.name, name);
      sonyMemory.removeFirst();
    }
    return OtgPickedFile(
      path: '/native/$sessionId/${downloads.length}.jpg',
      name: name,
      id: transferId,
    );
  }

  @override
  Future<void> acknowledge(String sessionId, List<String> ids) async {
    timeline.add('ack:$sessionId');
    acknowledgements.add((sessionId, List.of(ids)));
  }

  @override
  Future<void> close(String sessionId) async {
    closed.add(sessionId);
  }

  List<int> _deviceInfo() => [
    ..._u16(100),
    ..._u32(
      vendorExtensionOverride ??
          (switch (brand) {
            _Brand.canon => 11,
            _Brand.nikon => 10,
            _Brand.sony => 17,
            _Brand.fuji => 14,
            _Brand.panasonic => 28,
            _Brand.olympus => 0xfffd,
            _Brand.pentax => 13,
            _Brand.unknown => 0,
          }),
    ),
    ..._u16(100),
    0,
    ..._u16(0),
    ..._array16(operations.difference(hiddenOperations).toList()),
    ..._array16([
      if (brand != _Brand.fuji || advertiseFujiEvents)
        if (brand == _Brand.fuji) 0xc004 else 0x4002,
    ]),
    ..._array16([
      if (brand == _Brand.fuji && advertiseFujiMode)
        PtpTetherPropertyCode.fujiPcMode,
      if (brand == _Brand.olympus && olympusAdvertiseProperties) ...[
        0xd052,
        0xd0dc,
      ],
    ]),
    ..._array16([0x3801]),
    ..._array16([0x3801]),
    ..._string(switch (brand) {
      _Brand.canon => 'Canon',
      _Brand.nikon => 'Nikon',
      _Brand.sony => 'Sony',
      _Brand.fuji => 'FUJIFILM',
      _Brand.panasonic => 'Panasonic',
      _Brand.olympus => 'OM SYSTEM',
      _Brand.pentax => 'PENTAX',
      _Brand.unknown => 'Unprofiled',
    }),
    ..._string(model),
    ..._string('1.0'),
    ..._string('TEST-001'),
  ];
}

Uint8List _usbEvent(int code, int parameter) => Uint8List.fromList([
  ..._u32(16),
  ..._u16(4),
  ..._u16(code),
  ..._u32(0),
  ..._u32(parameter),
]);

List<int> _u16(int value) => [value & 255, (value >> 8) & 255];
List<int> _u32(int value) => [
  for (var byte = 0; byte < 4; byte++) (value >> (8 * byte)) & 255,
];
List<int> _array16(List<int> values) => [
  ..._u32(values.length),
  for (final value in values) ..._u16(value),
];
List<int> _array32(List<int> values) => [
  ..._u32(values.length),
  for (final value in values) ..._u32(value),
];
List<int> _string(String value) => value.isEmpty
    ? [0]
    : [
        value.length + 1,
        for (final unit in value.codeUnits) ..._u16(unit),
        0,
        0,
      ];
List<int> _objectInfo(_Photo photo) => [
  ..._u32(photo.storage),
  ..._u16(photo.format),
  ..._u16(0),
  ..._u32(photo.size),
  ...List<int>.filled(26, 0),
  ..._u32(0),
  ...List<int>.filled(6, 0),
  ..._u32(0),
  ..._string(photo.name),
  ..._string(photo.captured),
  0,
  0,
];
List<int> _block(int code, List<int> payload) => [
  ..._u32(payload.length + 8),
  ..._u32(code),
  ...payload,
];
Uint8List _canonTransfer(int handle) => Uint8List.fromList(
  _block(0xc186, [
    ..._u32(handle),
    ..._u16(0x3801),
    ...List<int>.filled(6, 0),
    ..._u32(8),
    ..._u32(0),
    ...'HOST.JPG'.codeUnits,
    0,
  ]),
);
List<int> _sonyProperty(
  int code,
  int type,
  int current,
  List<int>? choices, {
  bool writable = true,
}) {
  List<int> value(int number) => type == 2 ? [number] : _u16(number);
  return [
    ..._u16(code),
    ..._u16(type),
    writable ? 1 : 0,
    writable ? 1 : 2,
    ...value(0),
    ...value(current),
    if (choices == null)
      0
    else ...[
      2,
      ..._u16(choices.length),
      for (final choice in choices) ...value(choice),
    ],
  ];
}
