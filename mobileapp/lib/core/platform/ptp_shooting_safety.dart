import 'package:flutter/services.dart';

/// USB live receiving is observation-only. The photographer owns the
/// physical shutter; this app must never delete camera originals, initiate
/// a capture, or lock the camera's local controls.
///
/// Camera-specific *connection negotiation* opcodes are allowed, but the
/// following shutter/mode-locking and destructive commands are not.
/// This guard is mirrored at the iOS and Android PTP MethodChannel endpoints.
class PtpShootingSafety {
  const PtpShootingSafety._();

  static const Set<int> forbiddenCommands = <int>{
    0x100b, // Standard PTP DeleteObject
    0x100e, // InitiateCapture
    0x100f, // FormatStore
    0x1010, // ResetDevice
    0x100c, 0x100d, // SendObjectInfo / SendObject
    0x1011, 0x1012, 0x1013, // SelfTest / protection / PowerDown
    0x1017, 0x1018, // ResetDevicePropValue / TerminateOpenCapture
    0x1019, 0x101a, 0x101c, // Move / Copy / InitiateOpenCapture
    0x1016, // Standard property writes (including shooting settings)
  };

  /// Vendor opcode numbers overlap across manufacturers. Keep these lists
  /// separate: Nikon 0x9207 is InitiateCaptureRecInMedia while Sony 0x9207
  /// is ControlDevice; Canon 0x9110 is SetDevicePropValueEx while Panasonic
  /// 0x9110 is Get_Object infos. Sony 0x9206 is a read-only descriptor query,
  /// while Nikon 0x9206 is AFDriveCancel; Sony 0x9206 stays default-denied
  /// because AirPix does not need it. 0x9402 is also reused (Canon DV XML
  /// overwrite, Nikon spot-WB, Panasonic GetProperty, Olympus date/time,
  /// Sigma GIMBAL close). Source: libgphoto2/camlibs/ptp2/ptp.h plus Sigma fp
  /// bridge notes.
  ///
  /// Keys below are USB VID values from the native USB device descriptor.
  /// They are NOT PTP DeviceInfo VendorExtensionID values (e.g. Canon 0x0B,
  /// Nikon 0x0A). The native guards use the same USB VID namespace.
  static const Map<int, Set<int>> vendorForbiddenCommands = {
    0x04a9: {
      // Legacy Canon PTP controls: UI lock, release control, viewfinder,
      // AE/AF/AWB, focus, custom settings, upload and USB-protocol changes.
      0x9002, 0x9003, 0x9004, 0x9005, 0x9008, 0x9009, 0x900a,
      0x900b, 0x900c, 0x900d, 0x9011, 0x9014, 0x9015, 0x9017,
      0x9019, 0x901a, 0x901c, 0x901f, 0x9022, 0x9023, 0x9024,
      0x9025, 0x9026, 0x9032, 0x9034,
      // EOS commands: writes, release, UI lock, firmware, bulb, modes,
      // lens/focus, viewfinder, image metadata and inner-camera operations.
      0x910b, 0x910c, 0x910e, 0x910f, 0x9110, 0x9118, 0x9119,
      0x911b, 0x911c, 0x911d, 0x911e, 0x911f, 0x9120, 0x9121,
      0x9122, 0x9124, 0x9125, 0x9126, 0x9128, 0x9129, 0x912a,
      0x912b, 0x9130, 0x9131, 0x9133, 0x9134, 0x9137, 0x9138,
      0x9139, 0x913a, 0x913b, 0x913c, 0x913d, 0x913e, 0x9140,
      0x9141, 0x9142, 0x9143, 0x9144, 0x9146, 0x9148, 0x914b,
      0x914c, 0x914d, 0x9150, 0x9151, 0x9152, 0x9154, 0x9155,
      0x9156, 0x9157, 0x9158, 0x9201, 0x9202, 0x9402,
    },
    0x04b0: {
      0x9007, 0x9008, 0x9009, 0x9010, // profile upload/delete/advanced transfer
      0x90c0, 0x90c1, 0x90c3, 0x90c6, 0x90c9, 0x90cb, 0x90cd, 0x90ce,
      0x9201, 0x9202, // StartLiveView / EndLiveView
      0x9204, 0x9205, 0x9206, 0x9207, // MF / AF / capture
      0x920a, 0x920b, 0x920c, // movie start/end / terminate capture
      0x9402, 0x9403, 0x9404, 0x9405, 0x9406, 0x940c,
      0x9417, 0x941a, 0x941b, 0x941d, 0x941e, 0x941f, 0x9420, 0x9422,
      0x9424, 0x9425, 0x9426, 0x9433, 0x9435, 0x9436,
    },
    0x054c: {
      0x9205, // Sony SetExtDevicePropValue
      0x9207, // Sony ControlDevice (remote shutter / camera buttons)
      0x9212, // SetContentsTransferMode
      0x96f2, 0x96f5, 0x96f8, 0x96fa, // QX profile/update/control writes
    },
    0x04cb: {
      // Fuji remote exposure, focus, movie, upload, AF tracking and firmware.
      0x9020, 0x9021, 0x9026, 0x9027, 0x9028,
      0x902c, 0x902d, 0x902e, 0x9030, 0x9040, 0x9041, 0x9042, 0x90fe,
    },
    0x04da: {
      // Panasonic LUMIX: property/capture-target writes, shutter, AF/AE,
      // setup/format/firmware, movie, power, GPS, live-view and manual focus.
      // GetCaptureTarget (0x940A) remains allowed only with the exact
      // existing read-only parameter used by AirPix.
      0x9403, 0x9404, 0x9405, 0x9406, 0x940b, 0x940c, 0x940d,
      0x9410, 0x9411, 0x9412, 0x9415, 0x9416, 0x9704,
    },
    0x07b4: {
      // Olympus E-series and OM-D capture, sensor cleaning, settings,
      // camera-control mode, focus/zoom, movie, WB and PC-pairing changes.
      0x9101, 0x9103, 0x9106, 0x9107, 0x9108, 0x910b, 0x910c,
      0x9481, 0x9483, 0x9487, 0x9488, 0x948c, 0x948d, 0x94a1,
      0x94ba, 0x94bf, 0x94c1, 0x94c3, 0x9402, 0x9501,
    },
    0x33a2: {
      0x9101,
      0x9103,
      0x9106,
      0x9107,
      0x9108,
      0x910b,
      0x910c,
      0x9481,
      0x9483,
      0x9487,
      0x9488,
      0x948c,
      0x948d,
      0x94a1,
      0x94ba,
      0x94bf,
      0x94c1,
      0x94c3,
      0x9402,
      0x9501,
    },
    0x1a98: {
      // Leica: preserve only AirPix's exact reversible 9005/9006 session.
      // All camera settings, shutter, AF, lens, live-view, firmware and
      // debug-object writes are forbidden.
      0x9001, 0x9004, 0x900a, 0x900b, 0x900d, 0x900f,
      0x9016, 0x9019, 0x901a, 0x901b,
      0x901c, 0x901d, 0x901e, 0x9021, 0x9022, 0x9024, 0x9030,
      0x9031, 0x9036, 0x9100, 0x9101, 0x9102, 0x9103, 0x9104,
      0x910a, 0x910b, 0x910c, 0x910d, 0x9110, 0x9112, 0x9113,
      0x9114, 0x9115,
    },
    0x1003: {
      // Sigma fp: settings, clock, snap, image DB, focus/movie groups.
      0x9016, 0x9017, 0x9018, 0x9019, 0x901b, 0x901c, 0x901d,
      0x9024, 0x9028, 0x902a, 0x902f, 0x9032, 0x9034, 0x9035,
      0x9038,
      // Sigma GIMBAL session: locks body controls and can trigger capture,
      // autofocus, focus movement, movie recording and parameter changes.
      0x9401, 0x9402, 0x9404, 0x9411, 0x9412, 0x9413, 0x9414,
      0x9421, 0x9422, 0x9423, 0x9424, 0x9431, 0x9433,
    },
  };

