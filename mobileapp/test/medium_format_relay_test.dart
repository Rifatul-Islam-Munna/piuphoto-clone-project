import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobileapp/core/platform/camera_ftp_receiver.dart';

bool _hasTool(String executable) {
  try {
    return Process.runSync(executable, ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  final available =
      _hasTool('node') && _hasTool(Platform.isWindows ? 'curl.exe' : 'curl');
  final skip = available ? false : 'Optional relay needs Node and curl';
  late Directory root;
  late Directory captures;
  late Directory staging;
  late CameraFtpReceiver receiver;
  late CameraFtpConnection connection;
  final received = <String, List<int>>{};
  var receivedCount = 0;
  var failedOnce = false;
  var rejectFirst = false;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airpix-medium-relay-');
    captures = await Directory('${root.path}/captures').create();
    staging = await Directory('${root.path}/staging').create();
    received.clear();
    receivedCount = 0;
    failedOnce = false;
    rejectFirst = false;
    receiver = CameraFtpReceiver(
      stagingDirectory: staging,
      onFile: (file) async {
        if (rejectFirst && !failedOnce) {
          failedOnce = true;
          throw StateError('Simulated local queue failure');
        }
        received[file.name] = await File(file.localPath).readAsBytes();
        receivedCount++;
      },
    );
    connection = await receiver.start(address: InternetAddress.loopbackIPv4);
  });

  tearDown(() async {
    await receiver.stop();
    if (await root.exists()) await root.delete(recursive: true);
  });

  List<String> args(String brand, [List<String> extra = const []]) => [
    'medium_format_relay/relay.mjs',
    '--brand',
    brand,
    '--folder',
    captures.path,
    '--host',
    connection.host,
    '--port',
    '${connection.port}',
    '--user',
    connection.username,
    ...extra,
  ];
  Map<String, String> env() => {'AIRPIX_FTP_PASSWORD': connection.password};

  for (final entry in [
    ('hasselblad', 'SHOT.3FR', 'SHOT.FFF', 'OTHER.IIQ'),
    ('phase-one', 'SHOT.IIQ', 'EXPORT.JPG', 'OTHER.3FR'),
  ]) {
    test(
      'relay transfers ${entry.$1} files through the real FTP receiver',
      () async {
        final source = File('${captures.path}/${entry.$2}');
        final export = File('${captures.path}/${entry.$3}');
        await source.writeAsBytes([0, 1, 2, 255, 0], flush: true);
        await export.writeAsBytes([3, 4, 5], flush: true);
        await File('${captures.path}/${entry.$4}').writeAsBytes([6]);
        await File('${captures.path}/metadata.xmp').writeAsString('sidecar');
        final result = await Process.run(
          'node',
          args(entry.$1, ['--include-existing', '--once']),
          environment: env(),
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(received, {
          entry.$2: [0, 1, 2, 255, 0],
          entry.$3: [3, 4, 5],
        });
        expect(receivedCount, 2);
        expect(await source.readAsBytes(), [0, 1, 2, 255, 0]);
        expect(await export.readAsBytes(), [3, 4, 5]);
        // The receiver deduplicates a reattempt in the same FTP session.
        final again = await Process.run(
          'node',
          args(entry.$1, ['--include-existing', '--once']),
          environment: env(),
        );
        expect(again.exitCode, 0, reason: '${again.stdout}\n${again.stderr}');
        expect(receivedCount, 2);
      },
      skip: skip,
    );
  }

  test(
    'relay watches only new captures and retries a failed local save',
    () async {
      rejectFirst = true;
      await File('${captures.path}/OLD.IIQ').writeAsBytes([9]);
      final process = await Process.start(
        'node',
        args('phase-one'),
        environment: env(),
      );
      final watching = Completer<void>();
      final delivered = Completer<void>();
      final errors = StringBuffer();
      final output = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (line.startsWith('Watching ') && !watching.isCompleted) {
              watching.complete();
            }
            if (line.startsWith('Delivered NEW.IIQ') &&
                !delivered.isCompleted) {
              delivered.complete();
            }
          });
      final errorOutput = process.stderr
          .transform(utf8.decoder)
          .listen(errors.write);
      try {
        await watching.future.timeout(const Duration(seconds: 10));
        final source = File('${captures.path}/NEW.IIQ');
        await source.writeAsBytes([1, 2], flush: true);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await source.writeAsBytes([3, 4], mode: FileMode.append, flush: true);
        await delivered.future.timeout(const Duration(seconds: 20));
        expect(failedOnce, isTrue);
        expect(received, {
          'NEW.IIQ': [1, 2, 3, 4],
        }, reason: errors.toString());
        expect(receivedCount, 1);
        await Future<void>.delayed(const Duration(seconds: 2));
        expect(receivedCount, 1);
        expect(await source.readAsBytes(), [1, 2, 3, 4]);
      } finally {
        process.kill();
        await process.exitCode;
        await output.cancel();
        await errorOutput.cancel();
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
