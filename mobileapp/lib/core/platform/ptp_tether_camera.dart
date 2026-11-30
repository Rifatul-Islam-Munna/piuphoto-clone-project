import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mobileapp/core/platform/live_camera_types.dart';
import 'package:mobileapp/core/platform/otg_file_picker.dart';
import 'package:mobileapp/core/platform/ptp_tether_codec.dart';
import 'package:mobileapp/core/platform/ptp_tether_link.dart';
import 'package:mobileapp/core/platform/ptp_shooting_safety.dart';
import 'package:mobileapp/core/platform/sony/sony_camera_profiles.dart';
import 'package:mobileapp/core/platform/sony/sony_camera_protocol.dart';
import 'package:mobileapp/core/platform/sony/sony_diagnostics.dart';
import 'package:mobileapp/core/platform/sony/sony_error_recovery.dart';

enum _TetherFamily {
  canonEos,
  nikon,
  sony,
  fuji,
  panasonic,
  olympus,
  pentax,
  leica,
  sigma,
  hasselblad,
  phaseOne,
  standard,
}

class PtpTetherCommandException extends PlatformException {
  PtpTetherCommandException(this.opcode, this.responseCode)
    : super(
        code: responseCode == 0x2019 ? 'CAMERA_BUSY' : 'PTP_COMMAND_REJECTED',
        message: switch (responseCode) {
          0x2019 => 'The camera is busy finishing a photo. AirPix will retry.',
          0x2005 =>
            'This camera does not support the required shooting operation in its current USB mode.',
          0x2009 =>
            'This photo is no longer available from the camera connection.',
          0x200f =>
            'The camera denied access. Check its USB shooting mode and access settings.',
          0x2013 =>
            'The camera has no memory card available for this operation.',
          _ =>
            'The camera could not complete the shooting or photo-transfer request. Check its USB mode and reconnect.',
        },
        details: {'opcode': opcode, 'responseCode': responseCode},
      );

  final int opcode;
  final int responseCode;
}

class _TetherPhoto {
  _TetherPhoto({
    required this.id,
    required this.handle,
    required this.info,
    this.hostTransfer = false,
    this.sonyMemory = false,
    this.usesCanonEventMetadata = false,
    this.existing = false,
  });

  final String id;
  final int handle;
  PtpObjectInfo info;
  final bool hostTransfer;
  final bool sonyMemory;
  final bool existing;
  bool usesCanonEventMetadata;
  OtgPickedFile? staged;
}

class _TetherRun {
  _TetherRun(this.id, this.events);

  final String id;
  final StreamController<LiveCameraEvent> events;
  PtpTetherConnection? connection;
  PtpDeviceInfo? info;
  _TetherFamily? family;
  final Set<int> operations = {};
  final Set<int> baselineHandles = {};
  final Set<int> existingHandles = {};
  final Set<int> storageIds = {};
  final Set<int> observedHandles = {};
  final Map<int, int> generations = {};
  final Set<int> eventHandles = {};
  final Map<int, DateTime> metadataRetryAfter = {};
  final Map<int, int> metadataFailures = {};
  final Set<int> missingMetadataHandles = {};
  final Set<int> hostTransferHandles = {};
  final Map<int, PtpObjectInfo> canonHostMetadata = {};
  final Set<int> ignoredHandles = {};
  final Set<String> delivered = {};
  final Map<int, String> currentIds = {};
  final LinkedHashMap<String, _TetherPhoto> pending = LinkedHashMap();
  final Map<int, int> canonProperties = {};
  final Map<int, List<int>> canonChoices = {};
  Map<int, PtpProperty> sonyProperties = {};
  // Sony QX capabilities are kept separate from the Alpha SDIO queue. QX
  // photos arrive through ordinary card objects, never the consumptive RAM queue.
  final Set<int> sonyQxOperations = {};
  final Set<int> sonyQxEvents = {};
  final Set<int> sonyQxPropertyCodes = {};
  Map<int, PtpProperty> sonyQxProperties = {};
  int? fujiPcMode;
  bool fujiPassiveProbe = false;
  int? olympusOriginalControlMode;
  bool olympusRestoreRequired = false;
  bool leicaSession = false;
  // fp/fp L: do not claim a control session just to discover new files.
  bool sigmaPassiveProbe = false;
  // Generic PTP brands have no safe vendor handshake; verify a real physical
  // shot through read-only card polling before accepting the live session.
  bool standardPassiveProbe = false;
  // The camera retains its manufacturer identity, but card polling replaces
  // the vendor event/queue protocol when a safe generic PTP fallback is used.
  bool standardPtpFallback = false;
  // Only the two medium-format adapters use this test-shot negotiation.
  bool mediumFormatPassiveProbe = false;
  bool mediumFormatStorageChanged = false;
  bool canReleaseAfterError = false;
  SonyDiagnostics? sonyDiagnostics;
  late final SonyErrorRecovery sonyRecovery;
  int sonyProtocol = 0;
  // Some Sony V3 firmware accepts only the parameterless property query.
  bool sonyParameterlessProperties = false;
  int sonySequence = 0;
  int baselineCount = 0;
  bool canonRemote = false;
  bool canonEvents = false;
  int? canonCardDestination;
  bool nikonBodyMode = false;
  bool sonyConnected = false;
  bool fullObjectOnly = false;
  // Some Fuji tether connections expose card objects as well as host events.
  // Object discovery is read-only; no mode switch or shutter command.
  bool fujiCardPolling = false;
  // Some tether bodies do not enumerate storage IDs at all. Use the
  // successful Fujifilm capture-store selector for the whole session.
  int? fujiCaptureStore;
  bool ready = false;
  bool stopping = false;
  bool disconnected = false;
  bool closed = false;
  Future<void> tail = Future.value();
  Future<void>? refresh;
  Future<void>? closing;
  StreamSubscription<Map<Object?, Object?>>? subscription;
  Timer? timer;
  DateTime? lastCardScan;
  int consecutiveCameraBusyChecks = 0;
  DateTime? pollRetryAfter;
}

/// Original PTP tether implementation using documented wire formats and the
/// protocol behavior recorded by libgphoto2 (see docs/USB_TETHER_SUPPORT.md).
/// No proprietary SDK or libgphoto2 source is embedded. In particular, no remote
/// shutter, UI-lock, live-view or delete command is used for physical shooting.
class PtpTetherCameraTransport implements LiveCameraTransport {
  PtpTetherCameraTransport({
    PtpTetherLink? link,
    this.uploadMode = LiveCameraUploadMode.newShotsOnly,
    // Notifications are optional wake-ups. Polling remains active without
    // a shutter event; one active PTP transaction at a time protects the body.
    this.eventPollInterval = const Duration(milliseconds: 500),
    this.cardScanInterval = const Duration(seconds: 1),
    this.stopGracePeriod = const Duration(seconds: 3),
    Future<void> Function(Duration)? delay,
    DateTime Function()? now,
    Future<bool> Function(OtgPickedFile)? stagedFileExists,
  }) : _link = link ?? MethodChannelPtpTetherLink(),
       _delay = delay ?? Future<void>.delayed,
       _now = now ?? DateTime.now,
       _stagedFileExists = stagedFileExists ?? _fileExists;

  final PtpTetherLink _link;
  final LiveCameraUploadMode uploadMode;
  final Duration eventPollInterval;
  final Duration cardScanInterval;
  final Duration stopGracePeriod;
  final Future<void> Function(Duration) _delay;
  final DateTime Function() _now;
  final Future<bool> Function(OtgPickedFile) _stagedFileExists;
  final Map<String, _TetherRun> _runs = {};
  final Map<String, StreamController<LiveCameraEvent>> _eventStreams = {};
  _TetherRun? _active;

  static const _sonyMemoryHandle = SonyCameraProtocol.ramHandle;
  static const _maxPhotoBytes = 512 * 1024 * 1024;
  // Index a small amount of the initial card contents per event check. Keep the
  // pending metadata bounded while a large photo is transferring, and always
  // check physical-shutter events before resuming the backlog.
  static const _existingMetadataBatchSize = 8;
  static const _maxExistingPending = 32;
  static const _extensions = {
    'jpg',
    'jpeg',
    'png',
    'heic',
    'heif',
    'tif',
    'tiff',
    'webp',
    'dng',
    'arw',
    'cr2',
    'cr3',
    'nef',
    'nrw',
    'raf',
    'rw2',
    'orf',
    'pef',
  };