  static bool isForbidden(int opcode) => forbiddenCommands.contains(opcode);

  static bool isForbiddenForVendor(int opcode, int vendorId) =>
      isForbidden(opcode) ||
      (vendorForbiddenCommands[vendorId]?.contains(opcode) ?? false);

  static const _readOperations = <int>{
    0x1001,
    0x1004,
    0x1005,
    0x1007,
    0x1008,
    0x1009,
    0x100a,
    0x1014,
    0x1015,
    0x101b,
  };

  static bool isAllowed(
    int opcode, {
    int vendorId = 0,
    List<int> params = const [],
    Uint8List? data,
  }) {
    final olympus = vendorId == 0x07b4 || vendorId == 0x33a2;
    // Release PC ownership back to the physical Sony body. The inverse value,
    // recording destinations and all other property writes stay blocked.
    if (vendorId == 0x054c && opcode == 0x9205) {
      return (params.length == 1 || (params.length == 2 && params[1] == 1)) &&
          params.first == 0xd25a &&
          data != null &&
          data.length == 1 &&
          data[0] == 0;
    }
    // Fujifilm D207=1 returns control to the physical shutter; D207=2
    // (PC priority) and every other property write remain forbidden.
    if (vendorId == 0x04cb && opcode == 0x1016) {
      return params.length == 1 &&
          params.single == 0xd207 &&
          data != null &&
          data.length == 2 &&
          data[0] == 1 &&
          data[1] == 0;
    }
    // The other writable exception is the reversible OM connection handshake.
    if (olympus && opcode == 0x1016) {
      return params.length == 1 &&
          params.single == 0xd052 &&
          data != null &&
          data.length == 2 &&
          (data[0] == 1 || data[0] == 2) &&
          data[1] == 0;
    }
    if (isForbiddenForVendor(opcode, vendorId) ||
        (data != null && data.isNotEmpty)) {
      return false;
    }
    if (_readOperations.contains(opcode)) return true;
    // Default-deny vendor operations, including unknown USB identities.
    // A command number can mean a read on one brand and a mode change on another.
    bool exact(List<int> expected) {
      if (params.length != expected.length) return false;
      for (var i = 0; i < params.length; i++) {
        if (params[i] != expected[i]) return false;
      }
      return true;
    }

    switch (vendorId) {
      case 0x04a9: // Canon EOS: connection, events and transfer acknowledgement.
        return switch (opcode) {
          0x9114 || 0x9115 => exact([0]) || exact([1]),
          0x9116 => params.isEmpty,
          0x9127 => exact([0xd11c]),
          0x9117 =>
            params.length == 1 &&
                params.single > 0 &&
                params.single < 0xffffffff,
          0x9107 =>
            true, // Partial file read; native download validates ranges.
          _ => false,
        };
      case 0x04b0: // Nikon: body priority only, never host control.
        return (opcode == 0x90c2 && exact([0])) ||
            (const {0x90c7, 0x941c}.contains(opcode) && params.isEmpty);
      case 0x054c: // Sony Alpha SDIO and the separate passive QX handshake.
        return (opcode == 0x9201 &&
                (exact([1, 0, 0]) || exact([2, 0, 0]) || exact([3, 0, 0]))) ||
            (opcode == 0x9202 && (exact([0x12c, 1]) || exact([0xc8]))) ||
            (opcode == 0x9209 &&
                (params.isEmpty || exact([0]) || exact([1]))) ||
            (opcode == 0x96fe &&
                (exact([1, 0xda01, 0xda01]) ||
                    exact([2, 0xda01, 0xda01]) ||
                    exact([3, 0xda01, 0xda01]))) ||
            (opcode == 0x96fd && exact([0xc8])) ||
            (opcode == 0x96f6 && params.isEmpty);
      case 0x04da:
        return opcode == 0x940a && exact([0x08000090]);
      case 0x1a98:
        return (opcode == 0x9005 && exact([0])) ||
            (opcode == 0x9006 && params.isEmpty);
      default:
        return false;
    }
  }

  static void requirePassive(
    int opcode, {
    int vendorId = 0,
    List<int> params = const [],
    Uint8List? data,
  }) {
    if (isAllowed(opcode, vendorId: vendorId, params: params, data: data)) {
      return;
    }
    throw PlatformException(
      code: 'PTP_SHOOTING_COMMAND_BLOCKED',
      message:
          'This command is not approved for receiving photos from this '
          'camera. Receiving stops; AirPix will not switch USB modes.',
      details: <String, Object>{'opcode': opcode},
    );
  }
}
