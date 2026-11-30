import 'package:mobileapp/core/platform/ptp_tether_codec.dart';

/// Sony Alpha SDIO and Sony QX PTP protocol identifiers.
/// The QX adapter only negotiates its connection and reads card/property data;
/// capture, delete and camera-control writes remain blocked by both allowlists.
abstract final class SonyCameraProtocol {
  static const queueProperty = 0xd215;
  static const destinationProperty = 0xd222;
  static const priorityProperty = 0xd25a;
  static const cameraAndHostDestination = 17;
  static const cameraPriority = 0;
  static const pcPriority = 1;
  static const ramHandle = 0xffffc001;
  static const connect = 0x9201;
  static const extensionInfo = 0x9202;
  static const readProperties = 0x9209;
  static const writeProperty = 0x9205;

  // Sony QX (lens-style QX10/QX100) uses a separate protocol from Alpha SDIO.
  // The connect phases are required for its standard PTP card interface.
  static const qxConnect = 0x96fe;
  static const qxGetVendorCodes = 0x96fd;
  static const qxGetAllDeviceProperties = 0x96f6;
  static const qxProtocolVersion = 0xc8;
  static const qxDeviceId = 0xda01;

  static const capabilityQueries = <List<int>>[
    [0x12c, 1],
    [0xc8],
  ];
  static const requiredProperties = [
    queueProperty,
    destinationProperty,
    priorityProperty,
  ];

  static bool supportsVersion(int version) =>
      const {2, 3, 0xc8, 0x12c}.contains(version);
  static bool isV3(int version) => version == 3 || version == 0x12c;
  static bool hasRequiredProperties(Map<int, PtpProperty> properties) =>
      requiredProperties.every((code) => properties[code]?.intValue != null);
  static bool isQueueIdle(int count) => count == 0 || count == 0x8000;
  static bool isQueueReady(int count) => count > 0x8000;
}