  static Future<bool> _fileExists(OtgPickedFile photo) async {
    try {
      final file = File(photo.path);
      return await file.exists() && await file.length() > 0;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Stream<LiveCameraEvent> eventsForSession(String sessionId) => _eventStreams
      .putIfAbsent(sessionId, () => StreamController.broadcast())
      .stream;

  void _emit(_TetherRun run, String type, String message, {String? code}) {
    if (run.events.isClosed) return;
    run.events.add(
      LiveCameraEvent(
        sessionId: run.id,
        type: type,
        message: message,
        code: code,
      ),
    );
  }

  void _checkActive(_TetherRun run) {
    if (run.stopping || run.closed || run.disconnected) {
      throw PlatformException(
        code: run.disconnected
            ? 'USB_CAMERA_DISCONNECTED'
            : 'LIVE_CAMERA_CANCELLED',
        message: 'This camera session has ended.',
      );
    }
  }

  Future<T> _serial<T>(_TetherRun run, Future<T> Function() operation) {
    final result = Completer<T>();
    run.tail = run.tail.then((_) async {
      try {
        _checkActive(run);
        result.complete(await operation());
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<PtpTetherResponse> _command(
    _TetherRun run,
    int opcode, {
    List<int> params = const [],
    Uint8List? data,
    bool duringClose = false,
    int busyRetries = 3,
  }) async {
    PtpShootingSafety.requirePassive(
      opcode,
      vendorId: run.connection?.vendorId ?? 0,
      params: params,
      data: data,
    );
    for (var attempt = 0; ; attempt++) {
      if (!duringClose) _checkActive(run);
      if (!duringClose &&
          run.ready &&
          run.pollRetryAfter?.isAfter(_now()) == true) {
        throw PtpTetherCommandException(opcode, 0x2019);
      }
      final response = await _link.command(
        run.id,
        opcode,
        params: params,
        outData: data,
      );
      if (response.succeeded) return response;
      if (response.responseCode == 0x2019 &&
          run.ready &&
          !duringClose &&
          opcode != 0x1008) {
        // Give exposure/card writing priority. Faster polling must not create
        // a tight retry loop while the physical camera is busy.
        final exponent = run.consecutiveCameraBusyChecks.clamp(0, 3);
        run.pollRetryAfter = _now().add(
          Duration(milliseconds: (500 * (1 << exponent)).clamp(500, 3000)),
        );
        throw PtpTetherCommandException(opcode, response.responseCode);
      }
      if (response.responseCode == 0x2019 &&
          attempt < busyRetries &&
          !duringClose) {
        await _delay(Duration(milliseconds: 100 * (attempt + 1)));
        continue;
      }
      throw PtpTetherCommandException(opcode, response.responseCode);
    }
  }

  void _requireOperations(_TetherRun run, Iterable<int> required) {
    if (required.every(run.operations.contains)) return;
    throw PlatformException(
      code: 'TETHER_MODE_UNSUPPORTED',
      message:
          '${run.info?.model ?? run.connection?.name ?? "This camera"} '
          'does not expose the shooting protocol required in its current USB '
          'mode. Select the model’s USB tethering / PC Remote mode and reconnect.',
    );
  }

  @override
  Future<LiveCameraSession> start(String sessionId) async {
    if (_active != null || _runs.containsKey(sessionId)) {
      throw PlatformException(code: 'LIVE_CAMERA_BUSY');
    }
    final controller = _eventStreams.putIfAbsent(
      sessionId,
      () => StreamController.broadcast(),
    );
    final run = _TetherRun(sessionId, controller);
    _active = run;
    _runs[sessionId] = run;
    // Keep this native subscription through rollback/close. The page may cancel
    // its outer subscription first; that must not prematurely close the camera.
    run.subscription = _link
        .events(sessionId)
        .listen(
          (event) => _nativeEvent(run, event),
          onError: (Object error) {
            if (!run.stopping && !run.closed) {
              _emit(
                run,
                'status',
                'Camera event notifications interrupted; checking for new photos periodically.',
              );
            }
          },
        );
    try {
      await _serial(run, () => _prepare(run));
      _checkActive(run);
      run.ready = true;
      run.timer = Timer.periodic(eventPollInterval, (_) {
        if (run.ready && !run.stopping) {
          unawaited(
            _refresh(run).catchError((Object error) {
              _reportPollError(run, error);
            }),
          );
        }
      });
      final connection = run.connection!;
      final family = switch (run.family!) {
        _TetherFamily.canonEos => 'Canon EOS',
        _TetherFamily.nikon => 'Nikon',
        _TetherFamily.sony => 'Sony',
        _TetherFamily.fuji => 'Fujifilm',
        _TetherFamily.panasonic => 'Panasonic / LUMIX',
        _TetherFamily.olympus => 'OM SYSTEM / Olympus',
        _TetherFamily.pentax => 'Pentax / Ricoh',
        _TetherFamily.leica => 'Leica',
        _TetherFamily.sigma => 'Sigma',
        _TetherFamily.hasselblad => 'Hasselblad',
        _TetherFamily.phaseOne => 'Phase One',
        _TetherFamily.standard => 'USB camera',
      };
      final monitoring = run.standardPassiveProbe
          ? 'A physical-shutter test photo was confirmed through standard PTP. AirPix continues with read-only card polling.'
          : run.standardPtpFallback
          ? 'AirPix uses standard read-only PTP card polling for this camera.'
          : run.mediumFormatPassiveProbe
          ? 'A fresh card photo was detected in the read-only PTP test. Verify its transfer before continuing to shoot.'
          : run.sigmaPassiveProbe
          ? 'A new card photo was detected during the passive test. Verify its transfer and the physical controls; no Sigma control session was opened.'
          : run.family == _TetherFamily.fuji && !run.fujiCardPolling
          ? 'This model requires a camera new-photo notification; its '
                'card list is not exposed in tether mode.'
          : run.family == _TetherFamily.sony && !run.standardPtpFallback
          ? 'AirPix checks the Sony shooting-mode queue every '
                '${eventPollInterval.inMilliseconds / 1000} seconds without '
                'requiring a shutter event.'
          : 'AirPix monitors camera events and checks for new card photos '
                'every ${_effectiveCardScanInterval(run).inSeconds} second(s) '
                'even if the camera sends no shutter event.';
      return LiveCameraSession(
        id: run.id,
        cameraId: connection.cameraId,
        name: run.info!.model.isEmpty ? connection.name : run.info!.model,
        physicalShutter: connection.physicalShutter,
        message: uploadMode == LiveCameraUploadMode.existingAndNew
            ? '$family shooting-mode PTP session prepared. $monitoring '
                  'Existing photos and each new shot enter the local upload '
                  'queue; new shots have priority. Confirm the camera screen '
                  'and physical shutter still work.'
            : '$family shooting-mode PTP session prepared. $monitoring '
                  'Press the camera’s physical shutter once and verify the '
                  'screen stays usable and a new photo arrives. Only newly '
                  'received photos enter the cloud upload queue.',
        baselineCount: run.baselineCount,
        uploadMode: uploadMode,
      );
    } catch (error) {
      try {
        await stop(sessionId);
      } catch (_) {
        // Preserve the actual negotiation failure for setup guidance.
      }
      final connection = run.connection;
      if (error is PlatformException && connection != null) {
        // Keep the camera identity after release so the UI can show the exact
        // brand's USB mode instead of a generic connection-failed toast.
        throw PlatformException(
          code: error.code,
          message: error.message,
          stacktrace: error.stacktrace,
          details: <Object?, Object?>{
            if (error.details is Map) ...error.details as Map,
            'camera': run.info?.model ?? connection.name,
            'vendorId': connection.vendorId,
            if (run.family == _TetherFamily.panasonic ||
                run.family == _TetherFamily.olympus ||
                run.family == _TetherFamily.leica ||
                run.family == _TetherFamily.sigma ||
                run.family == _TetherFamily.pentax ||
                run.family == _TetherFamily.hasselblad ||
                run.family == _TetherFamily.phaseOne ||
                const {
                  0x04da,
                  0x07b4,
                  0x33a2,
                  0x1a98,
                  0x1003,
                  0x0a17,
                  0x25fb,
                  0x05ca,
                  0x2756,
                  0x22db,
                }.contains(connection.vendorId)) ...{
              'strictPtpOnly': true,
              'productId': connection.productId,
            },
            if (run.sonyDiagnostics != null) ...run.sonyDiagnostics!.toMap(),
            if (run.family == _TetherFamily.sony &&
                error.details is Map &&
                (error.details as Map)['opcode'] is int)
              'operation':
                  '0x${((error.details as Map)['opcode'] as int).toRadixString(16).padLeft(4, '0')}',
          },
        );
      }
      rethrow;
    }
  }

  Future<void> _prepare(_TetherRun run) async {
    _emit(
      run,
      'status',
      'Identifying the camera and preparing its shooting connection…',
    );
    run.connection = await _link.open(run.id);
    _checkActive(run);
    final response = await _command(run, 0x1001);
    run.info = PtpTetherCodec.decodeDeviceInfo(response.data);
    run.operations.addAll(run.info!.operations);
    final name = '${run.info!.manufacturer} ${run.info!.model}'.toLowerCase();
    final vendor = run.connection!.vendorId;
    final extension = run.info!.vendorExtensionId;
    final isFuji =
        vendor == 0x04cb ||
        extension == 14 ||
        name.contains('fujifilm') ||
        name.contains('fuji');
    // Fuji tether objects are read as complete objects. Do not use the generic
    // partial-object path for this vendor.
    run.fullObjectOnly = isFuji;
    if (vendor == 0x04a9 || extension == 11 || name.contains('canon')) {
      run.family = _TetherFamily.canonEos;
      await _prepareCanon(run);
    } else if (vendor == 0x04b0 || extension == 10 || name.contains('nikon')) {
      run.family = _TetherFamily.nikon;
      await _prepareNikon(run);
    } else if (vendor == 0x054c || extension == 17 || name.contains('sony')) {
      run.family = _TetherFamily.sony;
      await _prepareSony(run);
    } else if (isFuji) {
      run.family = _TetherFamily.fuji;
      await _prepareFuji(run);
    } else if (vendor == 0x1a98 || extension == 0xfffc) {
      run.family = _TetherFamily.leica;
      await _prepareLeica(run);
    } else if (vendor == 0x1003 || extension == 0xfffb) {
      run.family = _TetherFamily.sigma;
      _prepareSigma(run);
    } else if (vendor == 0x04da ||
        extension == 28 ||
        name.contains('panasonic') ||
        name.contains('lumix')) {
      run.family = _TetherFamily.panasonic;
      await _preparePanasonic(run);
    } else if (vendor == 0x07b4 ||
        vendor == 0x33a2 ||
        extension == 0xfffd ||
        name.contains('olympus') ||
        name.contains('om system') ||
        name.contains('omsystem')) {
      run.family = _TetherFamily.olympus;
      await _prepareOlympus(run);
    } else if (vendor == 0x2756 ||
        (vendor == 0 && name.contains('hasselblad'))) {
      run.family = _TetherFamily.hasselblad;
      _prepareHasselblad(run);
    } else if (vendor == 0x22db ||
        (vendor == 0 && name.contains('phase one'))) {
      run.family = _TetherFamily.phaseOne;
      _preparePhaseOne(run);
    } else if (vendor == 0x0a17 ||
        vendor == 0x25fb ||
        vendor == 0x05ca ||
        extension == 13 ||
        name.contains('pentax') ||
        name.contains('ricoh')) {
      run.family = _TetherFamily.pentax;
      _preparePentax(run);
    } else if (!run.fullObjectOnly && _hasStandardPhotoOperations(run)) {
      run.family = _TetherFamily.standard;
      _prepareStandardPtpFallback(
        run,
        run.info!.manufacturer.isEmpty ? 'USB camera' : run.info!.manufacturer,
      );
    } else {
      throw PlatformException(
        code: 'TETHER_CAMERA_UNSUPPORTED',
        message: _unsupportedCameraGuidance(run, name, vendor, extension),
      );
    }
    _checkActive(run);
    if ((run.family != _TetherFamily.sony &&
            run.family != _TetherFamily.fuji) ||
        run.standardPtpFallback) {
      _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
      final handles = await _cardHandles(run);
      run.baselineHandles.addAll(handles);
      if (uploadMode == LiveCameraUploadMode.existingAndNew) {
        run.existingHandles.addAll(handles);
      }
      run.observedHandles.addAll(handles);
      run.baselineCount = handles.length;
      run.eventHandles.clear();
      run.hostTransferHandles.clear();
      run.lastCardScan = _now();
      if (run.sigmaPassiveProbe) await _verifySigmaPassiveShot(run);
      if (run.mediumFormatPassiveProbe) await _verifyMediumFormatShot(run);
      if (run.standardPassiveProbe) await _verifyStandardPassiveShot(run);
    }
  }

  // libgphoto2: open vendor session, then read refreshed DeviceInfo.
  Future<void> _prepareLeica(_TetherRun run) async {
    final connection = run.connection!;
    // A Leica vendor extension without the matching USB VID is not permission
    // to send Leica opcodes. Use standard PTP and prove the physical shutter.
    if (connection.vendorId != 0x1a98) {
      _prepareStandardPtpFallback(run, 'Leica');
      return;
    }
    final canOpen = run.operations.contains(0x9005);
    final canClose = run.operations.contains(0x9006);
    if (canOpen != canClose) {
      _prepareStandardPtpFallback(run, 'Leica');
      return;
    }
    if (canOpen) {
      run.leicaSession = true;
      await _command(run, 0x9005, params: [0]);
      _checkActive(run);
      final reply = await _command(run, 0x1001);
      run.info = PtpTetherCodec.decodeDeviceInfo(reply.data);
      run.operations
        ..clear()
        ..addAll(run.info!.operations);
    }
    _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
    run.standardPassiveProbe = !_hasStandardShootingEvidence(run);
  }

  // Sigma ConfigApi resets settings and locks body controls on tested fp L.
  // Do not invoke ConfigApi, Snap, SetCamOpPermission or ClearImageDB.
  void _prepareSigma(_TetherRun run) {
    final connection = run.connection!;
    if ((connection.vendorId != 0x1003 &&
            run.info!.vendorExtensionId != 0xfffb) ||
        connection.physicalShutter == 'unsupported') {
      throw PlatformException(
        code: 'TETHER_CAMERA_UNSUPPORTED',
        message: 'Sigma does not expose a usable physical-shutter PTP session.',
      );
    }
    // Never invoke Sigma ConfigApi, Snap, SetCamOpPermission or ClearImageDB.
    // Standard capture capability is evidence only when ConfigApi is absent;
    // otherwise prove physical shooting through a new read-only card object.
    final standardShooting =
        _hasStandardShootingEvidence(run) && !run.operations.contains(0x9035);
    _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
    run.sigmaPassiveProbe = !standardShooting;
  }

  // No Sigma control opcodes are sent. Establish the baseline before asking
  // for a physical shot, so pre-existing card objects cannot pass the test.
  // Keep the new photo in the ordinary pending queue for normal transfer.
  Future<void> _verifySigmaPassiveShot(_TetherRun run) async {
    final stores = run.storageIds.toSet();
    final clock = Stopwatch()..start();
    _emit(
      run,
      'status',
      'Sigma passive PTP test: take one photo using the camera shutter now. AirPix will not change your settings. Waiting for a new card photo.',
    );
    for (var attempt = 0; attempt < 20; attempt++) {
      _checkActive(run);
      if (clock.elapsed >= const Duration(seconds: 20)) break;
      await _delay(const Duration(milliseconds: 750));
      _checkActive(run);
      try {
        final handles = await _cardHandles(run);
        if (stores.length != run.storageIds.length ||
            !run.storageIds.containsAll(stores)) {
          throw PlatformException(
            code: 'CAMERA_STORAGE_CHANGED',
            message: 'Sigma card changed during the physical-shutter test.',
          );
        }
        for (final handle in handles.difference(run.baselineHandles)) {
          _checkActive(run);
          if (run.ignoredHandles.contains(handle)) continue;
          try {
            await _discoverCardPhoto(run, handle, requireListedStorage: true);
          } on PtpTetherCommandException catch (error) {
            if (!const {0x2009, 0x2019}.contains(error.responseCode)) rethrow;
          } on PlatformException catch (error) {
            if (error.code != 'CAMERA_FILE_NOT_READY') rethrow;
          }
          if (run.pending.isNotEmpty) {
            run.lastCardScan = _now();
            _emit(
              run,
              'status',
              'Sigma test photo detected. Receiving without remote camera control.',
            );
            return;
          }
        }
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2019) rethrow;
      }
    }
    throw PlatformException(
      code: 'TETHER_PHYSICAL_SHUTTER_UNVERIFIED',
      message:
          'No new Sigma card photo appeared during the passive PTP test. '
          'AirPix has not enabled the body-locking Sigma control protocol. '
          'Reconnect and take a physical test shot when prompted.',
    );
  }

  // Generic PTP compatibility path for manufacturers whose camera firmware
  // exposes the standard card/object interface but no safe vendor handshake.
  // A fresh physical-shutter photo, not InitiateCapture support, proves live use.
  Future<void> _verifyStandardPassiveShot(_TetherRun run) async {
    final stores = run.storageIds.toSet();
    final clock = Stopwatch()..start();
    final brand = run.info!.manufacturer.trim().isEmpty
        ? (run.info!.model.isEmpty ? 'Camera' : run.info!.model)
        : run.info!.manufacturer;
    _emit(
      run,
      'status',
      '$brand PTP compatibility test: take one new photo with the physical shutter. AirPix is waiting for a new card object and will not send a capture command.',
    );
    for (var attempt = 0; attempt < 20; attempt++) {
      _checkActive(run);
      if (clock.elapsed >= const Duration(seconds: 20)) break;
      await _delay(const Duration(milliseconds: 750));
      _checkActive(run);
      Set<int> handles;
      try {
        handles = await _cardHandles(run);
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode == 0x2019) continue;
        rethrow;
      }
      if (stores.length != run.storageIds.length ||
          !run.storageIds.containsAll(stores)) {
        throw PlatformException(
          code: 'CAMERA_STORAGE_CHANGED',
          message: '$brand card changed during the physical-shutter test.',
        );
      }
      for (final handle in handles.difference(run.baselineHandles)) {
        _checkActive(run);
        if (run.ignoredHandles.contains(handle)) continue;
        try {
          await _discoverCardPhoto(run, handle, requireListedStorage: true);
        } on PtpTetherCommandException catch (error) {
          if (!const {0x2009, 0x2019}.contains(error.responseCode)) rethrow;
        } on PlatformException catch (error) {
          if (error.code != 'CAMERA_FILE_NOT_READY' &&
              error.code != 'TETHER_FILE_TOO_LARGE') {
            rethrow;
          }
          if (error.code == 'TETHER_FILE_TOO_LARGE') {
            run.ignoredHandles.add(handle);
          }
        }
        if (run.pending.isNotEmpty) {
          run.lastCardScan = _now();
          _emit(
            run,
            'status',
            '$brand physical-shutter photo detected. Continuing with standard read-only PTP.',
          );
          return;
        }
      }
    }
    throw PlatformException(
      code: 'TETHER_PHYSICAL_SHUTTER_UNVERIFIED',
      message:
          '$brand did not create a new card photo during the read-only PTP test. '
          'Select a shooting-capable PTP/Remote mode and make sure the camera '
          'records to its card. AirPix did not trigger capture or change settings.',
    );
  }

  Future<void> _preparePanasonic(_TetherRun run) async {
    final connection = run.connection!;
    // Only the matching USB VID authorizes Panasonic vendor commands. A
    // matching DeviceInfo extension with another VID uses generic read-only PTP.
    if (connection.vendorId != 0x04da) {
      _prepareStandardPtpFallback(run, 'Panasonic / LUMIX');
      return;
    }
    // libgphoto2 documents omitted capture operations on Panasonic USB
    // product 2382 (GH5/G9 family). Do not extend this to other vendors.
    final incompleteDeviceInfo =
        connection.productId == 0x2382 && run.info!.vendorExtensionId == 28;
    try {
      _requireOperations(run, [
        if (!incompleteDeviceInfo) 0x9404,
        0x1004,
        0x1007,
        0x1008,
        0x1009,
      ]);
      // Read the capture target; never set it or spoof an MTP initiator.
      await _verifyPanasonicRecording(run);
    } on PlatformException catch (error) {
      if (error.code != 'TETHER_MODE_UNSUPPORTED') rethrow;
      _prepareStandardPtpFallback(run, 'Panasonic / LUMIX');
    }
  }

  Future<void> _verifyPanasonicRecording(_TetherRun run) async {
    final PtpTetherResponse reply;
    try {
      reply = await _command(run, 0x940a, params: [0x08000090]);
    } on PtpTetherCommandException catch (error) {
      if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
      throw PlatformException(
        code: run.ready ? 'TETHER_MODE_CHANGED' : 'TETHER_MODE_UNSUPPORTED',
        message:
            'LUMIX does not expose its PTP capture target. Select PC(Tether) '
            'and SD or SD + PC recording. AirPix will not switch USB modes.',
      );
    }
    final target = PtpTetherCodec.decodePanasonicCaptureTarget(reply.data);
    if (target != 0 && target != 2) {
      throw PlatformException(
        code: run.ready
            ? 'TETHER_MODE_CHANGED'
            : 'TETHER_CAMERA_SETTING_REQUIRED',
        message:
            'Panasonic / LUMIX must use PC(Tether) and record to its '
            'memory card (SD or SD + PC). Host-only recording is not accepted. '
            'AirPix will not change the recording destination or USB mode.',
      );
    }
  }

  Future<int> _olympusValue(_TetherRun run, int property) async {
    // The standard descriptor contains the same current UInt16 value. Some
    // OM-D implementations expose the descriptor but reject GetPropValue.
    if (run.operations.contains(0x1015)) {
      try {
        final reply = await _command(run, 0x1015, params: [property]);
        if (reply.data.length != 2) {
          throw const FormatException('Invalid OM property value length');
        }
        return PtpTetherCodec.decodeValue(4, reply.data) as int;
      } on PtpTetherCommandException catch (error) {
        if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
      }
    }
    final reply = await _command(run, 0x1014, params: [property]);
    final descriptor = PtpTetherCodec.decodeProperty(reply.data);
    if (descriptor.code != property ||
        descriptor.type != 4 ||
        descriptor.intValue == null) {
      throw const FormatException('Invalid OM property descriptor');
    }
    return descriptor.intValue!;
  }

  // The OM-D upstream driver reads D052 through its property descriptor.
  // The camera can ACK a write well before its controls actually settle.
  Future<PtpProperty> _olympusControlDescriptor(
    _TetherRun run, {
    bool duringClose = false,
    int busyRetries = 3,
  }) async {
    final request = _command(
      run,
      0x1014,
      params: [0xd052],
      duringClose: duringClose,
      busyRetries: busyRetries,
    );
    final reply = duringClose
        ? await request.timeout(const Duration(seconds: 2))
        : await request;
    final control = PtpTetherCodec.decodeProperty(reply.data);
    if (control.code != 0xd052 ||
        control.type != 4 ||
        !const [1, 2].contains(control.intValue)) {
      throw const FormatException('Unsupported OM connection-mode descriptor');
    }
    return control;
  }

  Future<bool> _awaitOlympusControl(
    _TetherRun run,
    int expected, {
    bool duringClose = false,
  }) async {
    final limit = duringClose ? 30 : 50;
    final clock = Stopwatch()..start();
    final deadline = Duration(seconds: duringClose ? 3 : 5);
    for (var attempt = 0; attempt <= limit; attempt++) {
      if (attempt > 0 && clock.elapsed >= deadline) break;
      try {
        final control = await _olympusControlDescriptor(
          run,
          duringClose: duringClose,
          busyRetries: 0,
        );
        if (control.intValue == expected) return true;
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2019) rethrow;
      }
      if (attempt < limit) await _delay(const Duration(milliseconds: 100));
    }
    return false;
  }

  Future<void> _prepareOlympus(_TetherRun run) async {
    // libgphoto2 documents heavy/light property polling and the OM-D
    // capture opcode. Use them only as dialect evidence, never as writes or
    // shutter commands. The raw descriptors are the authoritative proof.
    if (!run.operations.contains(0x1014)) {
      _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
      return;
    }
    _requireOperations(run, [0x1014, 0x1004, 0x1007, 0x1008, 0x1009]);
    final knownVendor = const {
      0x07b4,
      0x33a2,
    }.contains(run.connection!.vendorId);
    final dialect =
        run.operations.contains(0x9486) ||
        (knownVendor &&
            (run.operations.contains(0x948a) ||
                run.operations.contains(0x9481)));
    if (!dialect ||
        (!knownVendor && !run.info!.properties.containsAll([0xd052, 0xd0dc]))) {
      _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
      return;
    }
    final PtpProperty control;
    final int original;
    try {
      control = await _olympusControlDescriptor(run);
      original = await _olympusValue(run, 0xd052);
    } on PtpTetherCommandException catch (error) {
      if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
      _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
      return;
    }
    if (original != control.intValue || !const [1, 2].contains(original)) {
      _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
      return;
    }
    // Keep originals on the card. Never write the capture target.
    try {
      await _verifyOlympusRecording(run, verifyControl: false);
    } on PlatformException catch (error) {
      if (error.code != 'TETHER_MODE_UNSUPPORTED') rethrow;
      _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
      return;
    }
    // libgphoto2 primes the filesystem before entering PC mode, then
    // re-reads storage IDs because a pre-transition listing can contain only
    // a placeholder storage. Do not skip real transport/framing failures.
    if (original == 2) {
      try {
        await _cardHandles(run, requireStorage: false);
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2008) rethrow; // InvalidStorageID
      }
    }
    if (original == 2) {
      _requireOperations(run, [0x1016]);
      if (!control.writable ||
          control.form != 2 ||
          !control.values.contains(1) ||
          !control.values.contains(2)) {
        _prepareStandardPtpFallback(run, 'OM SYSTEM / Olympus');
        return;
      }
      run.olympusOriginalControlMode = original;
      // Mark before sending: a lost response may still have applied the change.
      run.olympusRestoreRequired = true;
      await _command(
        run,
        0x1016,
        params: [0xd052],
        data: PtpTetherCodec.encodeValue(4, 1),
      );
      if (!await _awaitOlympusControl(run, 1)) {
        throw PlatformException(
          code: 'TETHER_CAMERA_SETTING_REQUIRED',
          message: 'OM camera did not finish entering RAW/Control mode.',
        );
      }
    }
    await _verifyOlympusRecording(run);
    // _prepare baselines the actual card storage after this transition.
  }

  Future<void> _verifyOlympusRecording(
    _TetherRun run, {
    bool verifyControl = true,
  }) async {
    final int target;
    try {
      target = await _olympusValue(run, 0xd0dc);
    } on PtpTetherCommandException catch (error) {
      if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
      throw PlatformException(
        code: run.ready ? 'TETHER_MODE_CHANGED' : 'TETHER_MODE_UNSUPPORTED',
        message:
            'OM camera does not expose its card-recording target over PTP.',
      );
    }
    final control = verifyControl
        ? (await _olympusControlDescriptor(run)).intValue
        : 1;
    if (target != 2 || control != 1) {
      throw PlatformException(
        code: run.ready
            ? 'TETHER_MODE_CHANGED'
            : 'TETHER_CAMERA_SETTING_REQUIRED',
        message:
            'OM SYSTEM / Olympus needs a RAW/Control connection and '
            'camera-card recording. AirPix leaves shooting settings unchanged; '
            'restore card recording before starting again.',
      );
    }
  }

  // These camera families have no verified passive vendor PTP handshake.
  // Require actual standard PTP file operations AND shooting evidence.
  // GetObject/StorageIDs alone are not evidence of live shooting.
  bool _hasStandardPhotoOperations(_TetherRun run) =>
      run.operations.containsAll([0x1004, 0x1007, 0x1008, 0x1009]);

  bool _hasStandardShootingEvidence(_TetherRun run) =>
      run.connection!.physicalShutter == 'supported' ||
      (run.connection!.physicalShutter != 'unsupported' &&
          run.operations.contains(0x100e) &&
          run.info!.events.contains(0x4002));

  // Generic PTP is sufficient only when the camera exposes the complete
  // read-only card/object path. If the native OS cannot attest to the physical
  // shutter, verify a real new card object before accepting the session.
  void _prepareStandardPtpFallback(_TetherRun run, String brand) {
    _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
    run.standardPtpFallback = true;
    run.standardPassiveProbe = run.connection!.physicalShutter != 'supported';
    if (run.standardPassiveProbe) {
      _emit(
        run,
        'status',
        '$brand standard PTP check: take one photo with the camera shutter. AirPix will only read the card; it will not trigger capture or change camera settings.',
      );
    }
  }

  void _preparePentax(_TetherRun run) {
    // Pentax/Ricoh USB SCSI is deliberately not implemented. Some bodies
    // expose standard PTP file access only. Accept advertised shooting
    // capability, otherwise require a fresh physical-shutter card object.
    _prepareStandardPtpFallback(run, 'Pentax / Ricoh');
    run.standardPassiveProbe = !_hasStandardShootingEvidence(run);
  }

  void _prepareHasselblad(_TetherRun run) {
    // Phocus remains the proprietary tether path. A standard PTP interface
    // is accepted only after a fresh physical-shutter photo is observed.
    _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
    run.mediumFormatPassiveProbe = !_hasStandardShootingEvidence(run);
  }

  void _preparePhaseOne(_TetherRun run) {
    // Official Linux SDK docs: 22db:000c is IQP+PTP, 000d adds MSC.
    // The native transport already isolates only the still-image interface.
    final connection = run.connection!;
    if (connection.vendorId != 0x22db ||
        !const {0x000c, 0x000d}.contains(connection.productId) ||
        connection.physicalShutter == 'unsupported') {
      throw PlatformException(
        code: 'TETHER_CAMERA_UNSUPPORTED',
        message:
            'Phase One requires a usable USB PTP interface. '
            'For IQP-only tethering use Capture One and the AirPix medium-format relay.',
      );
    }
    _requireOperations(run, [0x1004, 0x1007, 0x1008, 0x1009]);
    run.mediumFormatPassiveProbe = !_hasStandardShootingEvidence(run);
  }

  // Only two medium-format brands: do not assume that read-only card
  // access is live shooting. Establish a baseline and observe a fresh shot.
  // Never send a proprietary control opcode, InitiateCapture or MSC command.
  Future<void> _verifyMediumFormatShot(_TetherRun run) async {
    final brand = run.family == _TetherFamily.hasselblad
        ? 'Hasselblad'
        : 'Phase One';
    final software = run.family == _TetherFamily.hasselblad
        ? 'Phocus'
        : 'Capture One';
    final stores = run.storageIds.toSet();
    final clock = Stopwatch()..start();
    _emit(
      run,
      'status',
      '$brand PTP test: take one new photo with the physical shutter now. Waiting for a new card photo.',
    );
    void checkStorage() {
      if (run.mediumFormatStorageChanged ||
          stores.length != run.storageIds.length ||
          !run.storageIds.containsAll(stores)) {
        throw PlatformException(
          code: 'CAMERA_STORAGE_CHANGED',
          message: '$brand storage changed during the physical-shutter test.',
        );
      }
    }

    for (var attempt = 0; attempt < 20; attempt++) {
      _checkActive(run);
      if (clock.elapsed >= const Duration(seconds: 20)) break;
      await _delay(const Duration(milliseconds: 750));
      _checkActive(run);
      checkStorage();
      try {
        final handles = await _cardHandles(run);
        checkStorage();
        for (final handle in handles.difference(run.baselineHandles)) {
          _checkActive(run);
          if (run.ignoredHandles.contains(handle)) continue;
          try {
            await _discoverCardPhoto(run, handle, requireListedStorage: true);
          } on PtpTetherCommandException catch (error) {
            if (!const {0x2009, 0x2019}.contains(error.responseCode)) rethrow;
          } on PlatformException catch (error) {
            if (error.code != 'CAMERA_FILE_NOT_READY' &&
                error.code != 'TETHER_FILE_TOO_LARGE') {
              rethrow;
            }
            if (error.code == 'TETHER_FILE_TOO_LARGE') {
              run.ignoredHandles.add(handle);
            }
          }
          checkStorage();
          if (run.pending.isNotEmpty) {
            run.lastCardScan = _now();
            _emit(
              run,
              'status',
              '$brand test photo detected. Receiving through read-only PTP.',
            );
            return;
          }
        }
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2019) rethrow;
      }
    }
    throw PlatformException(
      code: 'TETHER_PHYSICAL_SHUTTER_UNVERIFIED',
      message:
          'No new $brand photo was detected. AirPix did not change USB mode or camera settings. '
          'Use $software with the optional medium-format relay for live receiving.',
    );
  }

  Future<void> _prepareFuji(_TetherRun run) async {
    if (uploadMode == LiveCameraUploadMode.existingAndNew) {
      throw PlatformException(
        code: 'TETHER_EXISTING_PHOTOS_UNAVAILABLE',
        message:
            'Fujifilm USB Tether mode receives new shots. Select New shots only '
            'for live shooting, or stop receiving and use a separate card import '
            'for older photos.',
      );
    }
    _requireOperations(run, [0x1015, 0x1008, 0x1009]);
    // libgphoto2/camlibs/ptp2/library.c explicitly identifies D38C as
    // Fujifilm PC Mode. config.c documents value 1 as PC Mode. D16E is
    // merely an unidentified property seen on some X-T3 bodies; it is not
    // the PC-mode selector. Read only: never switch the camera's USB mode.
    int? value;
    try {
      final mode = await _command(
        run,
        PtpTetherOperation.getPropertyValue,
        params: [PtpTetherPropertyCode.fujiPcMode],
      );
      final decoded = PtpTetherCodec.decodeValue(4, mode.data);
      if (decoded is! int) {
        throw const FormatException('Invalid Fujifilm PC Mode value.');
      }
      value = decoded;
    } on PtpTetherCommandException catch (error) {
      // Older bodies/firmware may not expose D38C. Do not guess a write:
      // fall back to a physical-shutter test using the actual PTP card list.
      if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
    }
    run.fujiPcMode = value;
    run.fujiPassiveProbe = value != 1;
    await _prepareFujiPriority(run);
    final events = run.info!.events;
    final hasPhotoEvents = events.contains(0xc004) || events.contains(0x4002);
    // libgphoto2/libfuji reconcile ObjectAdded with GetObjectHandles; the
    // temporary capture store may be reachable without GetStorageIDs.
    if (run.operations.contains(0x1007)) {
      try {
        final handles = await _prepareFujiHandles(run);
        if (run.storageIds.isNotEmpty || run.fujiCaptureStore != null) {
          run.fujiCardPolling = true;
          run.baselineHandles.addAll(handles);
          run.observedHandles.addAll(handles);
          run.baselineCount = handles.length;
          run.lastCardScan = _now();
        }
      } on PtpTetherCommandException catch (error) {
        // Some Fuji tether protocols expose host notifications but reject
        // card listing. Only a documented unsupported/busy PTP response
        // permits the existing event-based receiver to continue.
        if (!hasPhotoEvents ||
            !const {
              0x2005,
              0x2008,
              0x2009,
              0x2019,
              0x201d,
            }.contains(error.responseCode)) {
          rethrow;
        }
      }
    }
    if (!hasPhotoEvents && !run.fujiCardPolling) {
      throw PlatformException(
        code: 'TETHER_MODE_UNSUPPORTED',
        message:
            'This Fujifilm tether connection exposes neither a readable '
            'card photo list nor new-photo notifications. Select a supported '
            'USB TETHER SHOOTING mode; AirPix cannot safely monitor this mode.',
      );
    }
    if (run.fujiPassiveProbe) {
      if (!run.fujiCardPolling) {
        throw PlatformException(
          code: 'TETHER_MODE_NOT_CONFIRMED',
          message:
              'Fujifilm PC Mode could not be read and this camera does '
              'not expose a safe card-list fallback. Select USB TETHER '
              'SHOOTING AUTO/FIXED and reconnect.',
        );
      }
      await _verifyFujiPassiveShot(run);
    }
  }

  // D38C can be unavailable on older firmware. Prove the fallback path with
  // a fresh physical-shutter photo before accepting the PTP tether session.
  // Never write D38C, D208 or InitiateCapture.
  Future<void> _verifyFujiPassiveShot(_TetherRun run) async {
    final stores = run.storageIds.toSet();
    _emit(
      run,
      'status',
      'Fujifilm passive PTP test: take one new photo using the camera shutter. AirPix will not change USB mode or trigger capture.',
    );
    for (var attempt = 0; attempt < 20; attempt++) {
      _checkActive(run);
      await _delay(const Duration(milliseconds: 750));
      _checkActive(run);
      if (stores.length != run.storageIds.length ||
          !run.storageIds.containsAll(stores)) {
        throw PlatformException(
          code: 'CAMERA_STORAGE_CHANGED',
          message: 'Fujifilm storage changed during the physical-shutter test.',
        );
      }
      try {
        final handles = run.fujiCaptureStore != null
            ? await _fujiStoreHandles(run, run.fujiCaptureStore!)
            : await _cardHandles(run, requireStorage: false);
        for (final handle in handles.difference(run.baselineHandles)) {
          _checkActive(run);
          if (run.ignoredHandles.contains(handle)) continue;
          try {
            await _discoverCardPhoto(run, handle);
          } on PtpTetherCommandException catch (error) {
            if (!const {0x2009, 0x2019}.contains(error.responseCode)) rethrow;
          } on PlatformException catch (error) {
            if (error.code != 'CAMERA_FILE_NOT_READY' &&
                error.code != 'TETHER_FILE_TOO_LARGE') {
              rethrow;
            }
            if (error.code == 'TETHER_FILE_TOO_LARGE') {
              run.ignoredHandles.add(handle);
            }
          }
          if (run.pending.isNotEmpty) {
            run.lastCardScan = _now();
            _emit(
              run,
              'status',
              'Fujifilm physical-shutter test photo detected. Receiving through PTP.',
            );
            return;
          }
        }
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2019) rethrow;
      }
    }
    throw PlatformException(
      code: 'TETHER_PHYSICAL_SHUTTER_UNVERIFIED',
      message:
          'No new Fujifilm card photo appeared during the passive PTP '
          'test. Select USB TETHER SHOOTING AUTO/FIXED and check USB '
          'POWER SUPPLY/COMM SETTING. AirPix did not change camera settings.',
    );
  }

