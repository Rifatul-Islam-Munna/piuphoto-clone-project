import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobileapp/core/platform/ptp_shooting_safety.dart';

void main() {
  test(
    'Pentax, Ricoh, Hasselblad and Phase One use read-only standard PTP',
    () {
      for (final vendor in [0x0a17, 0x25fb, 0x05ca, 0x2756, 0x22db]) {
        for (final opcode in [0x1001, 0x1004, 0x1007, 0x1008, 0x1009, 0x101b]) {
          expect(PtpShootingSafety.isAllowed(opcode, vendorId: vendor), isTrue);
        }
        for (final opcode in [
          0x100b,
          0x100e,
          0x1016,
          0x9005,
          0x9006,
          0x901b,
          0x9035,
          0x940a,
        ]) {
          expect(
            PtpShootingSafety.isAllowed(opcode, vendorId: vendor),
            isFalse,
          );
        }
      }
    },
  );

  test(
    'Only Leica may open and close exact vendor sessions; Sigma takeover is blocked',
    () {
      for (final vendor in [
        0,
        0x04a9,
        0x04b0,
        0x054c,
        0x04cb,
        0x04da,
        0x07b4,
        0x33a2,
        0x1a98,
        0x1003,
      ]) {
        expect(
          PtpShootingSafety.isAllowed(0x9005, vendorId: vendor, params: [0]),
          vendor == 0x1a98,
        );
        expect(
          PtpShootingSafety.isAllowed(0x9006, vendorId: vendor),
          vendor == 0x1a98,
        );
        expect(
          PtpShootingSafety.isAllowed(0x9005, vendorId: vendor, params: [1]),
          isFalse,
        );
        expect(
          PtpShootingSafety.isAllowed(0x9006, vendorId: vendor, params: [0]),
          isFalse,
        );
      }
      for (final opcode in [0x9035, 0x901b, 0x901c, 0x901d, 0x903a, 0x100b]) {
        expect(PtpShootingSafety.isAllowed(opcode, vendorId: 0x1003), isFalse);
      }
      expect(
        PtpShootingSafety.isAllowed(0x9004, vendorId: 0x1a98, params: [1]),
        isFalse,
      );
    },
  );
  test('Fujifilm may only restore body priority, not take PC control', () {
    for (final vendor in [0, 0x04a9, 0x04b0, 0x054c, 0x04cb]) {
      for (final params in [
        [0xd207],
        [0xd208],
        [0xd207, 1],
      ]) {
        for (final bytes in [
          [1, 0],
          [2, 0],
          [1],
          [0, 0],
        ]) {
          expect(
            PtpShootingSafety.isAllowed(
              0x1016,
              vendorId: vendor,
              params: params,
              data: Uint8List.fromList(bytes),
            ),
            vendor == 0x04cb &&
                params.length == 1 &&
                params.single == 0xd207 &&
                bytes.length == 2 &&
                bytes[0] == 1 &&
                bytes[1] == 0,
          );
        }
      }
      expect(
        PtpShootingSafety.isAllowed(
          0x100b,
          vendorId: vendor,
          params: [0x10000001, 0],
        ),
        isFalse,
      );
    }
  });
  test(
    'Sony property exception only returns priority to the physical camera',
    () {
      for (final params in [
        [0xd25a],
        [0xd25a, 1],
      ]) {
        expect(
          PtpShootingSafety.isAllowed(
            0x9205,
            vendorId: 0x054c,
            params: params,
            data: Uint8List.fromList([0]),
          ),
          isTrue,
        );
        for (final bytes in [
          <int>[],
          [1],
          [2],
          [0, 0],
        ]) {
          expect(
            PtpShootingSafety.isAllowed(
              0x9205,
              vendorId: 0x054c,
              params: params,
              data: Uint8List.fromList(bytes),
            ),
            isFalse,
          );
        }
        for (final vendor in [0, 0x04a9, 0x04b0, 0x04cb]) {
          expect(
            PtpShootingSafety.isAllowed(
              0x9205,
              vendorId: vendor,
              params: params,
              data: Uint8List.fromList([0]),
            ),
            isFalse,
          );
        }
      }
      for (final params in [
        <int>[],
        [0xd222],
        [0xd25a, 0],
        [0xd25a, 2],
        [0xd25a, 1, 0],
      ]) {
        expect(
          PtpShootingSafety.isAllowed(
            0x9205,
            vendorId: 0x054c,
            params: params,
            data: Uint8List.fromList([0]),
          ),
          isFalse,
        );
      }
    },
  );
  test(
    'vendor commands require the matching USB identity and safe parameters',
    () {
      final approved = <(int, int, List<int>)>[
        (0x4a9, 0x9114, <int>[0x0]),
        (0x4a9, 0x9114, <int>[0x1]),
        (0x4a9, 0x9115, <int>[0x0]),
        (0x4a9, 0x9115, <int>[0x1]),
        (0x4a9, 0x9116, <int>[]),
        (0x4a9, 0x9127, <int>[0xd11c]),
        (0x4a9, 0x9117, <int>[0x2a]),
        (0x4a9, 0x9107, <int>[]),
        (0x4b0, 0x90c2, <int>[0x0]),
        (0x4b0, 0x90c7, <int>[]),
        (0x4b0, 0x941c, <int>[]),
        (0x54c, 0x9201, <int>[0x1, 0x0, 0x0]),
        (0x54c, 0x9201, <int>[0x2, 0x0, 0x0]),
        (0x54c, 0x9201, <int>[0x3, 0x0, 0x0]),
        (0x54c, 0x9202, <int>[0x12c, 0x1]),
        (0x54c, 0x9202, <int>[0xc8]),
        (0x54c, 0x9209, <int>[]),
        (0x54c, 0x9209, <int>[0]),
        (0x54c, 0x9209, <int>[1]),
        (0x54c, 0x96fe, <int>[1, 0xda01, 0xda01]),
        (0x54c, 0x96fe, <int>[2, 0xda01, 0xda01]),
        (0x54c, 0x96fe, <int>[3, 0xda01, 0xda01]),
        (0x54c, 0x96fd, <int>[0xc8]),
        (0x54c, 0x96f6, <int>[]),
        (0x4da, 0x940a, <int>[0x8000090]),
      ];
      for (final (vendor, opcode, params) in approved) {
        expect(
          PtpShootingSafety.isAllowed(opcode, vendorId: vendor, params: params),
          isTrue,
        );
        for (final other in [
          0,
          0x1234,
          0x04a9,
          0x04b0,
          0x054c,
          0x04cb,
          0x04da,
          0x33a2,
          0x0a17,
        ]) {
          if (other == vendor) continue;
          expect(
            PtpShootingSafety.isAllowed(
              opcode,
              vendorId: other,
              params: params,
            ),
            isFalse,
            reason: 'Vendor command must not cross protocols',
          );
        }
      }
      for (final (vendor, opcode, params) in <(int, int, List<int>)>[
        (0x4a9, 0x9114, <int>[]),
        (0x4a9, 0x9114, <int>[0x2]),
        (0x4a9, 0x9115, <int>[0x2]),
        (0x4a9, 0x9117, <int>[0x0]),
        (0x4a9, 0x9127, <int>[0xd1b0]),
        (0x4b0, 0x90c2, <int>[0x1]),
        (0x4b0, 0x90c2, <int>[]),
        (0x54c, 0x9201, <int>[0x1, 0x1, 0x0]),
        (0x54c, 0x9201, <int>[0x4, 0x0, 0x0]),
        (0x54c, 0x9202, <int>[]),
        (0x54c, 0x9209, <int>[0x2]),
        (0x54c, 0x96fe, <int>[0, 0xda01, 0xda01]),
        (0x54c, 0x96fe, <int>[4, 0xda01, 0xda01]),
        (0x54c, 0x96fe, <int>[1, 0, 0]),
        (0x54c, 0x96fd, <int>[]),
        (0x54c, 0x96fd, <int>[0x12c]),
        (0x54c, 0x96f6, <int>[1]),
      ]) {
        expect(
          PtpShootingSafety.isAllowed(opcode, vendorId: vendor, params: params),
          isFalse,
        );
      }
    },
  );

  test('unreviewed commands and data writes are denied for every camera', () {
    for (final vendor in [
      0,
      0x1234,
      0x04a9,
      0x04b0,
      0x054c,
      0x04cb,
      0x04da,
      0x33a2,
      0x0a17,
    ]) {
      for (final opcode in [
        0x1002,
        0x1003,
        0x90c0,
        0x90c1,
        0x920a,
        0x920b,
        0x9152,
        0x9999,
      ]) {
        expect(PtpShootingSafety.isAllowed(opcode, vendorId: vendor), isFalse);
      }
      expect(
        PtpShootingSafety.isAllowed(
          0x1009,
          vendorId: vendor,
          data: Uint8List.fromList([1]),
        ),
        isFalse,
      );
    }
  });

  test(
    'new vendor receivers allow only reads and a precisely scoped OM handshake',
    () {
      for (final vendor in [0x04da, 0x07b4, 0x33a2, 0x0a17, 0x25fb]) {
        for (final opcode in [
          0x9403,
          0x9404,
          0x940b,
          0x9412,
          0x9704,
          0x9107,
          0x910b,
          0x9481,
          0x9489,
          0x948c,
          0x94be,
        ]) {
          expect(
            PtpShootingSafety.isAllowed(opcode, vendorId: vendor),
            isFalse,
          );
        }
        expect(PtpShootingSafety.isAllowed(0x1009, vendorId: vendor), isTrue);
        expect(PtpShootingSafety.isAllowed(0x101b, vendorId: vendor), isTrue);
      }
      expect(
        PtpShootingSafety.isAllowed(
          0x940a,
          vendorId: 0x04da,
          params: [0x08000090],
        ),
        isTrue,
      );
      expect(PtpShootingSafety.isAllowed(0x940a, vendorId: 0x04da), isFalse);
      for (final vendor in [0x07b4, 0x33a2]) {
        for (final value in [1, 2]) {
          expect(
            PtpShootingSafety.isAllowed(
              0x1016,
              vendorId: vendor,
              params: [0xd052],
              data: Uint8List.fromList([value, 0]),
            ),
            isTrue,
          );
        }
        for (final bytes in [
          <int>[],
          [0, 0],
          [3, 0],
          [1],
          [1, 1],
          [1, 0, 0],
        ]) {
          expect(
            PtpShootingSafety.isAllowed(
              0x1016,
              vendorId: vendor,
              params: [0xd052],
              data: Uint8List.fromList(bytes),
            ),
            isFalse,
          );
        }
        expect(
          PtpShootingSafety.isAllowed(
            0x1016,
            vendorId: vendor,
            params: [0xd0dc],
            data: Uint8List.fromList([2, 0]),
          ),
          isFalse,
        );
      }
      expect(
        PtpShootingSafety.isAllowed(
          0x1016,
          vendorId: 0x04da,
          params: [0xd052],
          data: Uint8List.fromList([1, 0]),
        ),
        isFalse,
      );
    },
  );

  test(
    'vendor safety deny lists are scoped to Canon, Nikon, Sony and Fujifilm',
    () {
      const blocked = <int, List<int>>{
        0x04a9: [
          0x910b,
          0x910c,
          0x910e,
          0x910f,
          0x9110,
          0x9118,
          0x9119,
          0x911b,
          0x911c,
          0x911d,
          0x911e,
          0x911f,
          0x9121,
          0x9122,
          0x9124,
          0x9125,
          0x9126,
          0x9128,
          0x9129,
          0x9130,
          0x9131,
          0x9133,
          0x9134,
          0x9137,
          0x9151,
          0x9201,
          0x9202,
        ],
        0x04b0: [
          0x9007,
          0x9008,
          0x9009,
          0x9010,
          0x90c0,
          0x90c1,
          0x90c3,
          0x90c6,
          0x90c9,
          0x90cb,
          0x90cd,
          0x90ce,
          0x9201,
          0x9202,
          0x9204,
          0x9205,
          0x9206,
          0x9207,
          0x920a,
          0x920b,
          0x920c,
          0x9402,
          0x9403,
          0x9404,
          0x9405,
          0x9406,
          0x940c,
          0x9417,
          0x941a,
          0x941b,
          0x941d,
          0x941e,
          0x941f,
          0x9420,
          0x9422,
          0x9424,
          0x9425,
          0x9426,
          0x9433,
          0x9435,
          0x9436,
        ],
        0x054c: [0x9205, 0x9207, 0x9212, 0x96f2, 0x96f5, 0x96f8, 0x96fa],
        0x04cb: [
          0x9020,
          0x9021,
          0x9026,
          0x9027,
          0x902c,
          0x902d,
          0x902e,
          0x9030,
          0x9040,
          0x9041,
          0x9042,
        ],
        0x1003: [
          0x9016,
          0x9017,
          0x9018,
          0x9019,
          0x901b,
          0x901c,
          0x901d,
          0x9024,
          0x9028,
          0x902a,
          0x9032,
          0x9034,
        ],
      };
      for (final entry in blocked.entries) {
        for (final opcode in entry.value) {
          expect(
            PtpShootingSafety.isForbiddenForVendor(opcode, entry.key),
            isTrue,
            reason:
                'VID 0x${entry.key.toRadixString(16)} opcode 0x${opcode.toRadixString(16)}',
          );
          expect(
            PtpShootingSafety.isAllowed(opcode, vendorId: entry.key),
            isFalse,
          );
        }
      }

      // Reused opcode numbers must not leak between vendor policies.
      expect(PtpShootingSafety.isForbiddenForVendor(0x9206, 0x04b0), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9206, 0x054c), isFalse);
      expect(PtpShootingSafety.isAllowed(0x9206, vendorId: 0x054c), isFalse);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9110, 0x04a9), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9110, 0x04da), isFalse);

      // Keep only the exact connection-negotiation exceptions used by AirPix.
      expect(
        PtpShootingSafety.isAllowed(0x90c2, vendorId: 0x04b0, params: [0]),
        isTrue,
      );
      expect(
        PtpShootingSafety.isAllowed(0x90c2, vendorId: 0x04b0, params: [1]),
        isFalse,
      );
      expect(
        PtpShootingSafety.isAllowed(
          0x9201,
          vendorId: 0x054c,
          params: [1, 0, 0],
        ),
        isTrue,
      );
      expect(PtpShootingSafety.isAllowed(0x9201, vendorId: 0x04b0), isFalse);
      expect(
        PtpShootingSafety.isAllowed(0x9202, vendorId: 0x054c, params: [0xc8]),
        isTrue,
      );
      expect(PtpShootingSafety.isAllowed(0x9202, vendorId: 0x04b0), isFalse);
      expect(
        PtpShootingSafety.isAllowed(
          0x1016,
          vendorId: 0x04cb,
          params: [0xd207],
          data: Uint8List.fromList([1, 0]),
        ),
        isTrue,
      );
      expect(
        PtpShootingSafety.isAllowed(
          0x1016,
          vendorId: 0x04cb,
          params: [0xd208],
          data: Uint8List.fromList([1, 0]),
        ),
        isFalse,
      );
    },
  );

  test(
    'libgphoto2 audit closes remaining Canon, Olympus, Leica and Sigma gaps',
    () {
      const additions = <int, List<int>>{
        0x04a9: [
          0x9002,
          0x9003,
          0x9004,
          0x9005,
          0x9008,
          0x9009,
          0x900a,
          0x900b,
          0x900c,
          0x900d,
          0x9011,
          0x9014,
          0x9015,
          0x9017,
          0x9019,
          0x901a,
          0x901c,
          0x901f,
          0x9022,
          0x9023,
          0x9024,
          0x9025,
          0x9026,
          0x9032,
          0x9034,
          0x9120,
          0x912a,
          0x912b,
          0x9138,
          0x9139,
          0x913a,
          0x913b,
          0x913c,
          0x913d,
          0x913e,
          0x9140,
          0x9141,
          0x9142,
          0x9143,
          0x9144,
          0x9146,
          0x9148,
          0x914b,
          0x914c,
          0x914d,
          0x9150,
          0x9152,
          0x9154,
          0x9155,
          0x9156,
          0x9157,
          0x9158,
          0x9402,
        ],
        0x04cb: [0x9028, 0x90fe],
        0x04da: [
          0x9403,
          0x9404,
          0x9405,
          0x9406,
          0x940b,
          0x940c,
          0x940d,
          0x9410,
          0x9411,
          0x9412,
          0x9415,
          0x9416,
          0x9704,
        ],
        0x07b4: [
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
        ],
        0x33a2: [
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
        ],
        0x1a98: [
          0x9001,
          0x9004,
          0x900a,
          0x900b,
          0x900d,
          0x900f,
          0x9016,
          0x9019,
          0x901a,
          0x901b,
          0x901c,
          0x901d,
          0x901e,
          0x9021,
          0x9022,
          0x9024,
          0x9030,
          0x9031,
          0x9036,
          0x9100,
          0x9101,
          0x9102,
          0x9103,
          0x9104,
          0x910a,
          0x910b,
          0x910c,
          0x910d,
          0x9110,
          0x9112,
          0x9113,
          0x9114,
          0x9115,
        ],
        0x1003: [
          0x902f,
          0x9035,
          0x9038,
          0x9401,
          0x9402,
          0x9404,
          0x9411,
          0x9412,
          0x9413,
          0x9414,
          0x9421,
          0x9422,
          0x9423,
          0x9424,
          0x9431,
          0x9433,
        ],
      };
      for (final entry in additions.entries) {
        for (final opcode in entry.value) {
          expect(
            PtpShootingSafety.isForbiddenForVendor(opcode, entry.key),
            isTrue,
            reason:
                'VID 0x${entry.key.toRadixString(16)} opcode 0x${opcode.toRadixString(16)}',
          );
          expect(
            PtpShootingSafety.isAllowed(opcode, vendorId: entry.key),
            isFalse,
          );
        }
      }

      // The same numeric opcode has different meanings in different camlibs.
      expect(PtpShootingSafety.isForbiddenForVendor(0x9402, 0x04a9), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9402, 0x04b0), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9402, 0x07b4), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9402, 0x1003), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9402, 0x04da), isFalse);
      expect(PtpShootingSafety.isAllowed(0x9402, vendorId: 0x04da), isFalse);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9005, 0x04a9), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9005, 0x1a98), isFalse);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9035, 0x1003), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9035, 0x04a9), isFalse);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9101, 0x07b4), isTrue);
      expect(PtpShootingSafety.isForbiddenForVendor(0x9101, 0x04a9), isFalse);

      // Keep only the exact non-shooting setup / restore commands.
      expect(
        PtpShootingSafety.isAllowed(0x9005, vendorId: 0x1a98, params: [0]),
        isTrue,
      );
      expect(PtpShootingSafety.isAllowed(0x9006, vendorId: 0x1a98), isTrue);
      expect(
        PtpShootingSafety.isAllowed(
          0x1016,
          vendorId: 0x07b4,
          params: [0xd052],
          data: Uint8List.fromList([1, 0]),
        ),
        isTrue,
      );
      expect(
        PtpShootingSafety.isAllowed(
          0x1016,
          vendorId: 0x33a2,
          params: [0xd052],
          data: Uint8List.fromList([2, 0]),
        ),
        isTrue,
      );
      expect(
        PtpShootingSafety.isAllowed(
          0x940a,
          vendorId: 0x04da,
          params: [0x08000090],
        ),
        isTrue,
      );

      // No unverified proprietary commands are inherited by the remaining
      // generic-only families.
      for (final vendor in [0x0a17, 0x05ca, 0x25fb, 0x2756, 0x22db, 0xffff]) {
        expect(PtpShootingSafety.isAllowed(0x9035, vendorId: vendor), isFalse);
      }
      expect(PtpShootingSafety.isAllowed(0x9035, vendorId: 0x1003), isFalse);
    },
  );

  test('live USB blocks standard destructive commands for every brand', () {
    expect(
      PtpShootingSafety.forbiddenCommands,
      containsAll([0x100b, 0x100e, 0x100f, 0x1010, 0x1016]),
    );
    for (final opcode in PtpShootingSafety.forbiddenCommands) {
      expect(PtpShootingSafety.isForbidden(opcode), isTrue);
      expect(
        () => PtpShootingSafety.requirePassive(opcode),
        throwsA(
          isA<PlatformException>()
              .having(
                (error) => error.code,
                'code',
                'PTP_SHOOTING_COMMAND_BLOCKED',
              )
              .having(
                (error) => error.details,
                'details',
                containsPair('opcode', opcode),
              ),
        ),
      );
    }
  });

  test(
    'live USB still allows standard metadata/photo reads and vendor setup',
    () {
      for (final opcode in <int>[
        0x1001, // GetDeviceInfo
        0x1004, // GetStorageIDs
        0x1007, // GetObjectHandles
        0x1008, // GetObjectInfo
        0x1009, // GetObject (native streamed download)
        0x101b, // GetPartialObject
        0x1015, // GetDevicePropValue
      ]) {
        expect(PtpShootingSafety.isForbidden(opcode), isFalse);
        expect(() => PtpShootingSafety.requirePassive(opcode), returnsNormally);
      }
    },
  );
}
