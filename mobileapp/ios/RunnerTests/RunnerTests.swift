import Flutter
import ImageCaptureCore
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  func testUSBWakeOwnershipRestoresOnceAndIgnoresAnOlderStop() {
    var changes: [String] = []
    let lease = PtpTetherWakeLease { id, enabled in changes.append("\(id):\(enabled)") }
    lease.hold(sessionID: "old")
    lease.hold(sessionID: "old")
    lease.release(sessionID: "old")
    lease.release(sessionID: "old")
    lease.hold(sessionID: "new")
    lease.release(sessionID: "old")
    XCTAssertEqual(changes, ["old:true", "old:false", "new:true"])
    lease.release(sessionID: "new")
    XCTAssertEqual(changes.last, "new:false")
  }

  func testPTPEventsAreScheduledAndPreserveEmptyPackets() {
    var scheduled: [DispatchWorkItem] = []
    var received: [Data] = []
    let events = PtpTetherEventForwarder(schedule: { scheduled.append($0) })
    let handler = events.handler(sessionID: "session") { received.append($0) }
    handler(Data())
    XCTAssertTrue(received.isEmpty)
    scheduled[0].perform()
    XCTAssertEqual(received, [Data()])
  }

  func testPTPCallbackFromBackgroundQueueArrivesOnMainQueue() {
    let delivered = expectation(description: "PTP event forwarded on main queue")
    let events = PtpTetherEventForwarder()
    let handler = events.handler(sessionID: "session") { data in
      XCTAssertTrue(Thread.isMainThread)
      XCTAssertEqual(data, Data([1, 2, 3]))
      delivered.fulfill()
    }
    DispatchQueue.global().async { handler(Data([1, 2, 3])) }
    wait(for: [delivered], timeout: 3)
    withExtendedLifetime(events) {}
  }

  func testLatePTPEventsCannotEnterReopenedSessionWithSameID() {
    var scheduled: [DispatchWorkItem] = []
    var received: [Data] = []
    let events = PtpTetherEventForwarder(schedule: { scheduled.append($0) })
    let old = events.handler(sessionID: "reused") { received.append($0) }
    old(Data([1]))
    events.close(sessionID: "reused")
    let current = events.handler(sessionID: "reused") { received.append($0) }
    old(Data([2]))
    current(Data([3]))
    scheduled.forEach { $0.perform() }
    XCTAssertEqual(received, [Data([3])])
  }

  func testOldPTPCloseDoesNotInvalidateNewOwner() {
    var scheduled: [DispatchWorkItem] = []
    var received: [Data] = []
    let events = PtpTetherEventForwarder(schedule: { scheduled.append($0) })
    _ = events.handler(sessionID: "old") { _ in XCTFail("Old owner must not receive") }
    let current = events.handler(sessionID: "new") { received.append($0) }
    events.close(sessionID: "old")
    current(Data([7]))
    scheduled.forEach { $0.perform() }
    XCTAssertEqual(received, [Data([7])])
  }

  func testBackgroundStartIsRejectedBeforeUSBDiscoveryOrWakeAcquisition() {
    let verify = {
      var wakes: [String] = []
      let receiver = SimpleUsbCameraReceiver(canStartSession: { false },
        setSessionAwake: { id, _ in wakes.append(id) })
      var error: FlutterError?
      receiver.start(arguments: ["sessionId": "background"], tether: true) { error = $0 as? FlutterError }
      XCTAssertEqual(error?.code, "CAMERA_APP_BACKGROUNDED")
      XCTAssertFalse(receiver.hasSession)
      XCTAssertTrue(wakes.isEmpty)
    }
    if Thread.isMainThread { verify() }
    else { DispatchQueue.main.sync(execute: verify) }
  }

  func testFujiOnlyRestoresBodyPriority() {
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04CB,
        parameters: [0xD207], outgoing: Data([1, 0])))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04CB,
        parameters: [0xD207], outgoing: Data([2, 0])))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04CB,
        parameters: [0xD208], outgoing: Data([1, 0])))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04B0,
        parameters: [0xD207], outgoing: Data([1, 0])))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x100B, vendorID: 0x04CB,
        parameters: [1, 0]))
  }

  func testSonyPriorityReleaseCannotEnablePCControlOrChangeOtherProperties() {
    for params in [[0xD25A], [0xD25A, 1]] as [[UInt32]] {
      XCTAssertTrue(PtpShootingSafety.isAllowed(0x9205, vendorID: 0x054C,
        parameters: params, outgoing: Data([0])))
      for data in [[], [1], [2], [0, 0]] as [[UInt8]] {
        XCTAssertFalse(PtpShootingSafety.isAllowed(0x9205, vendorID: 0x054C,
          parameters: params, outgoing: Data(data)))
      }
      for vendor in [0, 0x04A9, 0x04B0, 0x04CB] {
        XCTAssertFalse(PtpShootingSafety.isAllowed(0x9205, vendorID: vendor,
          parameters: params, outgoing: Data([0])))
      }
    }
    for params in [[], [0xD222], [0xD25A, 0], [0xD25A, 2], [0xD25A, 1, 0]] as [[UInt32]] {
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x9205, vendorID: 0x054C,
        parameters: params, outgoing: Data([0])))
    }
  }
  func testPanasonicAndOMStrictPtpGateNeverAcceptsMassStorage() {
    for vendor in [0x04DA, 0x07B4, 0x33A2] {
      XCTAssertNotNil(WiredCameraLiveTransportPolicy.strictPtpBrand(vendorID: vendor))
      for transport in ["USB Mass Storage", "MSC", "USB MSC", "PC(Storage)", "Card Reader", "USB Streaming", "Storage Only", "Wi-Fi", "Bluetooth", "TCP/IP"] {
        XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
          transport: transport, hasOpenSession: true, acceptsPTP: true))
      }
      for transport in ["USB", "PTP", "USB / MTP"] {
        XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
          transport: transport, hasOpenSession: true, acceptsPTP: true))
        XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
          transport: transport, hasOpenSession: true, acceptsPTP: false))
        XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
          transport: transport, hasOpenSession: false, acceptsPTP: true))
      }
    }
    for other in [0x04A9, 0x04B0] {
      XCTAssertNil(WiredCameraLiveTransportPolicy.strictPtpBrand(vendorID: other))
      XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: other,
        transport: nil, hasOpenSession: false, acceptsPTP: false))
    }
  }

  func testSonyAndFujifilmRequireImageCaptureCorePtpCapability() {
    for vendor in [0x054C, 0x04CB] {
      XCTAssertNotNil(WiredCameraLiveTransportPolicy.strictPtpBrand(vendorID: vendor))
      XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB", hasOpenSession: true, acceptsPTP: true))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB", hasOpenSession: true, acceptsPTP: false))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB", hasOpenSession: false, acceptsPTP: true))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB Mass Storage", hasOpenSession: true, acceptsPTP: true))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB Streaming", hasOpenSession: true, acceptsPTP: true))
      // An MTP label alone is not proof of MSC; the Sony PTP DeviceInfo
      // extension and SDIO operations are checked by the Dart protocol layer.
      XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(
        vendorID: vendor, transport: "USB / MTP", hasOpenSession: true, acceptsPTP: true))
    }
  }

  func testProprietaryUsbProtocolIdentificationDoesNotEnableControl() {
    XCTAssertEqual(WiredCameraLiveTransportPolicy.vendorProtocol(vendorID: 0x1003, productID: 0), "sigma-camera-control")
    XCTAssertEqual(WiredCameraLiveTransportPolicy.vendorProtocol(vendorID: 0x2756, productID: 0x0002), "hasselblad-x1d-phocus")
    XCTAssertEqual(WiredCameraLiveTransportPolicy.vendorProtocol(vendorID: 0x2756, productID: 0xffff), "hasselblad-phocus")
    XCTAssertEqual(WiredCameraLiveTransportPolicy.vendorProtocol(vendorID: 0x22DB, productID: 0x0003), "phase-one-iqp")
    XCTAssertNil(WiredCameraLiveTransportPolicy.vendorProtocol(vendorID: 0x054C, productID: 0))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9035, vendorID: 0x1003))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x901C, vendorID: 0x1003))
  }
  func testLeicaAndSigmaPTPOnly() {
    for vendor in [0x1A98, 0x1003] {
      XCTAssertNotNil(WiredCameraLiveTransportPolicy.strictPtpBrand(vendorID: vendor))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "MSC", hasOpenSession: true, acceptsPTP: true))
      XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "USB", hasOpenSession: true, acceptsPTP: true))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "USB", hasOpenSession: true, acceptsPTP: false))
      XCTAssertEqual(PtpShootingSafety.isAllowed(0x9005, vendorID: vendor, parameters: [0]), vendor == 0x1A98)
      XCTAssertEqual(PtpShootingSafety.isAllowed(0x9006, vendorID: vendor), vendor == 0x1A98)
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x9005, vendorID: vendor, parameters: [1]))
    }
    let blockedSigmaOperations: [UInt16] = [0x9035, 0x901B, 0x901C, 0x901D, 0x903A, 0x100B]
    for opcode in blockedSigmaOperations {
      XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: 0x1003))
    }
  }
  func testPentaxHasselbladPhaseOnePTPOnly() {
    for vendor in [0x0A17, 0x25FB, 0x05CA, 0x2756, 0x22DB] {
      XCTAssertNotNil(WiredCameraLiveTransportPolicy.strictPtpBrand(vendorID: vendor))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "Mass Storage", hasOpenSession: true, acceptsPTP: true))
      XCTAssertTrue(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "USB", hasOpenSession: true, acceptsPTP: true))
      XCTAssertFalse(WiredCameraLiveTransportPolicy.permitsStrictPtp(vendorID: vendor,
        transport: "USB", hasOpenSession: true, acceptsPTP: false))
      let blocked: [UInt16] = [0x100B, 0x100E, 0x1016, 0x9005, 0x901B, 0x9035]
      for opcode in blocked { XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor)) }
    }
    for product in [0x0003, 0x000B, 0xFFFF] {
      XCTAssertFalse(WiredCameraLiveTransportPolicy.productPermitsPtp(vendorID: 0x22DB, productID: product))
    }
    for product in [0x000C, 0x000D] {
      XCTAssertTrue(WiredCameraLiveTransportPolicy.productPermitsPtp(vendorID: 0x22DB, productID: product))
    }
    XCTAssertTrue(WiredCameraLiveTransportPolicy.productPermitsPtp(vendorID: 0x054C, productID: 0))
  }
  func testLiveUsbModePreflightRejectsOnlyExplicitImportModes() {
    for transport in ["USB Mass Storage", "MassStorage(MSC)", "PC(Storage)",
                      "Card Reader", "USB Streaming", "exFAT"] {
      XCTAssertTrue(WiredCameraLiveTransportPolicy.isKnownImportOnly(transport), transport)
    }
    for transport in ["USB", "PTP", "MTP", "USB / MTP", "USB File Transfer",
                      "Nikon PTP/MTP", "Photo Import/Remote Control"] {
      XCTAssertFalse(WiredCameraLiveTransportPolicy.isKnownImportOnly(transport), transport)
    }
    XCTAssertFalse(WiredCameraLiveTransportPolicy.isKnownImportOnly(nil))
  }

  func testRejectsCrossBrandUnknownAndUnsafeModeCommands() {
    let approved: [(Int, UInt16, [UInt32])] = [
      (0x4a9, 0x9114, [0x0]),
      (0x4a9, 0x9114, [0x1]),
      (0x4a9, 0x9115, [0x0]),
      (0x4a9, 0x9115, [0x1]),
      (0x4a9, 0x9116, []),
      (0x4a9, 0x9127, [0xd11c]),
      (0x4a9, 0x9117, [0x2a]),
      (0x4a9, 0x9107, []),
      (0x4b0, 0x90c2, [0x0]),
      (0x4b0, 0x90c7, []),
      (0x4b0, 0x941c, []),
      (0x54c, 0x9201, [0x1, 0x0, 0x0]),
      (0x54c, 0x9201, [0x2, 0x0, 0x0]),
      (0x54c, 0x9201, [0x3, 0x0, 0x0]),
      (0x54c, 0x9202, [0x12c, 0x1]),
      (0x54c, 0x9202, [0xc8]),
      (0x54c, 0x9209, []),
      (0x54c, 0x9209, [0]),
      (0x54c, 0x9209, [1]),
      (0x4da, 0x940a, [0x8000090]),
    ]
    let vendors = [0, 0x1234, 0x04a9, 0x04b0, 0x054c, 0x04cb, 0x04da, 0x33a2, 0x0a17]
    for (vendor, opcode, parameters) in approved {
      XCTAssertTrue(PtpShootingSafety.isAllowed(opcode, vendorID: vendor, parameters: parameters))
      for other in vendors where other != vendor {
        XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: other, parameters: parameters))
      }
    }
    let unsafe: [(Int, UInt16, [UInt32])] = [
      (0x4a9, 0x9114, []),
      (0x4a9, 0x9114, [0x2]),
      (0x4a9, 0x9115, [0x2]),
      (0x4a9, 0x9117, [0x0]),
      (0x4a9, 0x9127, [0xd1b0]),
      (0x4b0, 0x90c2, [0x1]),
      (0x4b0, 0x90c2, []),
      (0x54c, 0x9201, [0x1, 0x1, 0x0]),
      (0x54c, 0x9201, [0x4, 0x0, 0x0]),
      (0x54c, 0x9202, []),
      (0x54c, 0x9209, [0x2]),
    ]
    for (vendor, opcode, parameters) in unsafe {
      XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor, parameters: parameters))
    }
    let denied: [UInt16] = [0x1002, 0x1003, 0x90c0, 0x90c1, 0x920a, 0x920b, 0x9152, 0x9999]
    for vendor in vendors {
      for opcode in denied {
        XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor))
      }
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x1009, vendorID: vendor, outgoing: Data([1])))
    }
  }


  func testVendorSafetyAllowsOnlyReadsAndExactOMConnectionHandshake() {
    for vendor in [0x04DA, 0x07B4, 0x33A2, 0x0A17, 0x25FB] {
      for opcode in [UInt16(0x100C), 0x100D, 0x1013, 0x1017, 0x101C,
        0x9403, 0x9404, 0x940B, 0x9412, 0x9704,
        0x9107, 0x910B, 0x9481, 0x9489, 0x948C, 0x94BE] {
        XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor))
      }
      XCTAssertTrue(PtpShootingSafety.isAllowed(0x1009, vendorID: vendor))
      XCTAssertTrue(PtpShootingSafety.isAllowed(0x101B, vendorID: vendor))
    }
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x940A, vendorID: 0x04DA,
      parameters: [0x08000090]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x940A, vendorID: 0x04DA))
    for vendor in [0x07B4, 0x33A2] {
      for value in [UInt8(1), 2] {
        XCTAssertTrue(PtpShootingSafety.isAllowed(0x1016, vendorID: vendor,
          parameters: [0xD052], outgoing: Data([value, 0])))
      }
      for bytes in [[], [0, 0], [3, 0], [1], [1, 1], [1, 0, 0]] as [[UInt8]] {
        XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: vendor,
          parameters: [0xD052], outgoing: Data(bytes)))
      }
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: vendor,
        parameters: [0xD0DC], outgoing: Data([2, 0])))
    }
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04DA,
      parameters: [0xD052], outgoing: Data([1, 0])))
  }

  func testPtpCallbackAcceptsBothReferenceOrderingsWithoutLosingPhotoBytes() throws {
    let response = ptpResponse()
    let image = Data([0xff, 0xd8, 0xff, 0, 1, 2, 3, 4])
    for (first, second) in [(response, image), (image, response)] {
      let reply = try PtpTetherCodec.decodeCallback(first: first, second: second, maximumData: 16)
      XCTAssertEqual(reply.responseCode, 0x2001)
      XCTAssertEqual(reply.data, image)
    }
    XCTAssertThrowsError(try PtpTetherCodec.decodeCallback(first: image, second: Data(), maximumData: 16))
  }

  func testVendorSafetyDenyListsAreScopedToCanonNikonSonyAndFuji() {
    let cases: [(Int, [UInt16])] = [
      (0x04A9, [
        0x910B, 0x910C, 0x910E, 0x910F, 0x9110, 0x9118, 0x9119,
        0x911B, 0x911C, 0x911D, 0x911E, 0x911F, 0x9121, 0x9122,
        0x9124, 0x9125, 0x9126, 0x9128, 0x9129, 0x9130, 0x9131,
        0x9133, 0x9134, 0x9137, 0x9151, 0x9201, 0x9202
      ]),
      (0x04B0, [
        0x9007, 0x9008, 0x9009, 0x9010, 0x90C0, 0x90C1, 0x90C3,
        0x90C6, 0x90C9, 0x90CB, 0x90CD, 0x90CE, 0x9201, 0x9202,
        0x9204, 0x9205, 0x9206, 0x9207, 0x920A, 0x920B, 0x920C,
        0x9402, 0x9403, 0x9404, 0x9405, 0x9406, 0x940C, 0x9417,
        0x941A, 0x941B, 0x941D, 0x941E, 0x941F, 0x9420, 0x9422,
        0x9424, 0x9425, 0x9426, 0x9433, 0x9435, 0x9436
      ]),
      (0x054C, [0x9205, 0x9207, 0x9212, 0x96F2, 0x96F5, 0x96F8, 0x96FA]),
      (0x04CB, [0x9020, 0x9021, 0x9026, 0x9027, 0x902C, 0x902D, 0x902E,
                0x9030, 0x9040, 0x9041, 0x9042]),
      (0x1003, [0x9016, 0x9017, 0x9018, 0x9019, 0x901B, 0x901C, 0x901D,
                0x9024, 0x9028, 0x902A, 0x9032, 0x9034])
    ]
    for (vendor, opcodes) in cases {
      for opcode in opcodes {
        XCTAssertTrue(PtpShootingSafety.isBlocked(opcode, vendorID: vendor),
          "VID \(String(vendor, radix: 16)) opcode \(String(opcode, radix: 16))")
        XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor))
      }
    }
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9206, vendorID: 0x04B0))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9206, vendorID: 0x054C))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9206, vendorID: 0x054C))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9110, vendorID: 0x04A9))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9110, vendorID: 0x04DA))

    XCTAssertTrue(PtpShootingSafety.isAllowed(0x90C2, vendorID: 0x04B0, parameters: [0]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x90C2, vendorID: 0x04B0, parameters: [1]))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x9201, vendorID: 0x054C, parameters: [1, 0, 0]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9201, vendorID: 0x04B0))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x9202, vendorID: 0x054C, parameters: [0xC8]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9202, vendorID: 0x04B0))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04CB,
      parameters: [0xD207], outgoing: Data([1, 0])))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x04CB,
      parameters: [0xD208], outgoing: Data([1, 0])))
  }

  func testSonyQXAllowsOnlyExactConnectAndReadOnlyCapabilityCommands() {
    for phase in UInt32(1)...UInt32(3) {
      XCTAssertTrue(PtpShootingSafety.isAllowed(
        0x96FE, vendorID: 0x054C,
        parameters: [phase, 0xDA01, 0xDA01]
      ))
    }
    XCTAssertTrue(PtpShootingSafety.isAllowed(
      0x96FD, vendorID: 0x054C, parameters: [0xC8]
    ))
    XCTAssertTrue(PtpShootingSafety.isAllowed(
      0x96F6, vendorID: 0x054C
    ))

    let invalidConnectParameters: [[UInt32]] = [
      [0, 0xDA01, 0xDA01],
      [4, 0xDA01, 0xDA01],
      [1, 0, 0],
      [1, 0xDA01],
    ]
    for parameters in invalidConnectParameters {
      XCTAssertFalse(PtpShootingSafety.isAllowed(
        0x96FE, vendorID: 0x054C, parameters: parameters
      ))
    }
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x96FD, vendorID: 0x054C))
    XCTAssertFalse(PtpShootingSafety.isAllowed(
      0x96FD, vendorID: 0x054C, parameters: [0x12C]
    ))
    XCTAssertFalse(PtpShootingSafety.isAllowed(
      0x96F6, vendorID: 0x054C, parameters: [1]
    ))
    let blockedQXOpcodes: [UInt16] = [0x96F2, 0x96F5, 0x96F8, 0x96FA]
    for opcode in blockedQXOpcodes {
      XCTAssertTrue(PtpShootingSafety.isBlocked(opcode, vendorID: 0x054C))
      XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: 0x054C))
    }
    for vendor in [0, 0x04A9, 0x04B0, 0x04CB, 0x04DA] {
      XCTAssertFalse(PtpShootingSafety.isAllowed(
        0x96FE, vendorID: vendor, parameters: [1, 0xDA01, 0xDA01]
      ))
      XCTAssertFalse(PtpShootingSafety.isAllowed(
        0x96FD, vendorID: vendor, parameters: [0xC8]
      ))
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x96F6, vendorID: vendor))
    }
    XCTAssertFalse(PtpShootingSafety.isAllowed(
      0x96FE, vendorID: 0x054C,
      parameters: [1, 0xDA01, 0xDA01], outgoing: Data([1])
    ))
  }

  func testExistingCanonAndNikonTetherCommandsRemainApproved() {
    for (opcode, parameters) in [
      (UInt16(0x9114), [UInt32(1)]),
      (UInt16(0x9114), [UInt32(0)]),
      (UInt16(0x9115), [UInt32(1)]),
      (UInt16(0x9115), [UInt32(0)]),
      (UInt16(0x9116), []),
      (UInt16(0x9127), [UInt32(0xD11C)]),
      (UInt16(0x9117), [UInt32(42)]),
      (UInt16(0x9107), [])
    ] {
      XCTAssertTrue(PtpShootingSafety.isAllowed(opcode, vendorID: 0x04A9,
        parameters: parameters), "Canon opcode 0x\(String(opcode, radix: 16))")
    }
    for (opcode, parameters) in [
      (UInt16(0x90C2), [UInt32(0)]),
      (UInt16(0x90C7), []),
      (UInt16(0x941C), [])
    ] {
      XCTAssertTrue(PtpShootingSafety.isAllowed(opcode, vendorID: 0x04B0,
        parameters: parameters), "Nikon opcode 0x\(String(opcode, radix: 16))")
    }

    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9114, vendorID: 0x04A9, parameters: [2]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9116, vendorID: 0x04A9, parameters: [1]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9127, vendorID: 0x04A9, parameters: [0xD11D]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9117, vendorID: 0x04A9, parameters: [0]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9110, vendorID: 0x04A9))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x90C2, vendorID: 0x04B0, parameters: [1]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x90C1, vendorID: 0x04B0))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9207, vendorID: 0x04B0))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9417, vendorID: 0x04B0))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x90C2, vendorID: 0x04A9, parameters: [0]))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9114, vendorID: 0x04B0, parameters: [1]))
  }

  func testLibgphoto2AuditClosesRemainingVendorSafetyGaps() {
    let additions: [(Int, [UInt16])] = [
      (0x04A9, [
        0x9002, 0x9003, 0x9004, 0x9005, 0x9008, 0x9009, 0x900A,
        0x900B, 0x900C, 0x900D, 0x9011, 0x9014, 0x9015, 0x9017,
        0x9019, 0x901A, 0x901C, 0x901F, 0x9022, 0x9023, 0x9024,
        0x9025, 0x9026, 0x9032, 0x9034, 0x9120, 0x912A, 0x912B,
        0x9138, 0x9139, 0x913A, 0x913B, 0x913C, 0x913D, 0x913E,
        0x9140, 0x9141, 0x9142, 0x9143, 0x9144, 0x9146, 0x9148,
        0x914B, 0x914C, 0x914D, 0x9150, 0x9152, 0x9154, 0x9155,
        0x9156, 0x9157, 0x9158, 0x9402
      ]),
      (0x04CB, [0x9028, 0x90FE]),
      (0x04DA, [0x9403, 0x9404, 0x9405, 0x9406, 0x940B, 0x940C, 0x940D,
                0x9410, 0x9411, 0x9412, 0x9415, 0x9416, 0x9704]),
      (0x07B4, [
        0x9101, 0x9103, 0x9106, 0x9107, 0x9108, 0x910B, 0x910C,
        0x9481, 0x9483, 0x9487, 0x9488, 0x948C, 0x948D, 0x94A1,
        0x94BA, 0x94BF, 0x94C1, 0x94C3, 0x9402, 0x9501
      ]),
      (0x33A2, [
        0x9101, 0x9103, 0x9106, 0x9107, 0x9108, 0x910B, 0x910C,
        0x9481, 0x9483, 0x9487, 0x9488, 0x948C, 0x948D, 0x94A1,
        0x94BA, 0x94BF, 0x94C1, 0x94C3, 0x9402, 0x9501
      ]),
      (0x1A98, [
        0x9001, 0x9004, 0x900A, 0x900B, 0x900D, 0x900F,
        0x9016, 0x9019, 0x901A, 0x901B,
        0x901C, 0x901D, 0x901E, 0x9021, 0x9022, 0x9024, 0x9030,
        0x9031, 0x9036, 0x9100, 0x9101, 0x9102, 0x9103, 0x9104,
        0x910A, 0x910B, 0x910C, 0x910D, 0x9110, 0x9112, 0x9113,
        0x9114, 0x9115
      ]),
      (0x1003, [
        0x902F, 0x9035, 0x9038, 0x9401, 0x9402, 0x9404, 0x9411,
        0x9412, 0x9413, 0x9414, 0x9421, 0x9422, 0x9423, 0x9424,
        0x9431, 0x9433
      ])
    ]
    for (vendor, opcodes) in additions {
      for opcode in opcodes {
        XCTAssertTrue(PtpShootingSafety.isBlocked(opcode, vendorID: vendor),
          "VID \(String(vendor, radix: 16)) opcode \(String(opcode, radix: 16))")
        XCTAssertFalse(PtpShootingSafety.isAllowed(opcode, vendorID: vendor))
      }
    }

    // Reused opcodes must never leak between manufacturer policies.
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9402, vendorID: 0x04A9))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9402, vendorID: 0x04B0))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9402, vendorID: 0x07B4))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9402, vendorID: 0x1003))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9402, vendorID: 0x04DA))
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9402, vendorID: 0x04DA))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9005, vendorID: 0x04A9))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9005, vendorID: 0x1A98))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9035, vendorID: 0x1003))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9035, vendorID: 0x04A9))
    XCTAssertTrue(PtpShootingSafety.isBlocked(0x9101, vendorID: 0x07B4))
    XCTAssertFalse(PtpShootingSafety.isBlocked(0x9101, vendorID: 0x04A9))

    XCTAssertTrue(PtpShootingSafety.isAllowed(0x9005, vendorID: 0x1A98, parameters: [0]))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x9006, vendorID: 0x1A98))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x07B4,
      parameters: [0xD052], outgoing: Data([1, 0])))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x1016, vendorID: 0x33A2,
      parameters: [0xD052], outgoing: Data([2, 0])))
    XCTAssertTrue(PtpShootingSafety.isAllowed(0x940A, vendorID: 0x04DA,
      parameters: [0x08000090]))

    for vendor in [0x0A17, 0x05CA, 0x25FB, 0x2756, 0x22DB, 0xFFFF] {
      XCTAssertFalse(PtpShootingSafety.isAllowed(0x9035, vendorID: vendor))
    }
    XCTAssertFalse(PtpShootingSafety.isAllowed(0x9035, vendorID: 0x1003))
  }

  func testPassivePtpAllowsReadingButBlocksRemoteShutterAndUiLock() {
    let allowed: [UInt16] = [
      0x1001, 0x1004, 0x1007, 0x1008, 0x1009, 0x101B,
    ]
    for opcode in allowed {
      XCTAssertTrue(PtpShootingSafety.isAllowed(opcode),
        "Photo receiver must allow read/tether opcode")
    }

    let blocked: [UInt16] = [
      0x100B, 0x100E, 0x100F, 0x1010, 0x100C, 0x100D,
      0x1011, 0x1012, 0x1013, 0x1016, 0x1017, 0x1018,
      0x1019, 0x101A, 0x101C
    ]
    for opcode in blocked {
      XCTAssertFalse(PtpShootingSafety.isAllowed(opcode),
        "Photo receiver must not operate the shutter or camera UI")
    }
  }

  func testAuthorizedCameraContentsAccessHasNoError() throws {
    guard #available(iOS 14.0, *) else {
      throw XCTSkip("ImageCaptureCore authorization requests require iOS 14 or later.")
    }
    let state = WiredCameraAuthorizationState(.authorized)
    XCTAssertEqual(state, .authorized)
    XCTAssertTrue(state.allowsContentsAccess)
    XCTAssertNil(state.errorCode)
  }

  func testDeniedCameraContentsAccessKeepsExplicitDenial() throws {
    guard #available(iOS 14.0, *) else {
      throw XCTSkip("ImageCaptureCore authorization requests require iOS 14 or later.")
    }
    let state = WiredCameraAuthorizationState(.denied)
    XCTAssertEqual(state, .denied)
    XCTAssertFalse(state.allowsContentsAccess)
    XCTAssertEqual(state.errorCode, "CAMERA_ACCESS_DENIED")
  }

  func testRestrictedCameraContentsAccessIsDistinctFromUserDenial() throws {
    guard #available(iOS 14.0, *) else {
      throw XCTSkip("ImageCaptureCore authorization requests require iOS 14 or later.")
    }
    let state = WiredCameraAuthorizationState(.restricted)
    XCTAssertEqual(state, .restricted)
    XCTAssertFalse(state.allowsContentsAccess)
    XCTAssertEqual(state.errorCode, "CAMERA_ACCESS_RESTRICTED")
  }

  func testUndeterminedCameraAuthorizationStaysPendingWithoutGrantingAccess() throws {
    guard #available(iOS 14.0, *) else {
      throw XCTSkip("ImageCaptureCore authorization requests require iOS 14 or later.")
    }
    let state = WiredCameraAuthorizationState(.notDetermined)
    XCTAssertEqual(state, .pending)
    XCTAssertEqual(state.rawValue, "not-determined")
    XCTAssertFalse(state.allowsContentsAccess)
    XCTAssertEqual(state.errorCode, "CAMERA_AUTHORIZATION_PENDING")
  }

  func testUnknownCameraAuthorizationFailsClosedWithoutReportingDenial() throws {
    guard #available(iOS 14.0, *) else {
      throw XCTSkip("ImageCaptureCore authorization requests require iOS 14 or later.")
    }
    let status = ICAuthorizationStatus(rawValue: "AirPixUnknownAuthorizationStatus")
    let state = WiredCameraAuthorizationState(status)
    XCTAssertEqual(state, .unavailable)
    XCTAssertFalse(state.allowsContentsAccess)
    XCTAssertEqual(state.errorCode, "CAMERA_AUTHORIZATION_UNAVAILABLE")
  }

  private func ptpResponse(
    code: UInt16 = 0x2001,
    transaction: UInt32 = 0x7351,
    parameters: [UInt32] = []
  ) -> Data {
    var bytes: [UInt8] = []
    func word(_ value: UInt32) {
      bytes += (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
    word(UInt32(12 + parameters.count * 4))
    bytes += [3, 0, UInt8(truncatingIfNeeded: code), UInt8(truncatingIfNeeded: code >> 8)]
    word(transaction)
    parameters.forEach { word($0) }
    return Data(bytes)
  }


  func testImageCaptureFallbackOnlyCoversSafeObjectReadFailures() {
    let eligible = [
      "PTP_OBJECT_NOT_READY",
      "PTP_INCOMPLETE_FILE",
      "PTP_FILE_TOO_LARGE",
    ]
    for code in eligible {
      XCTAssertTrue(
        PtpImageCaptureFallbackPolicy.shouldTry(
          code: code,
          handle: 42,
          expectedSize: 4096
        )
      )
    }

    for code in [
      "PTP_TRANSPORT_FAILED",
      "PTP_TETHER_TIMEOUT",
      "PTP_STAGING_FAILED",
      "CAMERA_SESSION_ENDED",
      "PTP_TETHER_BUSY",
    ] {
      XCTAssertFalse(
        PtpImageCaptureFallbackPolicy.shouldTry(
          code: code,
          handle: 42,
          expectedSize: 4096
        )
      )
    }

    XCTAssertFalse(
      PtpImageCaptureFallbackPolicy.shouldTry(
        code: "PTP_INCOMPLETE_FILE",
        handle: 0,
        expectedSize: 4096
      )
    )
    XCTAssertFalse(
      PtpImageCaptureFallbackPolicy.shouldTry(
        code: "PTP_INCOMPLETE_FILE",
        handle: 42,
        expectedSize: 0
      )
    )
  }

  func testPtpCommandUsesLittleEndianAndLetsImageCaptureCoreAssignTransaction() throws {
    let packet = try PtpTetherCodec.command(opcode: 0x9107, parameters: [0xFFFFC001, 0x100000, 1024])
    XCTAssertEqual(Array(packet), [
      24, 0, 0, 0, 1, 0, 7, 0x91, 0, 0, 0, 0,
      1, 0xC0, 0xFF, 0xFF, 0, 0, 0x10, 0, 0, 4, 0, 0,
    ])
    XCTAssertThrowsError(try PtpTetherCodec.command(opcode: 0x1007, parameters: Array(repeating: 0, count: 6)))
  }

  func testPtpAcceptsSystemAssignedTransactionAndPreservesResponseParameters() throws {
    // Apple assigns this ID, independently of the zero in the command packet.
    let reply = try PtpTetherCodec.decode(
      response: ptpResponse(transaction: 791, parameters: [4096, UInt32.max]),
      data: Data([9, 8, 7]), maximumData: 4096
    )
    XCTAssertEqual(reply.responseCode, 0x2001)
    XCTAssertEqual(reply.parameters, [4096, UInt32.max])
    XCTAssertEqual(reply.data, Data([9, 8, 7]))
  }

  func testPtpAcceptsPaddedImageCaptureResponseWithoutInventingParameters() throws {
    let parameterSets: [[UInt32]] = [[], [4096], [4096, UInt32.max]]
    for parameters in parameterSets {
      let original = ptpResponse(transaction: 19, parameters: parameters)
      var padded = original
      padded.append(Data(repeating: 0xAB, count: 32 - original.count))
      let reply = try PtpTetherCodec.decode(
        response: padded, data: Data([9, 8]), maximumData: 16
      )
      XCTAssertEqual(reply.responseCode, 0x2001)
      XCTAssertEqual(reply.parameters, parameters)
      XCTAssertEqual(reply.data, Data([9, 8]))
    }
  }

  func testPtpResponseInLargerSystemBufferUsesOnlyDeclaredParameters() throws {
    var response = ptpResponse(transaction: 42, parameters: [7])
    response.append(Data(repeating: 0, count: 512 - response.count))
    let reply = try PtpTetherCodec.decode(
      response: response, data: Data([0xFF, 0xD8]), maximumData: 8
    )
    XCTAssertEqual(reply.responseCode, 0x2001)
    XCTAssertEqual(reply.parameters, [7])
    XCTAssertEqual(reply.data, Data([0xFF, 0xD8]))
    response.append(Data(repeating: 0, count: 4097 - response.count))
    XCTAssertEqual(try PtpTetherCodec.decode(
      response: response, data: Data(), maximumData: 8
    ).parameters, [7])
  }

  func testPtpUnknownResponseCodeIsPreservedWithoutInventingValidity() throws {
    let reply = try PtpTetherCodec.decode(
      response: ptpResponse(code: 0x1001), data: Data(), maximumData: 0
    )
    XCTAssertEqual(reply.responseCode, 0x1001)
    // The vendor/command layer handles unknown results; this parser never
    // promotes them to success or rejects them based on a guessed code range.
  }

  func testPtpPaddedBusyResponseRemainsBusy() throws {
    var response = ptpResponse(code: 0x2019)
    response.append(Data(repeating: 0, count: 20))
    XCTAssertEqual(try PtpTetherCodec.decode(
      response: response, data: Data(), maximumData: 16
    ).responseCode, 0x2019)
  }

  func testPtpDiagnosticsIdentifyTruncationWithoutIncludingPhotoBytes() {
    var response = ptpResponse()
    response[0] = 16
    XCTAssertThrowsError(try PtpTetherCodec.decode(
      response: response, data: Data([0xFF, 0xD8]), maximumData: 16
    )) { error in
      let failure = (error as? PtpTetherFailure)?.forOperation(0x1001)
      XCTAssertEqual(failure?.diagnostics["responseBytes"], "12")
      XCTAssertEqual(failure?.diagnostics["declaredLength"], "16")
      XCTAssertEqual(failure?.diagnostics["operation"], "0x1001")
      XCTAssertEqual(failure?.diagnostics["decoderReason"], "declared-length")
      XCTAssertEqual(failure?.diagnostics["responsePrefixHex"]?.count, 24)
      XCTAssertNil(failure?.diagnostics["data"])
      XCTAssertFalse(failure?.diagnostics["responsePrefixHex"]?.contains("FFD8") ?? false)
    }
  }

  func testPtpPayloadThatLooksLikeUsbHeaderIsNeverStripped() throws {
    // ImageCaptureCore already removes the USB data header. These bytes belong
    // to the dataset or photograph, even if they resemble another container.
    let payload = Data([16, 0, 0, 0, 2, 0, 9, 0x10, 0x51, 0x73, 0, 0, 8, 7, 6, 5])
    let reply = try PtpTetherCodec.decode(response: ptpResponse(), data: payload, maximumData: 16)
    XCTAssertEqual(reply.data, payload)
  }

  func testPtpMissingResponseAndMalformedEnvelopeCannotBecomeSuccess() {
    var wrongLength = ptpResponse()
    wrongLength[0] = 16
    var wrongType = ptpResponse()
    wrongType[4] = 2
    var fractionalParameter = ptpResponse()
    fractionalParameter.append(0)
    fractionalParameter[0] = 13
    let tooManyParameters = ptpResponse(parameters: Array(repeating: 0, count: 6))
    for response in [Data(), Data([0x01, 0x20]), wrongLength, wrongType, fractionalParameter, tooManyParameters] {
      XCTAssertThrowsError(try PtpTetherCodec.decode(response: response, data: Data(), maximumData: 16)) { error in
        XCTAssertEqual((error as? PtpTetherFailure)?.code, "PTP_INVALID_RESPONSE")
      }
    }
  }

  func testPtpBusyIsReturnedAsCameraResponseAndOversizedDataIsRejected() throws {
    let reply = try PtpTetherCodec.decode(response: ptpResponse(code: 0x2019), data: Data(), maximumData: 8)
    XCTAssertEqual(reply.responseCode, 0x2019)
    XCTAssertThrowsError(try PtpTetherCodec.decode(
      response: ptpResponse(), data: Data(repeating: 1, count: 9), maximumData: 8
    )) { error in
      XCTAssertEqual((error as? PtpTetherFailure)?.code, "PTP_DATA_LIMIT")
    }
  }

  func testPartialPhotoAcceptsActualBytesWithinRequestedMaximum() throws {
    let complete = PtpTetherReply(responseCode: 0x2001, parameters: [4], data: Data([1, 2, 3, 4]))
    XCTAssertNoThrow(try PtpTetherCodec.validateChunk(complete, opcode: 0x101B, requested: 4))
    XCTAssertNoThrow(try PtpTetherCodec.validateChunk(complete, opcode: 0x101B, requested: 5))
    XCTAssertNoThrow(try PtpTetherCodec.validateChunk(complete, opcode: 0x9107, requested: 5))
    let wrongCount = PtpTetherReply(responseCode: 0x2001, parameters: [3], data: complete.data)
    XCTAssertThrowsError(try PtpTetherCodec.validateChunk(wrongCount, opcode: 0x101B, requested: 4))
    let claimedMaximum = PtpTetherReply(responseCode: 0x2001, parameters: [5], data: complete.data)
    XCTAssertThrowsError(try PtpTetherCodec.validateChunk(claimedMaximum, opcode: 0x101B, requested: 5))
    // Canon's 0x9107 response parameters are not defined as a byte count.
    XCTAssertNoThrow(try PtpTetherCodec.validateChunk(wrongCount, opcode: 0x9107, requested: 4))
  }

  func testPartialPhotoRejectsZeroProgressAndOversizedPayloads() {
    let empty = PtpTetherReply(responseCode: 0x2001, parameters: [0], data: Data())
    let oversized = PtpTetherReply(responseCode: 0x2001, parameters: [5], data: Data(repeating: 1, count: 5))
    for opcode in [UInt16(0x101B), 0x9107] {
      XCTAssertThrowsError(try PtpTetherCodec.validateChunk(empty, opcode: opcode, requested: 4))
      XCTAssertThrowsError(try PtpTetherCodec.validateChunk(oversized, opcode: opcode, requested: 4))
    }
  }

  func testWholePhotoStillRequiresItsExactExpectedSize() {
    let photo = PtpTetherReply(responseCode: 0x2001, parameters: [], data: Data([1, 2, 3, 4]))
    XCTAssertNoThrow(try PtpTetherCodec.validateChunk(photo, opcode: 0x1009, requested: 4))
    XCTAssertThrowsError(try PtpTetherCodec.validateChunk(photo, opcode: 0x1009, requested: 5))
    XCTAssertThrowsError(try PtpTetherCodec.validateChunk(photo, opcode: 0x1009, requested: 3))
  }

  func testLostTetherListenerExpiresOnceAfterItsGracePeriod() {
    var scheduled: [DispatchWorkItem] = []
    let lease = PtpTetherListenerLease(schedule: { scheduled.append($0) })
    var releases = 0
    lease.detach { releases += 1 }
    XCTAssertTrue(lease.isDetached)
    XCTAssertEqual(releases, 0)
    scheduled[0].perform()
    scheduled[0].perform()
    XCTAssertEqual(releases, 1)
  }

  func testReattachedTetherListenerInvalidatesOldReleaseTimer() {
    var scheduled: [DispatchWorkItem] = []
    let lease = PtpTetherListenerLease(schedule: { scheduled.append($0) })
    var releases = 0
    lease.detach { releases += 1 }
    lease.attach()
    scheduled[0].perform()
    XCTAssertFalse(lease.isDetached)
    XCTAssertEqual(releases, 0)
    lease.detach { releases += 1 }
    scheduled[0].perform()
    XCTAssertEqual(releases, 0)
    scheduled[1].perform()
    XCTAssertEqual(releases, 1)
  }

  func testExplicitTetherCloseInvalidatesPendingListenerRelease() {
    var scheduled: [DispatchWorkItem] = []
    let lease = PtpTetherListenerLease(schedule: { scheduled.append($0) })
    var releases = 0
    lease.detach { releases += 1 }
    lease.invalidate()
    scheduled[0].perform()
    XCTAssertEqual(releases, 0)
    XCTAssertFalse(lease.isDetached)
  }

  private final class PtpReleaseProbe {
    var connected = true
    var opening = false
    var open = true
    var scheduled: [DispatchWorkItem] = []
    var nativeCompletions: [(Error?) -> Void] = []
    var results: [String] = []
    var releasedIDs: [String] = []
    var failures: [String] = []

    func makeRelease(sessionID: String = "session") -> PtpTetherSessionRelease {
      PtpTetherSessionRelease(
        sessionID: sessionID,
        state: { .init(connected: self.connected, opening: self.opening, open: self.open) },
        requestClose: { self.nativeCompletions.append($0) },
        schedule: { self.scheduled.append($0) },
        onReleased: { self.releasedIDs.append($0.sessionID) },
        onFailure: { _, failure in self.failures.append(failure.code) }
      )
    }

    func observe(_ release: PtpTetherSessionRelease) {
      release.wait { outcome in
        switch outcome {
        case .success: self.results.append("released")
        case .failure(let error): self.results.append(error.code)
        }
      }
    }
  }

  func testTetherCloseWaitsForActualNativeRelease() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertTrue(probe.results.isEmpty)
    XCTAssertFalse(release.isReleased)

    probe.open = false
    probe.nativeCompletions[0](nil)
    XCTAssertTrue(release.isReleased)
    XCTAssertEqual(probe.results, ["released"])
    XCTAssertEqual(probe.releasedIDs, ["session"])
    probe.scheduled[0].perform()
    XCTAssertEqual(probe.results, ["released"])
  }

  func testTetherCloseErrorRetainsOwnerUntilActualClosure() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.nativeCompletions[0](NSError(domain: "CameraTest", code: 7))
    XCTAssertFalse(release.isReleased)
    XCTAssertEqual(release.failure?.code, "PTP_CLOSE_FAILED")
    XCTAssertEqual(probe.results, ["PTP_CLOSE_FAILED"])
    XCTAssertTrue(probe.releasedIDs.isEmpty)

    // A second Stop receives the same failure instead of issuing a second
    // close that could race with the next session.
    probe.observe(release)
    release.cameraStateChanged()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertEqual(probe.results, ["PTP_CLOSE_FAILED", "PTP_CLOSE_FAILED"])
    probe.open = false
    release.cameraStateChanged()
    XCTAssertTrue(release.isReleased)
    XCTAssertNil(release.failure)
    XCTAssertEqual(probe.releasedIDs, ["session"])
    XCTAssertEqual(probe.results.count, 2)
    probe.observe(release)
    XCTAssertEqual(probe.results.last, "released")
  }

  func testSuccessfulCloseCallbackCannotReleaseCameraStillOpen() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.nativeCompletions[0](nil)
    XCTAssertEqual(probe.results, ["PTP_CLOSE_FAILED"])
    XCTAssertFalse(release.isReleased)
    XCTAssertTrue(probe.releasedIDs.isEmpty)
  }

  func testCloseErrorDoesNotOverrideConfirmedClosedState() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.open = false
    probe.nativeCompletions[0](NSError(domain: "CameraTest", code: 7))
    XCTAssertEqual(probe.results, ["released"])
    XCTAssertTrue(release.isReleased)
    XCTAssertTrue(probe.failures.isEmpty)
  }

  func testTetherCloseTimeoutKeepsOwnerAndLateCompletionResolvesItOnce() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.scheduled[0].perform()
    probe.scheduled[0].perform()
    XCTAssertEqual(probe.results, ["PTP_CLOSE_TIMEOUT"])
    XCTAssertEqual(probe.failures, ["PTP_CLOSE_TIMEOUT"])
    XCTAssertFalse(release.isReleased)
    XCTAssertTrue(probe.releasedIDs.isEmpty)

    probe.open = false
    probe.nativeCompletions[0](nil)
    probe.nativeCompletions[0](nil)
    XCTAssertTrue(release.isReleased)
    XCTAssertEqual(probe.releasedIDs, ["session"])
    // The failed MethodChannel call cannot receive a second result.
    XCTAssertEqual(probe.results, ["PTP_CLOSE_TIMEOUT"])
    probe.observe(release)
    XCTAssertEqual(probe.results, ["PTP_CLOSE_TIMEOUT", "released"])
  }

  func testStopDuringOpenClosesLateOpenedCameraBeforeReleasing() {
    let probe = PtpReleaseProbe()
    probe.opening = true
    probe.open = false
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    XCTAssertTrue(probe.results.isEmpty)
    XCTAssertTrue(probe.nativeCompletions.isEmpty)
    XCTAssertFalse(release.isReleased)

    probe.opening = false
    probe.open = true
    release.cameraStateChanged()
    release.cameraStateChanged()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertTrue(probe.results.isEmpty)
    probe.open = false
    probe.nativeCompletions[0](nil)
    XCTAssertEqual(probe.results, ["released"])
  }

  func testLateOpenAfterReleaseTimeoutStillGetsClosed() {
    let probe = PtpReleaseProbe()
    probe.opening = true
    probe.open = false
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.scheduled[0].perform()
    XCTAssertEqual(probe.results, ["PTP_CLOSE_TIMEOUT"])
    XCTAssertTrue(probe.nativeCompletions.isEmpty)

    probe.opening = false
    probe.open = true
    release.cameraStateChanged()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertFalse(release.isReleased)
    probe.open = false
    probe.nativeCompletions[0](nil)
    XCTAssertTrue(release.isReleased)
    XCTAssertEqual(probe.releasedIDs, ["session"])
    XCTAssertEqual(probe.results, ["PTP_CLOSE_TIMEOUT"])
  }

  func testFailedPendingOpenReleasesWithoutIssuingClose() {
    let probe = PtpReleaseProbe()
    probe.opening = true
    probe.open = false
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.opening = false
    release.cameraStateChanged()
    XCTAssertEqual(probe.results, ["released"])
    XCTAssertTrue(probe.nativeCompletions.isEmpty)
  }

  func testDetachedOrAlreadyClosedCameraNeedsNoNativeClose() {
    for disconnected in [false, true] {
      let probe = PtpReleaseProbe()
      probe.connected = !disconnected
      probe.opening = disconnected
      probe.open = disconnected
      let release = probe.makeRelease()
      probe.observe(release)
      release.begin()
      XCTAssertEqual(probe.results, ["released"])
      XCTAssertTrue(release.isReleased)
      XCTAssertTrue(probe.nativeCompletions.isEmpty)
    }
  }

  func testUnrelatedDelegateNotificationCannotFailOrDuplicateNativeClose() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    release.cameraStateChanged()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertTrue(probe.results.isEmpty)
    XCTAssertNil(release.failure)
    probe.nativeCompletions[0](NSError(domain: "CameraTest", code: 7))
    XCTAssertEqual(probe.results, ["PTP_CLOSE_FAILED"])
    XCTAssertFalse(release.isReleased)
    probe.connected = false
    release.cameraStateChanged()
    XCTAssertTrue(release.isReleased)
    XCTAssertEqual(probe.releasedIDs, ["session"])
  }

  func testRepeatedStopWaitersShareSingleNativeClose() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease()
    probe.observe(release)
    release.begin()
    probe.observe(release)
    release.begin()
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertEqual(probe.scheduled.count, 1)
    probe.open = false
    probe.nativeCompletions[0](nil)
    XCTAssertEqual(probe.results, ["released", "released"])
    XCTAssertEqual(probe.releasedIDs, ["session"])
  }

  func testCancelledWaitingStartKeepsItsExactCloseOutcomeReachable() {
    let probe = PtpReleaseProbe()
    let release = probe.makeRelease(sessionID: "predecessor")
    release.begin()
    release.includeEndedOwner("cancelled-start")
    XCTAssertTrue(release.includesOwner("predecessor"))
    XCTAssertTrue(release.includesOwner("cancelled-start"))
    XCTAssertFalse(release.includesOwner("unrelated-start"))
    XCTAssertFalse(release.includesOwner(nil))
    probe.observe(release)
    probe.nativeCompletions[0](NSError(domain: "CameraTest", code: 7))
    XCTAssertEqual(probe.results, ["PTP_CLOSE_FAILED"])
    XCTAssertTrue(release.includesOwner("cancelled-start"))
    XCTAssertEqual(probe.nativeCompletions.count, 1)
    XCTAssertFalse(release.isReleased)
  }

  func testOldCloseCallbackAndDeadlineCannotReleaseNewOwner() {
    let probe = PtpReleaseProbe()
    let old = probe.makeRelease(sessionID: "old")
    probe.observe(old)
    old.begin()
    probe.open = false
    old.cameraStateChanged()
    XCTAssertEqual(probe.releasedIDs, ["old"])

    probe.open = true
    let current = probe.makeRelease(sessionID: "current")
    probe.observe(current)
    current.begin()
    XCTAssertEqual(probe.nativeCompletions.count, 2)
    probe.nativeCompletions[0](NSError(domain: "LateOldCallback", code: 7))
    probe.scheduled[0].perform()
    XCTAssertFalse(current.isReleased)
    XCTAssertNil(current.failure)
    XCTAssertEqual(probe.releasedIDs, ["old"])
    XCTAssertEqual(probe.results, ["released"])

    probe.open = false
    probe.nativeCompletions[1](nil)
    XCTAssertTrue(current.isReleased)
    XCTAssertEqual(probe.releasedIDs, ["old", "current"])
    XCTAssertEqual(probe.results, ["released", "released"])
  }

  func testWholeObjectFallbackAcceptsOnlyAnUnusedSupportedPartialOperation() {
    let unsupported = PtpTetherReply(responseCode: 0x2005, parameters: [], data: Data())
    XCTAssertTrue(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: 0x101B, receivedBytes: 0))
    XCTAssertTrue(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: 0x9107, receivedBytes: 0))
    XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: nil, receivedBytes: 0))
    XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: 0x1009, receivedBytes: 0))
  }

  func testWholeObjectFallbackRejectsDataReturnedWithUnsupportedResponse() {
    let ambiguous = PtpTetherReply(responseCode: 0x2005, parameters: [], data: Data([0xFF]))
    XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(ambiguous, partialOpcode: 0x101B, receivedBytes: 0))
    XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(ambiguous, partialOpcode: 0x9107, receivedBytes: 0))
  }

  func testWholeObjectFallbackDoesNotTreatUnsupportedParameterOrBusyAsUnsupportedOperation() {
    for code in [UInt16(0x2006), 0x2019, 0x2001] {
      let reply = PtpTetherReply(responseCode: code, parameters: [], data: Data())
      XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(reply, partialOpcode: 0x101B, receivedBytes: 0))
    }
  }

  func testWholeObjectFallbackRejectsAnAlreadyStartedPhoto() {
    let unsupported = PtpTetherReply(responseCode: 0x2005, parameters: [], data: Data())
    for received in [1, PtpTetherCodec.partialChunkSize] {
      XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: 0x101B, receivedBytes: received))
      XCTAssertFalse(PtpTetherCodec.canFallbackToWholeObject(unsupported, partialOpcode: 0x9107, receivedBytes: received))
    }
  }

  func testPtpStagingRetainsDistinctTransfersForRepeatedSonyHandle() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let firstURL = directory.appendingPathComponent("first.jpg")
    let secondURL = directory.appendingPathComponent("second.jpg")
    try Data([1, 2, 3]).write(to: firstURL)
    try Data([4, 5, 6]).write(to: secondURL)
    let store = PtpTetherStagingStore()
    store.save(PtpTetherStagedFile(path: firstURL.path, name: "DSC0001.JPG", size: 3), sessionID: "old", transferID: "ram-1", handle: 0xFFFFC001)
    store.save(PtpTetherStagedFile(path: secondURL.path, name: "DSC0001.JPG", size: 3), sessionID: "old", transferID: "ram-2", handle: 0xFFFFC001)
    XCTAssertEqual(try store.lookup(sessionID: "old", transferID: "ram-1")?.path, firstURL.path)
    XCTAssertEqual(try store.lookup(sessionID: "old", transferID: "ram-2")?.path, secondURL.path)
    XCTAssertNil(try store.lookup(sessionID: "new", transferID: "ram-1"))
    XCTAssertThrowsError(try store.lookup(sessionID: "old", transferID: "ram-1", handle: 12)) { error in
      XCTAssertEqual((error as? PtpTetherFailure)?.code, "PTP_TRANSFER_ID_REUSED")
    }
    XCTAssertThrowsError(try store.lookup(sessionID: "old", transferID: "ram-1", expectedSize: 6))

    // A late old-session acknowledgement releases only its exact delivery.
    store.acknowledge(sessionID: "old", transferIDs: ["ram-1"])
    XCTAssertNil(try store.lookup(sessionID: "old", transferID: "ram-1"))
    XCTAssertNotNil(try store.lookup(sessionID: "old", transferID: "ram-2"))
    XCTAssertTrue(FileManager.default.fileExists(atPath: firstURL.path))
  }

  func testMissingOrTruncatedStagingCannotSilentlyRefetchNextSonyPhoto() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PtpTetherStagingStore()
    store.save(PtpTetherStagedFile(path: url.path, name: "DSC0001.JPG", size: 4), sessionID: "session", transferID: "ram-1", handle: 0xFFFFC001)
    for bytes in [Data(), Data([1, 2])] {
      try bytes.write(to: url)
      XCTAssertThrowsError(try store.lookup(sessionID: "session", transferID: "ram-1")) { error in
        XCTAssertEqual((error as? PtpTetherFailure)?.code, "PTP_STAGED_FILE_MISSING")
      }
    }
    try FileManager.default.removeItem(at: url)
    XCTAssertThrowsError(try store.lookup(sessionID: "session", transferID: "ram-1"))
  }

  func testConsumedSonyReadWithDiskFailureCannotBeRetriedAsNextPhoto() {
    let store = PtpTetherStagingStore()
    store.markConsumedFailure(sessionID: "session", transferID: "ram-1")
    XCTAssertThrowsError(try store.lookup(sessionID: "session", transferID: "ram-1")) { error in
      XCTAssertEqual((error as? PtpTetherFailure)?.code, "PTP_STAGING_FAILED")
    }
    XCTAssertNil(try store.lookup(sessionID: "session", transferID: "ram-2"))
  }

}