  // libgphoto2 config.c documents D207=2 as USB/PC control. AirPix
  // restores D207=1 (camera priority) only when the camera reports 2, so
  // the photographer retains the physical shutter. Never set PC priority.
  Future<void> _prepareFujiPriority(_TetherRun run) async {
    if (run.connection!.vendorId != 0x04cb &&
        run.info!.vendorExtensionId != 14) {
      return;
    }
    const property = 0xd207;
    Future<int?> readPriority() async {
      final response = await _command(run, 0x1015, params: [property]);
      return response.data.length == 2
          ? PtpTetherCodec.decodeValue(4, response.data) as int?
          : null;
    }

    int? priority;
    try {
      priority = await readPriority();
    } on PtpTetherCommandException catch (error) {
      if (!const {0x2005, 0x200a}.contains(error.responseCode)) rethrow;
      // Older bodies may not expose D207. Do not guess a write.
      return;
    }
    if (priority == 2) {
      await _command(
        run,
        0x1016,
        params: [property],
        data: PtpTetherCodec.encodeValue(4, 1),
      );
      priority = await readPriority();
    }
    if (priority != 1) {
      throw PlatformException(
        code: 'TETHER_CAMERA_SETTING_REQUIRED',
        message:
            'Fujifilm camera priority could not be confirmed. '
            'Release PC control and reconnect in USB tether shooting mode.',
      );
    }
  }

  Future<Set<int>> _fujiStoreHandles(_TetherRun run, int storage) async {
    final result = await _command(run, 0x1007, params: [storage, 0, 0]);
    return PtpTetherCodec.decodeUint32Array(result.data).toSet();
  }

  Future<Set<int>> _prepareFujiHandles(_TetherRun run) async {
    // A valid storage listing is preferred so old files can be baselined
    // and the live-view preview store is excluded. On models that reject
    // listing, the upstream still/all-store queries are read-only alternatives.
    const unsupported = {0x2005, 0x2008, 0x201d};
    if (run.operations.contains(0x1004)) {
      try {
        final handles = await _cardHandles(run, requireStorage: false);
        if (run.storageIds.isNotEmpty) return handles;
      } on PtpTetherCommandException catch (error) {
        if (!unsupported.contains(error.responseCode)) rethrow;
        run.storageIds.clear();
      }
    }
    // mikefsq/ptp: dedicated still store. libfuji/libgphoto2: all stores.
    for (final storage in const [0x10000001, 0xffffffff]) {
      try {
        final handles = await _fujiStoreHandles(run, storage);
        run.fujiCaptureStore = storage;
        return handles;
      } on PtpTetherCommandException catch (error) {
        if (!unsupported.contains(error.responseCode)) rethrow;
      }
    }
    return <int>{};
  }

  String _unsupportedCameraGuidance(
    _TetherRun run,
    String name,
    int vendor,
    int extension,
  ) {
    final model = run.info!.model.trim();
    final identity = model.isEmpty ? 'Connected camera' : model;
    if (run.fullObjectOnly) {
      return 'Fujifilm camera detected: $identity. Select USB TETHER SHOOTING '
          'AUTO/FIXED for new-shot transfer. USB CARD READER is for existing '
          'files; unsupported Fuji modes are rejected instead of locking the body.';
    }
    return '$identity has no supported shooting adapter in this build. '
        'Use camera FTP when available, or manual import for stored photos.';
  }

  Future<void> _prepareCanon(_TetherRun run) async {
    final model = run.info!.model.toLowerCase();
    // EOS M/PowerShot use different remote-control sequences. Never send
    // regular EOS mode commands to them; try standard read-only PTP instead.
    final needsDifferentAdapter =
        model.contains('powershot') ||
        (RegExp(r'eos\s+m').hasMatch(model) &&
            !RegExp(r'm6\s*(mark\s*)?ii').hasMatch(model));
    if (needsDifferentAdapter ||
        !run.operations.containsAll([0x9114, 0x9115, 0x9116])) {
      _prepareStandardPtpFallback(run, 'Canon');
      return;
    }
    // Mark before the request: cancellation can win after the camera accepted
    // it but before Dart receives its response, and cleanup is still required.
    _checkActive(run);
    run.canonRemote = true;
    await _command(run, 0x9114, params: [1]);
    _checkActive(run);
    run.canonEvents = true;
    await _command(run, 0x9115, params: [1]);
    if (run.operations.contains(0x9127)) {
      try {
        await _command(run, 0x9127, params: [0xd11c]);
      } on PtpTetherCommandException {
        // Initial GetEvent also supplies properties; an optional refresh request
        // may be refused by a body even when its opcode is advertised.
      }
    }
    for (var attempt = 0; attempt < 12; attempt++) {
      await _pollCanon(run);
      if (run.canonProperties.containsKey(0xd11c)) break;
      await _delay(const Duration(milliseconds: 100));
    }
    final destination = run.canonProperties[0xd11c];
    if (destination == null || destination <= 0 || destination == 4) {
      throw PlatformException(
        code: 'TETHER_CARD_RECORDING_REQUIRED',
        message:
            'Set the Canon camera to record to its memory card, then reconnect. '
            'AirPix will not change camera recording settings automatically.',
      );
    }
    run.canonCardDestination = destination;
    // Canon may change its advertised operations after entering remote mode.
    final updated = await _command(run, 0x1001);
    run.operations.addAll(
      PtpTetherCodec.decodeDeviceInfo(updated.data).operations,
    );
  }

  Future<void> _prepareNikon(_TetherRun run) async {
    if (!run.operations.contains(0x90c2)) {
      // libgphoto2 documents Nikon 1 and several older DSLR models that hide
      // or lack ChangeCameraMode. Do not guess vendor commands; verify the
      // physical shutter through the standard PTP card listing instead.
      _prepareStandardPtpFallback(run, 'Nikon');
      return;
    }
    // 0 returns control to the physical body. 1 would lock it into full PC
    // control and is deliberately never used by this receiver.
    run.nikonBodyMode = true;
    await _command(run, 0x90c2, params: [0]);
    // Discard old event notifications before the card baseline, without reading
    // or deleting any old images. They must not become new shots after arming.
    await _pollNikon(run);
  }

  Future<void> _prepareSonyQx(_TetherRun run) async {
    // Upstream libgphoto2 QX sequence: Connect(1), Connect(2), retrieve the
    // QX vendor-code tables, Connect(3), then GetAllDevicePropData. This is
    // distinct from Alpha's 0x9201/0x9202 SDIO protocol.
    if (run.connection!.vendorId != 0x054c ||
        !run.operations.contains(SonyCameraProtocol.qxConnect)) {
      throw PlatformException(
        code: 'TETHER_MODE_UNSUPPORTED',
        message:
            'Sony QX requires its matching USB identity and QX PTP protocol.',
      );
    }
    for (final phase in [1, 2]) {
      await _command(
        run,
        SonyCameraProtocol.qxConnect,
        params: [
          phase,
          SonyCameraProtocol.qxDeviceId,
          SonyCameraProtocol.qxDeviceId,
        ],
        busyRetries: 2,
      );
    }

    // 0x96FD returns a version followed by two counted uint16 code lists.
    // An empty reply is permitted by upstream firmware; malformed non-empty
    // replies are not. QX vendor opcodes are recorded, never blindly invoked.
    final vendorCodes = await _command(
      run,
      SonyCameraProtocol.qxGetVendorCodes,
      params: [SonyCameraProtocol.qxProtocolVersion],
      busyRetries: 2,
    );
    if (vendorCodes.data.isNotEmpty) {
      final capabilities = PtpTetherCodec.decodeSonyExtensionInfo(
        vendorCodes.data,
      );
      if (!SonyCameraProtocol.supportsVersion(capabilities.version)) {
        throw PlatformException(
          code: 'TETHER_MODE_UNSUPPORTED',
          message:
              'Unsupported Sony QX protocol version ${capabilities.version}.',
        );
      }
      run.sonyProtocol = capabilities.version;
      run.sonyQxOperations
        ..clear()
        ..addAll(capabilities.codes.where((code) => (code & 0x7000) == 0x1000));
      run.sonyQxEvents
        ..clear()
        ..addAll(capabilities.codes.where((code) => (code & 0x7000) == 0x4000));
      run.sonyQxPropertyCodes
        ..clear()
        ..addAll(capabilities.codes.where((code) => (code & 0x7000) == 0x5000));
    }

    await _command(
      run,
      SonyCameraProtocol.qxConnect,
      params: [3, SonyCameraProtocol.qxDeviceId, SonyCameraProtocol.qxDeviceId],
      busyRetries: 2,
    );

    // This is a read-only descriptor snapshot. It is optional only when the
    // camera does not advertise 0x96F6; an advertised but malformed response
    // fails closed. No QX property is ever written by the passive receiver.
    if (run.operations.contains(SonyCameraProtocol.qxGetAllDeviceProperties) ||
        run.sonyQxOperations.contains(
          SonyCameraProtocol.qxGetAllDeviceProperties,
        )) {
      final response = await _command(
        run,
        SonyCameraProtocol.qxGetAllDeviceProperties,
        busyRetries: 2,
      );
      if (response.data.length <= 8) {
        throw const FormatException('Invalid Sony QX property dataset');
      }
      run.sonyQxProperties = PtpTetherCodec.decodeSonyProperties(
        response.data,
        protocolVersion: run.sonyProtocol == 0
            ? SonyCameraProtocol.qxProtocolVersion
            : run.sonyProtocol,
      );
    }

    // QX uses the standard card/object path. This also enables the bounded
    // manual-shutter proof when the native USB layer cannot attest to it.
    _prepareStandardPtpFallback(run, 'Sony QX');
  }

  Future<void> _prepareSony(_TetherRun run) async {
    // QX has its own connect/capability exchange and must be selected before
    // the Alpha SDIO extension test. It supports card import and existing shots.
    if (run.operations.contains(SonyCameraProtocol.qxConnect)) {
      await _prepareSonyQx(run);
      return;
    }
    // Some Sony bodies expose standard PTP/MTP card access without the SDIO
    // PC Remote extension. Use the passive standard adapter if available;
    // it can read old/new card files without consuming Sony's RAM shot queue.
    if (!run.operations.contains(SonyCameraProtocol.extensionInfo)) {
      if (_hasStandardPhotoOperations(run)) {
        _prepareStandardPtpFallback(run, 'Sony');
        return;
      }
      throw PlatformException(
        code: 'TETHER_MODE_UNSUPPORTED',
        message:
            'Sony exposes neither the PC Remote SDIO extension nor a standard '
            'PTP card interface. Select PC Remote / Remote Shooting over USB.',
      );
    }
    if (uploadMode == LiveCameraUploadMode.existingAndNew) {
      // Sony PC Remote exposes a consumptive RAM queue, not the card backlog.
      // The generic standard-PTP fallback above can handle existing + new.
      throw PlatformException(
        code: 'TETHER_EXISTING_PHOTOS_UNAVAILABLE',
        message:
            'Sony PC Remote receives new shots only. Select New shots only, '
            'or reconnect in a standard PTP file-transfer mode for card import.',
      );
    }
    final profile = SonyCameraProfile.forModel(
      run.info!.model.isEmpty ? run.connection!.name : run.info!.model,
    );
    final diagnostics = SonyDiagnostics(
      profile: profile,
      firmware: run.info!.deviceVersion,
      productId: run.connection!.productId,
    );
    run.sonyDiagnostics = diagnostics;
    run.sonyRecovery = SonyErrorRecovery();
    diagnostics.stage = 'connect';
    // Upstream libgphoto2 gates this sequence on 0x9202, then sends
    // 0x9201 phases 1/2/3. Some bodies omit the connect opcode from the
    // advertised operation array even though the command itself works.
    _requireOperations(run, [SonyCameraProtocol.extensionInfo]);
    await _command(
      run,
      SonyCameraProtocol.connect,
      params: [1, 0, 0],
      busyRetries: profile.startupBusyRetries,
    );
    await _command(
      run,
      SonyCameraProtocol.connect,
      params: [2, 0, 0],
      busyRetries: profile.startupBusyRetries,
    );
    diagnostics.stage = 'negotiate';
    final capabilities = await _sonyExtensionInfo(run);
    run.sonyProtocol = capabilities.version;
    diagnostics.protocolVersion = capabilities.version;
    run.operations.addAll(
      capabilities.codes.where((code) => code >= 0x9000 && code < 0xa000),
    );
    diagnostics.stage = 'activate';
    await _command(
      run,
      SonyCameraProtocol.connect,
      params: [3, 0, 0],
      busyRetries: profile.startupBusyRetries,
    );
    run.sonyConnected = true;
    _requireOperations(run, [
      SonyCameraProtocol.readProperties,
      0x1008,
      0x1009,
    ]);
    diagnostics.stage = 'readiness';
    if (profile.startupGrace > Duration.zero) {
      _emit(
        run,
        'status',
        'Waiting for Sony ${profile.modelId} PC Remote to initialize…',
      );
      await _delay(profile.startupGrace);
    }
    // Wait for real readiness, not merely a successful PTP response. Busy
    // replies are explicitly retryable; malformed data and transport failures
    // are not. Every attempt replaces the full snapshot.
    for (var attempt = 0; ; attempt++) {
      try {
        await _readSonyProperties(run, forceFull: true, startupBusyRetries: 0);
        if (SonyCameraProtocol.hasRequiredProperties(run.sonyProperties)) break;
      } on PtpTetherCommandException catch (error) {
        if (!SonyErrorRecovery.isBusy(error.responseCode)) rethrow;
      }
      if (attempt >= profile.startupPropertyRetries) {
        throw PlatformException(
          code: 'TETHER_MODE_NOT_CONFIRMED',
          details: {
            'missingSonyProperties': SonyCameraProtocol.requiredProperties
                .where((code) => run.sonyProperties[code]?.intValue == null)
                .map((code) => '0x${code.toRadixString(16)}')
                .join(', '),
          },
          message:
              'Sony ${profile.modelId} did not expose all shooting properties. '
              'Check PC Remote mode and reconnect.',
        );
      }
      await _delay(SonyErrorRecovery.startupRetryDelay(attempt));
    }
    diagnostics.stage = 'baseline';
    await _ensureSonyBaselineIdle(run);
    diagnostics.stage = 'recording-destination';
    // Card recording is a prerequisite. The only property change permitted
    // here releases PC control back to the physical camera (D25A=0).
    await _requireSonyProperty(
      run,
      0xd222,
      17,
      help: profile.isA7R4
          ? 'Sony Alpha 7R IV: unplug USB. In Network > Ctrl w/ Smartphone, '
                'select Off. In Network > PC Remote Function, set PC Remote '
                'to On, PC Remote Cnct Method to USB, and Still Img. Save '
                'Dest. to PC+Camera. Do not select Mass Storage or MTP.'
          : 'On Sony Alpha 7 IV: Network > Cnct./Remote Sht. > Remote Shoot '
                'Setting > Still Img. Save Dest. > Dest.+Camera. On older Sony '
                'models, select PC Remote > PC+Camera. Use Remote Shooting over '
                'USB, not Mass Storage.',
    );
    diagnostics.stage = 'body-priority';
    await _releaseSonyBodyPriority(run);
    diagnostics.stage = 'verify-settings';
    await _readSonyProperties(run);
    if (run.sonyProperties[0xd222]?.intValue != 17 ||
        run.sonyProperties[0xd25a]?.intValue != 0) {
      throw PlatformException(
        code: 'TETHER_MODE_NOT_CONFIRMED',
        message:
            'The Sony camera did not confirm Camera priority and PC + Camera recording. Live shooting was not started.',
      );
    }
    await _ensureSonyBaselineIdle(run);
    diagnostics.stage = 'receiving';
  }

  Future<SonyExtensionInfo> _sonyExtensionInfo(_TetherRun run) async {
    // Some Sony bodies initially return a successful but empty dataset while
    // the remote connection initializes. libgphoto2 retries only this condition.
    // A nonempty malformed payload remains a protocol error, never success.
    // CrCmd uses the V3 query; expo-sony-camera uses the V2 query. Try
    // the legacy query only after an explicit V3 rejection or a bounded
    // sequence of successful but empty replies. Never retry malformed data,
    // transport errors or a timeout on a possibly desynchronised stream.
    final profile = run.sonyDiagnostics!.profile;
    for (final params in SonyCameraProtocol.capabilityQueries) {
      for (
        var attempt = 0;
        attempt < SonyErrorRecovery.capabilityAttemptsPerVersion;
        attempt++
      ) {
        final PtpTetherResponse response;
        try {
          response = await _command(
            run,
            SonyCameraProtocol.extensionInfo,
            params: params,
            busyRetries: profile.startupBusyRetries,
          );
        } on PtpTetherCommandException catch (error) {
          if (params.length == 2 &&
              SonyErrorRecovery.rejectsArgument(error.responseCode)) {
            break;
          }
          rethrow;
        }
        if (response.data.isNotEmpty) {
          final capabilities = PtpTetherCodec.decodeSonyExtensionInfo(
            response.data,
          );
          if (!SonyCameraProtocol.supportsVersion(capabilities.version)) {
            throw PlatformException(
              code: 'TETHER_MODE_UNSUPPORTED',
              message:
                  'Unsupported Sony PTP protocol version ${capabilities.version}.',
            );
          }
          if (capabilities.codes.isNotEmpty) return capabilities;
        }
        if (attempt + 1 < SonyErrorRecovery.capabilityAttemptsPerVersion) {
          await _delay(SonyErrorRecovery.capabilityRetryDelay);
        }
      }
    }
    throw PlatformException(
      code: 'TETHER_MODE_NOT_CONFIRMED',
      message:
          'The Sony camera did not finish preparing its remote shooting '
          'connection. Check PC Remote mode and reconnect.',
    );
  }

  Future<void> _ensureSonyBaselineIdle(_TetherRun run) async {
    final profile = run.sonyDiagnostics!.profile;
    for (var attempt = 0; attempt < profile.baselineChecks; attempt++) {
      final count =
          run.sonyProperties[SonyCameraProtocol.queueProperty]?.intValue;
      if (count == null) {
        throw PlatformException(
          code: 'TETHER_MODE_NOT_CONFIRMED',
          message:
              'The Sony camera did not expose its new-photo queue. Check USB PC Remote mode and reconnect.',
        );
      }
      if (SonyCameraProtocol.isQueueIdle(count)) return;
      if (SonyCameraProtocol.isQueueReady(count)) {
        // GetObject consumes a RAM entry. Never read and discard old pictures
        // just to manufacture an empty baseline.
        throw PlatformException(
          code: 'TETHER_PREVIOUS_PHOTOS_PENDING',
          message:
              'The Sony camera has photos waiting from an earlier PC Remote session. Finish that transfer before starting a new shooting session.',
        );
      }
      if (attempt + 1 < profile.baselineChecks) {
        await _delay(const Duration(milliseconds: 250));
        await _readSonyProperties(run);
      }
    }
    throw PlatformException(
      code: 'CAMERA_BUSY',
      message:
          'The Sony camera is finishing a photo. Wait for that transfer to finish, then start Live shooting again.',
    );
  }

  Future<void> _readSonyProperties(
    _TetherRun run, {
    bool forceFull = false,
    int? startupBusyRetries,
  }) async {
    final version3 = SonyCameraProtocol.isV3(run.sonyProtocol);
    final busyRetries =
        startupBusyRetries ??
        (run.ready ? 3 : run.sonyDiagnostics!.profile.startupBusyRetries);
    final withParameter = version3 && !run.sonyParameterlessProperties;
    var delta = withParameter && !forceFull && run.sonyProperties.isNotEmpty;
    PtpTetherResponse response;
    try {
      response = await _command(
        run,
        SonyCameraProtocol.readProperties,
        params: withParameter ? [delta ? 1 : 0] : const [],
        busyRetries: busyRetries,
      );
    } on PtpTetherCommandException catch (error) {
      // CrCmd uses an explicit full/diff argument; libgphoto2 reads this
      // property dataset without parameters, even after V3 negotiation.
      // Try that form only after a definitive parameter/operation rejection.
      if (!withParameter ||
          !SonyErrorRecovery.rejectsArgument(error.responseCode)) {
        rethrow;
      }
      response = await _command(
        run,
        SonyCameraProtocol.readProperties,
        busyRetries: busyRetries,
      );
      run.sonyParameterlessProperties = true;
      run.sonyDiagnostics!.parameterlessProperties = true;
      delta = false;
    }
    if (response.data.isEmpty && delta) {
      // A successful reply without a delta dataset is not proof that all
      // cached shooting settings remain valid. Recheck a full snapshot.
      await _readSonyProperties(run, forceFull: true);
      return;
    }
    if (response.data.isEmpty && !run.ready) {
      // Sony can return no data while initializing. The bounded startup
      // loop will request another full snapshot; never arm from an empty one.
      run.sonyProperties = {};
      return;
    }
    final properties = PtpTetherCodec.decodeSonyProperties(
      response.data,
      protocolVersion: run.sonyProtocol,
    );
    // Only a verified V3 difference query may preserve omitted properties.
    // Parameterless replies always replace the full snapshot.
    run.sonyProperties = delta
        ? {...run.sonyProperties, ...properties}
        : properties;
  }

  Future<void> _releaseSonyBodyPriority(_TetherRun run) async {
    final priority = run.sonyProperties[SonyCameraProtocol.priorityProperty];
    if (priority?.intValue == SonyCameraProtocol.cameraPriority) return;
    if (priority?.intValue == SonyCameraProtocol.pcPriority &&
        priority!.writable &&
        const {1, 2}.contains(priority.type) &&
        priority.form == 2 &&
        priority.values.contains(0) &&
        run.operations.contains(SonyCameraProtocol.writeProperty)) {
      final version3 = SonyCameraProtocol.isV3(run.sonyProtocol);
      try {
        try {
          await _command(
            run,
            0x9205,
            params: version3 ? [0xd25a, 1] : [0xd25a],
            data: Uint8List.fromList([0]),
          );
        } on PtpTetherCommandException catch (error) {
          // libgphoto2 uses the single-property form. Retry the exact same
          // Camera-priority value only after explicit argument rejection;
          // never retry an ambiguous transport failure or enable PC priority.
          if (!version3 ||
              !SonyErrorRecovery.rejectsArgument(error.responseCode)) {
            rethrow;
          }
          await _command(
            run,
            0x9205,
            params: [0xd25a],
            data: Uint8List.fromList([0]),
          );
        }
      } on PtpTetherCommandException catch (error) {
        // A well-framed rejection leaves manual camera setup available.
        // Transport/framing errors must propagate and close the native owner.
        throw PlatformException(
          code: 'TETHER_CAMERA_SETTING_REQUIRED',
          message:
              'Sony could not return control to Camera priority. Disconnect USB, '
              'select Camera priority on the camera, then reconnect.',
          details: error.details,
        );
      }
      final checks = run.sonyDiagnostics!.profile.priorityConfirmationChecks;
      for (var attempt = 0; attempt < checks; attempt++) {
        await _readSonyProperties(run, forceFull: true);
        if (run.sonyProperties[0xd25a]?.intValue == 0) return;
        if (attempt + 1 < checks) {
          await _delay(SonyErrorRecovery.startupRetryDelay(attempt));
        }
      }
    }
    // Never restore PC priority on Stop: returning local control is intentional.
    throw PlatformException(
      code: 'TETHER_CAMERA_SETTING_REQUIRED',
      message:
          'Sony Camera priority could not be confirmed. Disconnect USB and set '
          'control priority to Camera before reconnecting.',
    );
  }

  Future<void> _requireSonyProperty(
    _TetherRun run,
    int code,
    int value, {
    required String help,
  }) async {
    if (run.sonyProperties[code]?.intValue == value) return;
    throw PlatformException(
      code: 'TETHER_CAMERA_SETTING_REQUIRED',
      message:
          '$help AirPix leaves camera recording settings unchanged. '
          'Disconnect USB, set this on the camera, then reconnect.',
    );
  }

  Future<Set<int>> _cardHandles(
    _TetherRun run, {
    bool requireStorage = true,
  }) async {
    final response = await _command(run, 0x1004);
    final storages = PtpTetherCodec.decodeUint32Array(response.data)
        .where(
          (id) =>
              id != 0 &&
              id != 0xffffffff &&
              (run.family != _TetherFamily.fuji || id != 0x10000002) &&
              ((run.family != _TetherFamily.panasonic &&
                      run.family != _TetherFamily.olympus &&
                      run.family != _TetherFamily.leica &&
                      run.family != _TetherFamily.sigma &&
                      run.family != _TetherFamily.pentax &&
                      run.family != _TetherFamily.hasselblad &&
                      run.family != _TetherFamily.phaseOne) ||
                  id != 0x80000001),
        )
        .toSet();
    if (run.ready &&
        (storages.length != run.storageIds.length ||
            !storages.every(run.storageIds.contains))) {
      throw PlatformException(
        code: 'CAMERA_STORAGE_CHANGED',
        message:
            'The camera memory card changed. Start a new session before receiving more photos.',
      );
    }
    if (!run.ready) {
      run.storageIds
        ..clear()
        ..addAll(storages);
    }
    final result = <int>{};
    for (final storage in storages) {
      final objects = await _command(run, 0x1007, params: [storage, 0, 0]);
      result.addAll(PtpTetherCodec.decodeUint32Array(objects.data));
    }
    if (storages.isEmpty && !run.ready && requireStorage) {
      throw PlatformException(
        code: 'TETHER_CARD_RECORDING_REQUIRED',
        message:
            'Insert a writable memory card in the camera before starting Live shooting.',
      );
    }
    return result;
  }

  Future<void> _pollCanon(_TetherRun run) async {
    final response = await _command(run, 0x9116);
    for (final event in PtpTetherCodec.decodeCanonEvents(response.data)) {
      _consumeEvent(run, event);
    }
  }

  Future<void> _pollNikon(_TetherRun run) async {
    final extended = run.operations.contains(0x941c);
    if (!extended && !run.operations.contains(0x90c7)) return;
    final response = await _command(run, extended ? 0x941c : 0x90c7);
    for (final event in PtpTetherCodec.decodeNikonEvents(
      response.data,
      extended: extended,
    )) {
      _consumeEvent(run, event);
    }
  }

  void _consumeEvent(_TetherRun run, PtpTetherEvent event) {
    final property = event.propertyCode;
    if (property != null) {
      if (event.kind == PtpTetherEventKind.propertyChanged &&
          event.propertyValue != null) {
        run.canonProperties[property] = event.propertyValue!;
      } else if (event.kind == PtpTetherEventKind.propertyChoices) {
        run.canonChoices[property] = event.propertyValues;
      }
    }
    if (!run.ready) return;
    if (run.family == _TetherFamily.nikon &&
        event.kind == PtpTetherEventKind.objectTransfer) {
      _reportPollError(
        run,
        PlatformException(
          code: 'TETHER_MODE_CHANGED',
          message:
              'The Nikon camera reported a PC-memory capture instead of a card photo. Select recording to the camera card and start a new session.',
        ),
      );
      return;
    }
    final handle = event.handle;
    if (event.kind == PtpTetherEventKind.objectRemoved && handle != null) {
      run.canonHostMetadata.remove(handle);
      _clearMetadataRetry(run, handle);
      run.eventHandles.remove(handle);
      run.observedHandles.remove(handle);
      run.baselineHandles.remove(handle);
      run.existingHandles.remove(handle);
      run.ignoredHandles.remove(handle);
      run.currentIds.remove(handle);
      run.generations[handle] = (run.generations[handle] ?? 0) + 1;
    } else if (handle != null &&
        (event.kind == PtpTetherEventKind.objectAdded ||
            event.kind == PtpTetherEventKind.objectTransfer)) {
      // A fresh camera notification can announce that an earlier provisional
      // object is now complete; allow its metadata to be checked immediately.
      _clearMetadataRetry(run, handle);
      run.eventHandles.add(handle);
      if (run.family == _TetherFamily.canonEos &&
          event.kind == PtpTetherEventKind.objectTransfer) {
        run.hostTransferHandles.add(handle);
        run.canonHostMetadata.remove(handle);
        // Only the classic C186 event has verified full-width size/name fields.
        // Some EOS bodies expose their RAM handle through GetPartialObject but
        // reject standard GetObjectInfo for it. Keep this exact event metadata
        // as a bounded fallback; never invent the size of C1A9/C1B8 objects.
        final name = event.name;
        final size = event.size;
        final format = event.format;
        if (event.code == 0xc186 &&
            name != null &&
            name.isNotEmpty &&
            name.length <= 255 &&
            !name.contains('/') &&
            !name.contains('\\') &&
            size != null &&
            size > 0 &&
            size <= _maxPhotoBytes &&
            format != null &&
            format > 0 &&
            format != 0x3001) {
          final metadata = PtpObjectInfo(
            handle: handle,
            format: format,
            size: size,
            name: name,
            captureDate: '',
            modificationDate: '',
            parent: 0,
            storage: 0,
          );
          if (_isPhoto(metadata)) run.canonHostMetadata[handle] = metadata;
        }
      }
    }
  }

  void _nativeEvent(_TetherRun run, Map<Object?, Object?> event) {
    if (event['sessionId'] != run.id || run.closed || run.stopping) return;
    final type = event['type'];
    if (type == 'disconnected') {
      run.disconnected = true;
      run.timer?.cancel();
      _emit(
        run,
        'disconnected',
        event['message']?.toString() ?? 'Camera disconnected.',
        code: event['code']?.toString() ?? 'USB_CAMERA_DISCONNECTED',
      );
      return;
    }
    if (type == 'ptpEvent') {
      final bytes = event['data'];
      if (bytes is Uint8List) {
        try {
          final packet = PtpTetherCodec.decodeUsbEvent(
            bytes,
            vendorExtensionId: switch (run.family) {
              _TetherFamily.nikon => 10,
              _TetherFamily.sony => 17,
              _TetherFamily.fuji => 14,
              _TetherFamily.panasonic => 28,
              _TetherFamily.olympus => 0xfffd,
              _ => 0,
            },
          );
          // RAM/preview notifications are not card handles. Ignore them and
          // let card reconciliation verify the target and discover the original.
          final invalidMode =
              run.family == _TetherFamily.olympus &&
              const {0xc005, 0xc105}.contains(packet.code);
          if (invalidMode && run.ready) {
            _reportPollError(
              run,
              PlatformException(
                code: 'TETHER_MODE_CHANGED',
                message:
                    'The OM camera ended its control connection. '
                    'Receiving stopped; reconnect '
                    'in the documented shooting mode with card recording.',
              ),
            );
            return;
          }
          if (packet.code == 0x4004 || packet.code == 0x4005) {
            if (!run.ready && run.mediumFormatPassiveProbe) {
              run.mediumFormatStorageChanged = true;
              return;
            }
            if (run.ready && run.family == _TetherFamily.leica) {
              _reportPollError(
                run,
                PlatformException(
                  code: 'CAMERA_STORAGE_CHANGED',
                  message:
                      'Leica camera storage changed. Closing its vendor session safely.',
                ),
              );
              return;
            }
            if (run.ready) {
              run.disconnected = true;
              run.timer?.cancel();
              _emit(
                run,
                'disconnected',
                'The camera memory card changed. Start a new session to index it safely.',
                code: 'CAMERA_STORAGE_CHANGED',
              );
            }
            return;
          }
          if (run.family != _TetherFamily.sony || run.standardPtpFallback) {
            _consumeEvent(run, packet);
          }
        } on FormatException {
          // Notifications are hints; vendor polling and card reconciliation
          // remain authoritative and cannot mistake malformed bytes for a file.
        }
      }
      if (run.ready) {
        unawaited(
          _refresh(
            run,
          ).catchError((Object error) => _reportPollError(run, error)),
        );
      }
    } else if (type == 'catalogHint' ||
        type == 'catalogAdded' ||
        type == 'catalogRemoved' ||
        type == 'catalogReady') {
      // ImageCaptureCore is an iOS-only backup signal. Raw/vendor PTP remains
      // authoritative; these hints only wake the same reconciliation logic.
      if (run.ready) {
        if (type != 'catalogReady' &&
            (run.family != _TetherFamily.sony || run.standardPtpFallback)) {
          final rawHandle = event['handle'];
          final handle = rawHandle is num ? rawHandle.toInt() : null;
          if (handle != null && handle > 0 && handle <= 0xffffffff) {
            _consumeEvent(
              run,
              PtpTetherEvent(
                code: type == 'catalogRemoved' ? 0x4003 : 0x4002,
                kind: type == 'catalogRemoved'
                    ? PtpTetherEventKind.objectRemoved
                    : PtpTetherEventKind.objectAdded,
                handle: handle,
                name: event['name']?.toString(),
                size: (event['size'] as num?)?.toInt(),
              ),
            );
          }
        }
        unawaited(
          _refresh(
            run,
          ).catchError((Object error) => _reportPollError(run, error)),
        );
      }
    } else if (type == 'error') {
      _emit(
        run,
        'error',
        event['message']?.toString() ?? 'Camera communication failed.',
        code: event['code']?.toString(),
      );
    } else if (event['message'] != null) {
      _emit(run, 'status', event['message'].toString());
    }
  }

  void _reportPollError(_TetherRun run, Object error) {
    if (run.stopping || run.closed || run.disconnected) return;
    final code = error is PlatformException ? error.code : 'PTP_PROTOCOL_ERROR';
    final message = error is PlatformException
        ? error.message ?? code
        : '$error';
    final sonyRecoveryRequired =
        run.family == _TetherFamily.sony &&
        !run.standardPtpFallback &&
        code == SonyErrorRecovery.recoveryRequired;
    if (sonyRecoveryRequired ||
        error is FormatException ||
        const {
          'USB_CAMERA_DISCONNECTED',
          'LIVE_CAMERA_SESSION_ENDED',
          'PTP_SESSION_ENDED',
          'PTP_INVALID_RESPONSE',
          'PTP_TRANSACTION_TIMEOUT',
          'CAMERA_SESSION_ENDED',
          'PTP_SESSION_CLOSED',
          'PTP_TIMEOUT',
          'PTP_TETHER_TIMEOUT',
          'PTP_TRANSACTION_MISMATCH',
          'PTP_SEQUENCE_ERROR',
          'PTP_INVALID_PACKET',
          'PTP_TRANSPORT_FAILED',
          'PTP_WRITE_FAILED',
          'PTP_DATA_LIMIT',
          'TETHER_MODE_CHANGED',
          'PTP_SHOOTING_COMMAND_BLOCKED',
          'CAMERA_STORAGE_CHANGED',
        }.contains(code)) {
      run.canReleaseAfterError =
          sonyRecoveryRequired ||
          code == 'TETHER_MODE_CHANGED' ||
          code == 'PTP_SHOOTING_COMMAND_BLOCKED' ||
          (run.family == _TetherFamily.leica &&
              code == 'CAMERA_STORAGE_CHANGED');
      run.disconnected = true;
      run.timer?.cancel();
      _emit(run, 'disconnected', message, code: code);
      // A completed mode-change reply or a locally blocked command is safe
      // to close/restore. A broken transport gets no further rollback bytes.
      if (run.canReleaseAfterError) {
        unawaited(stop(run.id).catchError((Object _) {}));
      }
    } else {
      _emit(run, 'error', 'Camera check will retry. $message', code: code);
    }
  }

  Future<void> _refresh(_TetherRun run) {
    final current = run.refresh;
    if (current != null) return current;
    if (run.pollRetryAfter?.isAfter(_now()) == true) return Future.value();
    // An ordinary PTP DeviceBusy response is expected while the physical
    // shutter is exposing/writing a photo. Do not claim a broken connection
    // or repeat a red failure on each 1-second poll: retry next tick.
    final future = _serial(run, () async {
      try {
        await _refreshInside(run);
        run.consecutiveCameraBusyChecks = 0;
      } on PtpTetherCommandException catch (error) {
        if (error.responseCode != 0x2019) rethrow;
        run.consecutiveCameraBusyChecks++;
        if (run.consecutiveCameraBusyChecks == 1 ||
            run.consecutiveCameraBusyChecks % 15 == 0) {
          _emit(
            run,
            'status',
            run.consecutiveCameraBusyChecks < 15
                ? 'Camera is saving a shot; AirPix will check again without '
                      'interrupting the physical shutter.'
                : 'Camera has stayed busy; keep it awake and close other '
                      'apps using its USB connection.',
          );
        }
      }
    });
    run.refresh = future;
    return future.whenComplete(() => run.refresh = null);
  }

  /// Full card-handle enumeration can block a camera busy saving a physical
  /// shutter shot. Small cards use a one-second fallback; large cards
  /// use a scan capped at five seconds. PTP events still wake photo handling early,
  /// without relying on them for correctness.
  Duration _effectiveCardScanInterval(_TetherRun run) {
    if (cardScanInterval <= Duration.zero ||
        cardScanInterval > const Duration(seconds: 5)) {
      return cardScanInterval;
    }
    final extra = (run.observedHandles.length ~/ 500).clamp(0, 4);
    return Duration(
      milliseconds: (cardScanInterval.inMilliseconds * (1 + extra)).clamp(
        cardScanInterval.inMilliseconds,
        5000,
      ),
    );
  }

  Future<void> _refreshInside(_TetherRun run) async {
    if (!run.ready) return;
    final before = run.pending.length;
    final liveBefore = run.pending.values
        .where((photo) => !photo.existing)
        .length;
    if (!run.standardPtpFallback) {
      switch (run.family!) {
        case _TetherFamily.canonEos:
          await _pollCanon(run);
          final destination = run.canonProperties[0xd11c];
          if (destination != null && (destination == 0 || destination == 4)) {
            throw PlatformException(
              code: 'TETHER_MODE_CHANGED',
              message:
                  'The Canon camera stopped recording to its card. Reconnect after restoring card recording.',
            );
          }
        case _TetherFamily.nikon:
          await _pollNikon(run);
        case _TetherFamily.sony:
          await _refreshSony(run);
        case _TetherFamily.fuji:
          break;
        case _TetherFamily.panasonic:
        case _TetherFamily.olympus:
        case _TetherFamily.pentax:
        case _TetherFamily.leica:
        case _TetherFamily.sigma:
        case _TetherFamily.hasselblad:
        case _TetherFamily.phaseOne:
        case _TetherFamily.standard:
          break;
      }
    }
    if (run.family != _TetherFamily.sony || run.standardPtpFallback) {
      final lastScan = run.lastCardScan;
      if ((run.family != _TetherFamily.fuji || run.fujiCardPolling) &&
          (lastScan == null ||
              _now().difference(lastScan) >= _effectiveCardScanInterval(run))) {
        if (!run.standardPtpFallback && run.family == _TetherFamily.panasonic) {
          await _verifyPanasonicRecording(run);
        } else if (!run.standardPtpFallback &&
            run.family == _TetherFamily.olympus) {
          await _verifyOlympusRecording(run);
        }
        final handles = run.fujiCaptureStore != null
            ? await _fujiStoreHandles(run, run.fujiCaptureStore!)
            : await _cardHandles(run);
        // A previous InvalidObjectHandle can refer to a removed or temporary
        // card entry. Retire that hint only when a subsequent complete scan
        // also confirms it absent. Host/RAM transfers are not card entries.
        for (final missing in run.missingMetadataHandles.toList()) {
          if (!handles.contains(missing) &&
              !run.hostTransferHandles.contains(missing)) {
            run.eventHandles.remove(missing);
            run.existingHandles.remove(missing);
            _clearMetadataRetry(run, missing);
          }
        }
        // A missed removal event must not make a reused handle disappear forever.
        for (final old in run.observedHandles.difference(handles).toList()) {
          run.observedHandles.remove(old);
          run.baselineHandles.remove(old);
          run.existingHandles.remove(old);
          run.currentIds.remove(old);
          run.ignoredHandles.remove(old);
          _clearMetadataRetry(run, old);
          run.generations[old] = (run.generations[old] ?? 0) + 1;
        }
        run.eventHandles.addAll(handles.difference(run.observedHandles));
        run.lastCardScan = _now();
      } else if (run.eventHandles.any(
        (handle) =>
            !run.baselineHandles.contains(handle) &&
            !run.ignoredHandles.contains(handle),
      )) {
        // An event can arrive between full scans. Recheck the recording
        // target before acting on it; a host-only mode must not slip through
        // that interval. Keep the extra queries specific to these two brands.
        if (!run.standardPtpFallback && run.family == _TetherFamily.panasonic) {
          await _verifyPanasonicRecording(run);
        } else if (!run.standardPtpFallback &&
            run.family == _TetherFamily.olympus) {
          await _verifyOlympusRecording(run);
        }
      }
      for (final handle in run.eventHandles.toList()) {
        _checkActive(run);
        if (run.baselineHandles.contains(handle) ||
            run.ignoredHandles.contains(handle)) {
          run.eventHandles.remove(handle);
          continue;
        }
        await _tryDiscoverCardPhoto(run, handle);
      }
      if (run.family != _TetherFamily.fuji) {
        final livePending = run.pending.values
            .where((photo) => !photo.existing)
            .length;
        final existingPending = run.pending.length - livePending;
        if (livePending == 0 ||
            (existingPending == 0 && livePending == liveBefore)) {
          // Fresh shots win this check. A previously pending shot may be waiting
          // for its own retry; once the old batch drains, let the backlog progress
          // as well so that one failed live download cannot starve the card.
          await _discoverExistingBatch(run);
        }
      }
    }
    if (run.pending.length > before) {
      _emit(run, 'photosAvailable', 'Camera photo ready to receive.');
    }
  }

  Future<void> _discoverExistingBatch(_TetherRun run) async {
    if (run.existingHandles.isEmpty) return;
    var remaining =
        _maxExistingPending -
        run.pending.values.where((photo) => photo.existing).length;
    if (remaining <= 0) return;
    var attempts = 0;
    var progressed = false;
    // Snapshot only candidates for this bounded batch. Backoff entries stay in
    // the backlog without blocking later complete photos or causing a hot loop.
    final candidates = run.existingHandles
        .where(
          (handle) => run.metadataRetryAfter[handle]?.isAfter(_now()) != true,
        )
        .take(_existingMetadataBatchSize)
        .toList(growable: false);
    for (final handle in candidates) {
      _checkActive(run);
      if (!run.existingHandles.contains(handle)) continue;
      if (attempts >= _existingMetadataBatchSize || remaining <= 0) break;
      attempts++;
      final before = run.pending.length;
      if (await _tryDiscoverCardPhoto(run, handle, existing: true)) {
        run.existingHandles.remove(handle);
        progressed = true;
      }
      remaining -= run.pending.length - before;
      // A native hint can arrive while metadata is in flight. Resume event
      // polling before spending another card request on the initial backlog.
      if (run.eventHandles.any((id) => !run.baselineHandles.contains(id))) {
        break;
      }
    }
    if (progressed && run.pending.isEmpty && _hasReadyExistingWork(run)) {
      // A card can contain many folders or non-photo objects. Continue indexing
      // after productive batches, but never spin on only busy/missing objects.
      _emit(run, 'photosAvailable', 'Checking existing camera photos…');
    }
  }

  bool _hasReadyExistingWork(_TetherRun run) => run.existingHandles.any(
    (handle) => run.metadataRetryAfter[handle]?.isAfter(_now()) != true,
  );

  Future<bool> _tryDiscoverCardPhoto(
    _TetherRun run,
    int handle, {
    bool existing = false,
  }) async {
    if (run.metadataRetryAfter[handle]?.isAfter(_now()) == true) return false;
    try {
      await _discoverCardPhoto(run, handle, existing: existing);
      _clearMetadataRetry(run, handle);
      return true;
    } on PlatformException catch (error) {
      if (error.code == 'CAMERA_FILE_NOT_READY') {
        // Incomplete length/name data must not consume every poll in a burst.
        // A fresh camera notification can end this backoff early.
        _retryMetadataLater(run, handle);
        return false;
      }
      if (error is! PtpTetherCommandException ||
          error.opcode != 0x1008 ||
          run.hostTransferHandles.contains(handle) ||
          (error.responseCode != 0x2009 &&
              error.responseCode != 0x2019 &&
              !(run.family == _TetherFamily.fuji &&
                  error.responseCode == 0x200f))) {
        // Transport, framing, permission and consumptive-buffer failures must
        // never be mistaken for a still-writing card photograph.
        rethrow;
      }
      // Fujifilm X-T3 may report AccessDenied for an already-consumed
      // temporary object. Retire it only after a complete scan confirms absence.
      if (error.responseCode == 0x2009 || error.responseCode == 0x200f) {
        run.missingMetadataHandles.add(handle);
      }
      _retryMetadataLater(run, handle);
      return false;
    }
  }

  void _retryMetadataLater(_TetherRun run, int handle) {
    final failures = (run.metadataFailures[handle] ?? 0) + 1;
    run.metadataFailures[handle] = failures;
    final exponent = failures > 5 ? 4 : failures - 1;
    run.metadataRetryAfter[handle] = _now().add(
      Duration(milliseconds: 500 * (1 << exponent)),
    );
    if (failures == 1) {
      _emit(
        run,
        'status',
        'One camera photo is still being prepared. Other photos continue to upload.',
      );
    }
  }

  void _clearMetadataRetry(_TetherRun run, int handle) {
    run.metadataRetryAfter.remove(handle);
    run.metadataFailures.remove(handle);
    run.missingMetadataHandles.remove(handle);
  }

  Future<({PtpObjectInfo info, bool fromCanonEvent})> _photoMetadata(
    _TetherRun run,
    int handle, {
    int busyRetries = 3,
  }) async {
    try {
      final response = await _command(
        run,
        0x1008,
        params: [handle],
        busyRetries: busyRetries,
      );
      return (
        info: PtpTetherCodec.decodeObjectInfo(response.data, handle: handle),
        fromCanonEvent: false,
      );
    } on PtpTetherCommandException catch (error) {
      if (run.family == _TetherFamily.canonEos &&
          run.hostTransferHandles.contains(handle) &&
          (error.responseCode == 0x2009 || error.responseCode == 0x2005)) {
        final metadata = run.canonHostMetadata[handle];
        if (metadata != null) {
          _validatePhoto(metadata);
          return (info: metadata, fromCanonEvent: true);
        }
      }
      rethrow;
    }
  }

  Future<void> _discoverCardPhoto(
    _TetherRun run,
    int handle, {
    bool existing = false,
    bool requireListedStorage = false,
  }) async {
    // Busy metadata is retried on a later poll, so one writing photo cannot
    // spend several request/retry delays ahead of every other burst image.
    final metadata = await _photoMetadata(run, handle, busyRetries: 0);
    _checkActive(run);
    final info = metadata.info;
    if ((requireListedStorage ||
            run.family == _TetherFamily.hasselblad ||
            run.family == _TetherFamily.phaseOne) &&
        !run.storageIds.contains(info.storage)) {
      // Do not treat a transient host object as a card capture. Keep the
      // original on the camera; the next card reconciliation can retry it.
      if (!requireListedStorage) {
        run.eventHandles.remove(handle);
      }
      return;
    }
    if ((run.family == _TetherFamily.panasonic ||
            run.family == _TetherFamily.olympus ||
            run.family == _TetherFamily.leica ||
            run.family == _TetherFamily.sigma ||
            run.family == _TetherFamily.pentax ||
            run.family == _TetherFamily.hasselblad ||
            run.family == _TetherFamily.phaseOne) &&
        info.storage == 0x80000001) {
      // Upstream excludes the virtual SDRAM store from normal card listing.
      // Catalog and event hints must not reintroduce its preview/RAM objects.
      run.ignoredHandles.add(handle);
      run.observedHandles.add(handle);
      run.eventHandles.remove(handle);
      return;
    }
    if (run.family == _TetherFamily.fuji && info.storage == 0x10000002) {
      // The all-store fallback may include the separate live-view store.
      // Preview frames are not physical-shutter photographs.
      run.ignoredHandles.add(handle);
      run.observedHandles.add(handle);
      run.eventHandles.remove(handle);
      return;
    }
    final extension = info.name.split('.').last.toLowerCase();
    final mediumFormatRaw =
        info.format != 0x3001 &&
        ((run.family == _TetherFamily.hasselblad &&
                const {'3fr', 'fff'}.contains(extension)) ||
            (run.family == _TetherFamily.phaseOne && extension == 'iiq'));
    if (!_isPhoto(info) && !mediumFormatRaw) {
      if (info.format == 0x3001 ||
          const {
            'mp4',
            'mov',
            'avi',
            'wav',
            'mp3',
            'xmp',
            'thm',
            'ctg',
            'xml',
          }.contains(info.name.split('.').last.toLowerCase())) {
        run.ignoredHandles.add(handle);
        run.observedHandles.add(handle);
        run.eventHandles.remove(handle);
        return;
      }
      throw PlatformException(
        code: 'CAMERA_FILE_NOT_READY',
        message:
            'The camera has not finished this photo’s filename and metadata.',
      );
    }
    if (existing && info.size > _maxPhotoBytes) {
      // One old, permanently unsupported file must not pin the entire backlog
      // ahead of later valid photos. Do not read or delete its camera original.
      run.ignoredHandles.add(handle);
      run.observedHandles.add(handle);
      run.eventHandles.remove(handle);
      _emit(
        run,
        'error',
        '${info.name} exceeds the 512 MB camera transfer limit and was skipped. '
            'Other photos continue uploading; the original remains on the camera.',
        code: 'TETHER_FILE_TOO_LARGE',
      );
      return;
    }
    _validatePhoto(info);
    final queued = run.pending[run.currentIds[handle]];
    if (queued != null &&
        queued.info.name == info.name &&
        (queued.info.captureDate.isEmpty ||
            info.captureDate.isEmpty ||
            queued.info.captureDate == info.captureDate)) {
      queued.info = info;
      queued.usesCanonEventMetadata = metadata.fromCanonEvent;
      run.observedHandles.add(handle);
      run.eventHandles.remove(handle);
      return;
    }
    final id = _photoId(run, handle, info, run.generations[handle] ?? 0);
    if (!run.delivered.contains(id)) {
      run.pending.putIfAbsent(
        id,
        () => _TetherPhoto(
          id: id,
          handle: handle,
          info: info,
          hostTransfer: run.hostTransferHandles.contains(handle),
          usesCanonEventMetadata: metadata.fromCanonEvent,
          existing: existing,
        ),
      );
    }
    run.currentIds[handle] = id;
    run.observedHandles.add(handle);
    run.eventHandles.remove(handle);
  }

  Future<void> _refreshSony(_TetherRun run) async {
    await _readSonyProperties(run);
    if (run.sonyProperties[0xd25a]?.intValue != 0 ||
        run.sonyProperties[0xd222]?.intValue != 17) {
      throw PlatformException(
        code: 'TETHER_MODE_CHANGED',
        message:
            'Sony Camera priority or PC + Camera recording changed. Start a new session after restoring those settings.',
      );
    }
    // One pending logical object per fixed handle. The complete native download
    // advances Sony's RAM queue; acknowledge local persistence before discovering
    // the next entry, even if its name and size are identical.
    if (run.pending.values.any((photo) => photo.sonyMemory)) return;
    final available = run.sonyProperties[0xd215]?.intValue;
    if (available == null) {
      throw PlatformException(
        code: 'PTP_INVALID_RESPONSE',
        message: 'Sony photo queue state is missing.',
      );
    }
    if (!SonyCameraProtocol.isQueueReady(available)) {
      if (SonyCameraProtocol.isQueueIdle(available)) {
        run.sonyRecovery.resetMetadata();
      }
      return;
    }
    if (!run.sonyRecovery.canReadMetadata(_now())) return;
    final PtpTetherResponse response;
    try {
      response = await _command(
        run,
        0x1008,
        params: [_sonyMemoryHandle],
        busyRetries: 0,
      );
    } on PtpTetherCommandException catch (error) {
      // Sony may advertise a ready RAM entry just before its metadata is
      // readable. Like expo-sony-camera, retry the READ-ONLY GetObjectInfo
      // on the next poll; never retry a potentially consumptive GetObject.
      if (!SonyErrorRecovery.metadataNotReady(error.responseCode)) rethrow;
      final exhausted = run.sonyRecovery.recordMetadataFailure(_now());
      if (exhausted) {
        final failure = PlatformException(
          code: SonyErrorRecovery.recoveryRequired,
          message:
              'Sony photo metadata is still unavailable. Reconnect PC Remote '
              'after checking the camera; card originals are preserved.',
          details: error.details,
        );
        // Stop this Sony session even if pending() rather than the timer
        // triggered the final failure. No additional RAM object is consumed.
        _reportPollError(run, failure);
        throw failure;
      }
      if (run.sonyRecovery.metadataFailures == 1) {
        _emit(
          run,
          'status',
          'Sony is preparing a new photo; AirPix will retry.',
        );
      }
      return;
    }
    run.sonyRecovery.resetMetadata();
    final info = PtpTetherCodec.decodeObjectInfo(
      response.data,
      handle: _sonyMemoryHandle,
    );
    if (!_isPhoto(info)) {
      throw PlatformException(
        code: 'TETHER_FILE_FORMAT_UNSUPPORTED',
        message:
            'The Sony transfer queue contains a file that is not a supported still photo. Transfer it with the camera software before continuing.',
      );
    }
    _validatePhoto(info);
    final id = _photoId(
      run,
      _sonyMemoryHandle,
      info,
      ++run.sonySequence,
      sessionScoped: true,
    );
    run.pending[id] = _TetherPhoto(
      id: id,
      handle: _sonyMemoryHandle,
      info: info,
      sonyMemory: true,
    );
  }

  bool _isPhoto(PtpObjectInfo info) =>
      info.format != 0x3001 &&
      _extensions.contains(info.name.split('.').last.toLowerCase());

  void _validatePhoto(PtpObjectInfo info) {
    if (info.size <= 0 || info.size > _maxPhotoBytes || info.name.isEmpty) {
      throw PlatformException(
        code: info.size <= 0
            ? 'CAMERA_FILE_NOT_READY'
            : 'TETHER_FILE_TOO_LARGE',
        message: info.size <= 0
            ? 'The camera is still finishing this photo. It will be checked again.'
            : 'This camera file is larger than the supported 512 MB photo transfer limit.',
      );
    }
  }

  String _photoId(
    _TetherRun run,
    int handle,
    PtpObjectInfo info,
    int generation, {
    bool sessionScoped = false,
  }) =>
      '${run.connection!.cameraId}|${sessionScoped ? run.id : "card"}|'
      '$handle|${info.name.length}:${info.name}|'
      '${info.captureDate}|$generation';

  _TetherRun _run(String sessionId, {bool allowClosed = false}) {
    final run = _runs[sessionId];
    if (run == null || (!allowClosed && (run.closed || run.stopping))) {
      throw PlatformException(
        code: 'LIVE_CAMERA_SESSION_ENDED',
        message: 'This camera session has ended.',
      );
    }
    return run;
  }

  @override
  Future<List<ConnectedCameraImage>> pending(String sessionId) async {
    final run = _run(sessionId);
    await _refresh(run);
    final ordered = uploadMode == LiveCameraUploadMode.existingAndNew
        ? [
            ...run.pending.values.where((photo) => !photo.existing),
            ...run.pending.values.where((photo) => photo.existing),
          ]
        : run.pending.values;
    return ordered
        .map(
          (photo) => ConnectedCameraImage(
            id: photo.id,
            name: photo.info.name,
            size: photo.info.size,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<OtgPickedFile> download(String sessionId, String imageId) {
    final run = _run(sessionId);
    return _serial(run, () async {
      final photo = run.pending[imageId];
      if (photo == null) throw PlatformException(code: 'CAMERA_FILES_MISSING');
      final staged = photo.staged;
      if (staged != null) {
        if (await _stagedFileExists(staged)) return staged;
        // A consumed Sony buffer must never be re-read under the old ID.
        if (photo.sonyMemory) {
          throw PlatformException(
            code: 'PTP_STAGED_FILE_MISSING',
            message:
                'The received Sony photo’s local copy is missing. Its camera-card original is preserved.',
          );
        }
      }
      if (!photo.sonyMemory && !photo.usesCanonEventMetadata) {
        // Some cameras publish metadata before the final file length is known.
        // Refresh it on each download attempt without changing this delivery ID.
        final metadata = await _photoMetadata(run, photo.handle);
        final latest = metadata.info;
        if (latest.name != photo.info.name ||
            (latest.captureDate.isNotEmpty &&
                photo.info.captureDate.isNotEmpty &&
                latest.captureDate != photo.info.captureDate)) {
          throw PlatformException(
            code: 'CAMERA_FILES_MISSING',
            message:
                'The original camera photo was replaced before it could be copied.',
          );
        }
        _validatePhoto(latest);
        photo.info = latest;
        photo.usesCanonEventMetadata = metadata.fromCanonEvent;
      }
      final partialOpcode = photo.sonyMemory || run.fullObjectOnly
          ? null
          : run.operations.contains(0x101b)
          ? 0x101b
          : run.family == _TetherFamily.canonEos &&
                run.operations.contains(0x9107)
          ? 0x9107
          : null;
      PtpShootingSafety.requirePassive(
        partialOpcode ?? 0x1009,
        vendorId: run.connection?.vendorId ?? 0,
      );
      final file = await _link.download(
        sessionId,
        transferId: photo.id,
        handle: photo.handle,
        name: photo.info.name,
        expectedSize: photo.info.size,
        partialOpcode: partialOpcode,
      );
      photo.staged = OtgPickedFile(
        path: file.path,
        name: photo.info.name,
        id: photo.id,
      );
      // A fully received file remains saveable by its original session even if
      // Stop wins just after the native file flush completes.
      return photo.staged!;
    });
  }

  @override
  Future<void> acknowledge(String sessionId, List<String> imageIds) async {
    final run = _runs[sessionId];
    if (run == null) {
      await _link.acknowledge(sessionId, imageIds);
      return;
    }
    Future<void> finish() async {
      for (final id in imageIds) {
        final photo = run.pending[id];
        if (photo == null) continue;
        if (photo.hostTransfer &&
            !run.closed &&
            !run.stopping &&
            !run.disconnected) {
          _requireOperations(run, [0x9117]);
          await _command(run, 0x9117, params: [photo.handle]);
        }
        await _link.acknowledge(sessionId, [id]);
        run.delivered.add(id);
        run.pending.remove(id);
        run.hostTransferHandles.remove(photo.handle);
        if (identical(run.canonHostMetadata[photo.handle], photo.info)) {
          run.canonHostMetadata.remove(photo.handle);
        }
      }
      if (run.ready &&
          run.pending.values.where((photo) => photo.existing).length <
              _maxExistingPending &&
          _hasReadyExistingWork(run)) {
        _emit(run, 'photosAvailable', 'Receiving more existing camera photos…');
      }
    }

    if (run.closed || run.stopping || run.disconnected) {
      // Exact-token release remains valid after Stop, but no camera command is
      // sent into a later session. Camera originals are not deleted.
      await _link.acknowledge(sessionId, imageIds);
      for (final id in imageIds) {
        run.pending.remove(id);
      }
      if (run.closed && run.pending.isEmpty) _runs.remove(sessionId);
    } else {
      await _serial(run, finish);
    }
  }

  @override
  Future<void> stop(String sessionId) {
    final run = _runs[sessionId];
    if (run == null) return _link.close(sessionId);
    final current = run.closing;
    if (current != null) return current;
    run.stopping = true;
    run.ready = false;
    run.timer?.cancel();
    final closing = _close(run);
    run.closing = closing;
    return closing;
  }

  Future<void> _close(_TetherRun run) async {
    var idle = false;
    try {
      await run.tail.timeout(stopGracePeriod);
      idle = true;
    } on TimeoutException {
      // Closing native USB aborts a stalled transaction. Never queue rollback
      // bytes into an in-flight PTP data stream.
    }
    PlatformException? releaseFailure;
    if (run.leicaSession && !idle && !run.disconnected) {
      releaseFailure = PlatformException(
        code: 'TETHER_RELEASE_INCOMPLETE',
        message:
            'Leica USB transaction did not finish before release. Unplug and check the camera controls.',
      );
    }
    if (run.olympusRestoreRequired && !idle && !run.disconnected) {
      releaseFailure = PlatformException(
        code: 'TETHER_RELEASE_INCOMPLETE',
        message:
            'The OM camera did not finish its USB command in time. '
            'Unplug USB and check its screen and physical controls.',
      );
    }
    if (idle &&
        (!run.disconnected || run.canReleaseAfterError) &&
        run.connection != null) {
      var rollbackStreamUsable = true;
      Future<void> bestEffort(int opcode, List<int> params) async {
        if (!rollbackStreamUsable) return;
        try {
          await _command(
            run,
            opcode,
            params: params,
            duringClose: true,
          ).timeout(const Duration(seconds: 2));
        } on TimeoutException {
          // Do not queue another mode command while this response is unresolved.
          rollbackStreamUsable = false;
        } catch (_) {}
      }

      if (run.olympusRestoreRequired) {
        try {
          final original = run.olympusOriginalControlMode!;
          await _command(
            run,
            0x1016,
            params: [0xd052],
            data: PtpTetherCodec.encodeValue(4, original),
            duringClose: true,
          ).timeout(const Duration(seconds: 2));
          if (!await _awaitOlympusControl(run, original, duringClose: true)) {
            throw const FormatException('OM connection mode was not restored');
          }
          run.olympusRestoreRequired = false;
        } catch (_) {
          rollbackStreamUsable = false;
          releaseFailure = PlatformException(
            code: 'TETHER_RELEASE_INCOMPLETE',
            message:
                'OM camera control restoration could not be confirmed. '
                'Unplug USB and check the camera screen and physical controls.',
          );
        }
      }
      if (run.leicaSession && rollbackStreamUsable) {
        try {
          await _command(
            run,
            0x9006,
            duringClose: true,
          ).timeout(const Duration(seconds: 2));
          run.leicaSession = false;
        } catch (_) {
          rollbackStreamUsable = false;
          releaseFailure = PlatformException(
            code: 'TETHER_RELEASE_INCOMPLETE',
            message:
                'Leica vendor-session release could not be confirmed. '
                'Unplug USB and check physical camera controls.',
          );
        }
      }
      if (run.canonRemote) {
        // Same display-restoration sequence used by the upstream EOS protocol.
        // Card recording is retained; never leave a body in host-only RAM mode.
        await bestEffort(0x9114, [0]);
        await bestEffort(0x9114, [1]);
      }
      if (run.canonEvents) await bestEffort(0x9115, [0]);
      if (run.nikonBodyMode) await bestEffort(0x90c2, [0]);
      // Sony Alpha SDIO phase 3 and Sony QX phase 3 are final OPEN phases,
      // not disconnect commands. Close the native PTP session; do not change
      // priority to Application or put recording back into a RAM-only destination.
    }
    if (releaseFailure != null) {
      _emit(run, 'error', releaseFailure.message!, code: releaseFailure.code);
    }
    try {
      await _link.close(run.id);
    } finally {
      run.closed = true;
      if (identical(_active, run)) _active = null;
      await run.subscription?.cancel();
      if (!run.events.isClosed) await run.events.close();
      _eventStreams.remove(run.id);
      // Keep completed native files addressable until their local-save ACK.
      run.pending.removeWhere((_, photo) => photo.staged == null);
      if (run.pending.isEmpty) _runs.remove(run.id);
    }
    if (releaseFailure != null) throw releaseFailure;
  }
}
