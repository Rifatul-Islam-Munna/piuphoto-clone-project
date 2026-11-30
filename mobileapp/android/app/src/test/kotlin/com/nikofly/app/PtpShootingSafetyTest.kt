package com.nikofly.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertFalse
import org.junit.Assert.fail
import org.junit.Test

class PtpShootingSafetyTest {
    @Test fun proprietaryUsbProtocolsAreIdentifiedButNotClaimedAsPtp() {
        assertEquals("sigma-camera-control", StrictCameraPtpInterfaces.vendorProtocol(0x1003, 0))
        assertEquals("hasselblad-x1d-phocus", StrictCameraPtpInterfaces.vendorProtocol(0x2756, 0x0002))
        assertEquals("hasselblad-phocus", StrictCameraPtpInterfaces.vendorProtocol(0x2756, 0xffff))
        assertEquals("phase-one-iqp", StrictCameraPtpInterfaces.vendorProtocol(0x22db, 0x0003))
        assertEquals(null, StrictCameraPtpInterfaces.vendorProtocol(0x054c, 0))
        assertFalse(StrictCameraPtpInterfaces.allows(0x2756, 0, listOf(255), 255))
        assertFalse(StrictCameraPtpInterfaces.allows(0x22db, 0, listOf(255, 6), 255))
        assertFalse(PtpShootingSafety.isAllowed(0x9035, 0x1003))
        assertFalse(PtpShootingSafety.isAllowed(0x901c, 0x1003))
    }
    @Test fun newStandardPtpAdaptersNeverClaimScsiIqpOrMassStorage() {
        for (vendor in listOf(0x0a17, 0x25fb, 0x05ca, 0x2756, 0x22db)) {
            assertTrue(StrictCameraPtpInterfaces.standardInterfaceOnly(vendor))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8, 255)))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(255), 255))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6, 8, 255), 255))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6, 8, 255), 6))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6, 8, 255), 8))
            for (opcode in listOf(0x100b, 0x100e, 0x1016, 0x9005, 0x901b, 0x9035)) {
                assertFalse(PtpShootingSafety.isAllowed(opcode, vendor))
            }
        }
        for (pid in listOf(0x0003, 0x000b, 0xffff)) {
            assertFalse(StrictCameraPtpInterfaces.productPermitsPtp(0x22db, pid))
        }
        for (pid in listOf(0x000c, 0x000d)) {
            assertTrue(StrictCameraPtpInterfaces.productPermitsPtp(0x22db, pid))
        }
        assertTrue(StrictCameraPtpInterfaces.productPermitsPtp(0x054c, 0))
    }
    @Test fun leicaAndSigmaArePtpOnly() {
        for (vendor in listOf(0x1a98, 0x1003)) {
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8, 255)))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8, 255), 255))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6), 6))
            assertEquals(vendor == 0x1a98, PtpShootingSafety.isAllowed(0x9005, vendor, listOf(0L)))
            assertEquals(vendor == 0x1a98, PtpShootingSafety.isAllowed(0x9006, vendor))
            assertFalse(PtpShootingSafety.isAllowed(0x9005, vendor, listOf(1L)))
        }
        for (opcode in listOf(0x9035, 0x901b, 0x901c, 0x901d, 0x903a, 0x100b)) {
            assertFalse(PtpShootingSafety.isAllowed(opcode, 0x1003))
        }
    }
    @Test fun sonyAndFujifilmPreferStillImageAndNeverClaimAmbiguousMscInterfaces() {
        for (vendor in listOf(0x054c, 0x04cb)) {
            assertTrue(StrictCameraPtpInterfaces.applies(vendor))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 8, listOf(8)))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8)))
            assertFalse(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(6, 8)))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6, 8), 6))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6, 8), 255))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8, 255), 255))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(255), 255))
        }
    }

    @Test fun genericPtpBrandsUseOnlyStandardStillImageInterfaces() {
        // Samsung, Epson, Kodak and unprofiled PTP manufacturers can use the
        // standard Still Image interface. Their vendor-specific bulk endpoints
        // are not assumed to speak PTP without a dedicated adapter.
        for (vendor in listOf(0x04e8, 0x04b8, 0x040a, 0x1234)) {
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(6), 6))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(255), 255))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 8, listOf(8)))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8)))
            assertFalse(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(6, 8)))
            assertTrue(PtpShootingSafety.isAllowed(0x1004, vendor))
            assertTrue(PtpShootingSafety.isAllowed(0x1007, vendor, listOf(1L, 0L, 0L)))
            assertFalse(PtpShootingSafety.isAllowed(0x100e, vendor))
            assertFalse(PtpShootingSafety.isAllowed(0x9207, vendor))
        }
    }

    @Test fun panasonicAndOMNeverClaimStorageOrAmbiguousVendorInterfaces() {
        for (vendor in listOf(0x04da, 0x07b4, 0x33a2)) {
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 8, listOf(8, 255)))
            assertTrue(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8, 255)))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8, 255), 255))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8), 8))
            assertFalse(StrictCameraPtpInterfaces.storageOnly(vendor, 0, listOf(8, 6, 255)))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8, 6, 255), 6))
            assertFalse(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(8, 6, 255), 255))
            assertTrue(StrictCameraPtpInterfaces.allows(vendor, 0, listOf(255), 255))
        }
        for (other in listOf(0x04a9, 0x04b0)) {
            assertFalse(StrictCameraPtpInterfaces.storageOnly(other, 0, listOf(8, 255)))
            assertTrue(StrictCameraPtpInterfaces.allows(other, 0, listOf(8, 255), 255))
        }
    }
    @Test fun fujiOnlyRestoresBodyPriority() {
        assertTrue(PtpShootingSafety.isAllowed(0x1016, 0x04cb, listOf(0xd207L), byteArrayOf(1, 0)))
        assertFalse(PtpShootingSafety.isAllowed(0x1016, 0x04cb, listOf(0xd207L), byteArrayOf(2, 0)))
        assertFalse(PtpShootingSafety.isAllowed(0x1016, 0x04cb, listOf(0xd208L), byteArrayOf(1, 0)))
        assertFalse(PtpShootingSafety.isAllowed(0x1016, 0x04a9, listOf(0xd207L), byteArrayOf(1, 0)))
        assertFalse(PtpShootingSafety.isAllowed(0x100b, 0x04cb, listOf(1L, 0L)))
    }
    @Test fun sonyPriorityReleaseCannotEnablePCControl() {
        for (params in listOf(listOf(0xd25aL), listOf(0xd25aL, 1L))) {
            assertTrue(PtpShootingSafety.isAllowed(0x9205, 0x054c, params, byteArrayOf(0)))
            for (bytes in listOf(byteArrayOf(), byteArrayOf(1), byteArrayOf(2), byteArrayOf(0, 0))) {
                assertFalse(PtpShootingSafety.isAllowed(0x9205, 0x054c, params, bytes))
            }
            for (vendor in listOf(0, 0x04a9, 0x04b0, 0x04cb)) {
                assertFalse(PtpShootingSafety.isAllowed(0x9205, vendor, params, byteArrayOf(0)))
            }
        }
        assertFalse(PtpShootingSafety.isAllowed(0x9205, 0x054c, listOf(0xd222L), byteArrayOf(0)))
        assertFalse(PtpShootingSafety.isAllowed(0x9205, 0x054c, listOf(0xd25aL, 0L), byteArrayOf(0)))
    }
    @Test fun rejectsCrossBrandUnknownAndUnsafeModeCommands() {
        val approved = listOf(
            Triple(0x4a9, 0x9114, listOf<Long>(0x0L)),
            Triple(0x4a9, 0x9114, listOf<Long>(0x1L)),
            Triple(0x4a9, 0x9115, listOf<Long>(0x0L)),
            Triple(0x4a9, 0x9115, listOf<Long>(0x1L)),
            Triple(0x4a9, 0x9116, listOf<Long>()),
            Triple(0x4a9, 0x9127, listOf<Long>(0xd11cL)),
            Triple(0x4a9, 0x9117, listOf<Long>(0x2aL)),
            Triple(0x4a9, 0x9107, listOf<Long>()),
            Triple(0x4b0, 0x90c2, listOf<Long>(0x0L)),
            Triple(0x4b0, 0x90c7, listOf<Long>()),
            Triple(0x4b0, 0x941c, listOf<Long>()),
            Triple(0x54c, 0x9201, listOf<Long>(0x1L, 0x0L, 0x0L)),
            Triple(0x54c, 0x9201, listOf<Long>(0x2L, 0x0L, 0x0L)),
            Triple(0x54c, 0x9201, listOf<Long>(0x3L, 0x0L, 0x0L)),
            Triple(0x54c, 0x9202, listOf<Long>(0x12cL, 0x1L)),
            Triple(0x54c, 0x9202, listOf<Long>(0xc8L)),
            Triple(0x54c, 0x9209, listOf<Long>()),
            Triple(0x54c, 0x9209, listOf<Long>(0L)),
            Triple(0x54c, 0x9209, listOf<Long>(1L)),
            Triple(0x54c, 0x96fe, listOf<Long>(1L, 0xda01L, 0xda01L)),
            Triple(0x54c, 0x96fe, listOf<Long>(2L, 0xda01L, 0xda01L)),
            Triple(0x54c, 0x96fe, listOf<Long>(3L, 0xda01L, 0xda01L)),
            Triple(0x54c, 0x96fd, listOf<Long>(0xc8L)),
            Triple(0x54c, 0x96f6, listOf<Long>()),
            Triple(0x4da, 0x940a, listOf<Long>(0x8000090L)),
        )
        val vendors = listOf(0, 0x1234, 0x04a9, 0x04b0, 0x054c, 0x04cb, 0x04da, 0x33a2, 0x0a17)
        for ((vendor, opcode, params) in approved) {
            assertTrue(PtpShootingSafety.isAllowed(opcode, vendor, params))
            for (other in vendors.filter { it != vendor }) {
                assertFalse(PtpShootingSafety.isAllowed(opcode, other, params))
            }
        }
        for ((vendor, opcode, params) in listOf(
            Triple(0x4a9, 0x9114, listOf<Long>()),
            Triple(0x4a9, 0x9114, listOf<Long>(0x2L)),
            Triple(0x4a9, 0x9115, listOf<Long>(0x2L)),
            Triple(0x4a9, 0x9117, listOf<Long>(0x0L)),
            Triple(0x4a9, 0x9127, listOf<Long>(0xd1b0L)),
            Triple(0x4b0, 0x90c2, listOf<Long>(0x1L)),
            Triple(0x4b0, 0x90c2, listOf<Long>()),
            Triple(0x54c, 0x9201, listOf<Long>(0x1L, 0x1L, 0x0L)),
            Triple(0x54c, 0x9201, listOf<Long>(0x4L, 0x0L, 0x0L)),
            Triple(0x54c, 0x9202, listOf<Long>()),
            Triple(0x54c, 0x9209, listOf<Long>(0x2L)),
            Triple(0x54c, 0x96fe, listOf<Long>(0L, 0xda01L, 0xda01L)),
            Triple(0x54c, 0x96fe, listOf<Long>(4L, 0xda01L, 0xda01L)),
            Triple(0x54c, 0x96fe, listOf<Long>(1L, 0L, 0L)),
            Triple(0x54c, 0x96fd, listOf<Long>()),
            Triple(0x54c, 0x96fd, listOf<Long>(0x12cL)),
            Triple(0x54c, 0x96f6, listOf<Long>(1L)),
        )) {
            assertFalse(PtpShootingSafety.isAllowed(opcode, vendor, params))
        }
        for (vendor in vendors) {
            for (opcode in listOf(0x1002, 0x1003, 0x90c0, 0x90c1, 0x920a, 0x920b, 0x9152, 0x9999)) {
                assertFalse(PtpShootingSafety.isAllowed(opcode, vendor))
            }
            assertFalse(PtpShootingSafety.isAllowed(0x1009, vendor, outgoing = byteArrayOf(1)))
        }
    }

    @Test fun scopesVendorCommandsAndOMHandshake() {
        for (vendor in listOf(0x04da, 0x07b4, 0x33a2, 0x0a17, 0x25fb)) {
            for (opcode in listOf(0x100c, 0x100d, 0x1013, 0x1017, 0x101c,
                0x9403, 0x9404, 0x940b, 0x9412, 0x9704,
                0x9107, 0x910b, 0x9481, 0x9489, 0x948c, 0x94be)) {
                assertFalse(PtpShootingSafety.isAllowed(opcode, vendor))
            }
            assertTrue(PtpShootingSafety.isAllowed(0x1009, vendor))
            assertTrue(PtpShootingSafety.isAllowed(0x101b, vendor))
        }
        assertTrue(PtpShootingSafety.isAllowed(0x940a, 0x04da, listOf(0x08000090L)))
        assertFalse(PtpShootingSafety.isAllowed(0x940a, 0x04da))
        for (vendor in listOf(0x07b4, 0x33a2)) {
            for (value in listOf(1, 2)) {
                assertTrue(PtpShootingSafety.isAllowed(0x1016, vendor,
                    listOf(0xd052L), byteArrayOf(value.toByte(), 0)))
            }
            for (bytes in listOf(byteArrayOf(), byteArrayOf(0, 0),
                byteArrayOf(3, 0), byteArrayOf(1), byteArrayOf(1, 1), byteArrayOf(1, 0, 0))) {
                assertFalse(PtpShootingSafety.isAllowed(0x1016, vendor, listOf(0xd052L), bytes))
            }
            assertFalse(PtpShootingSafety.isAllowed(0x1016, vendor, listOf(0xd0dcL), byteArrayOf(2, 0)))
        }
        assertFalse(PtpShootingSafety.isAllowed(0x1016, 0x04da, listOf(0xd052L), byteArrayOf(1, 0)))
    }

    @Test fun vendorSafetyDenyListsAreScopedToCanonNikonSonyAndFuji() {
        val cases = mapOf(
            0x04a9 to listOf(
                0x910b, 0x910c, 0x910e, 0x910f, 0x9110, 0x9118, 0x9119,
                0x911b, 0x911c, 0x911d, 0x911e, 0x911f, 0x9121, 0x9122,
                0x9124, 0x9125, 0x9126, 0x9128, 0x9129, 0x9130, 0x9131,
                0x9133, 0x9134, 0x9137, 0x9151, 0x9201, 0x9202,
            ),
            0x04b0 to listOf(
                0x9007, 0x9008, 0x9009, 0x9010, 0x90c0, 0x90c1, 0x90c3,
                0x90c6, 0x90c9, 0x90cb, 0x90cd, 0x90ce, 0x9201, 0x9202,
                0x9204, 0x9205, 0x9206, 0x9207, 0x920a, 0x920b, 0x920c,
                0x9402, 0x9403, 0x9404, 0x9405, 0x9406, 0x940c, 0x9417,
                0x941a, 0x941b, 0x941d, 0x941e, 0x941f, 0x9420, 0x9422,
                0x9424, 0x9425, 0x9426, 0x9433, 0x9435, 0x9436,
            ),
            0x054c to listOf(0x9205, 0x9207, 0x9212, 0x96f2, 0x96f5, 0x96f8, 0x96fa),
            0x04cb to listOf(
                0x9020, 0x9021, 0x9026, 0x9027, 0x902c, 0x902d, 0x902e,
                0x9030, 0x9040, 0x9041, 0x9042,
            ),
            0x1003 to listOf(
                0x9016, 0x9017, 0x9018, 0x9019, 0x901b, 0x901c, 0x901d,
                0x9024, 0x9028, 0x902a, 0x9032, 0x9034,
            ),
        )
        for ((vendor, opcodes) in cases) {
            for (opcode in opcodes) {
                assertTrue(PtpShootingSafety.isBlocked(opcode, vendor))
                assertFalse(PtpShootingSafety.isAllowed(opcode, vendor))
            }
        }
        assertTrue(PtpShootingSafety.isBlocked(0x9206, 0x04b0))
        assertFalse(PtpShootingSafety.isBlocked(0x9206, 0x054c))
        assertFalse(PtpShootingSafety.isAllowed(0x9206, 0x054c))
        assertTrue(PtpShootingSafety.isBlocked(0x9110, 0x04a9))
        assertFalse(PtpShootingSafety.isBlocked(0x9110, 0x04da))

        assertTrue(PtpShootingSafety.isAllowed(0x90c2, 0x04b0, listOf(0L)))
        assertFalse(PtpShootingSafety.isAllowed(0x90c2, 0x04b0, listOf(1L)))
        assertTrue(PtpShootingSafety.isAllowed(0x9201, 0x054c, listOf(1L, 0L, 0L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9201, 0x04b0))
        assertTrue(PtpShootingSafety.isAllowed(0x9202, 0x054c, listOf(0xc8L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9202, 0x04b0))
        assertTrue(PtpShootingSafety.isAllowed(0x1016, 0x04cb, listOf(0xd207L), byteArrayOf(1, 0)))
        assertFalse(PtpShootingSafety.isAllowed(0x1016, 0x04cb, listOf(0xd208L), byteArrayOf(1, 0)))
    }

    @Test fun existingCanonAndNikonTetherCommandsRemainApproved() {
        val canon = listOf(
            0x9114 to listOf(1L),
            0x9114 to listOf(0L),
            0x9115 to listOf(1L),
            0x9115 to listOf(0L),
            0x9116 to emptyList(),
            0x9127 to listOf(0xd11cL),
            0x9117 to listOf(42L),
            0x9107 to emptyList(),
        )
        for ((opcode, parameters) in canon) {
            assertTrue("Canon opcode 0x${opcode.toString(16)}",
                PtpShootingSafety.isAllowed(opcode, 0x04a9, parameters))
        }

        val nikon = listOf(
            0x90c2 to listOf(0L),
            0x90c7 to emptyList(),
            0x941c to emptyList(),
        )
        for ((opcode, parameters) in nikon) {
            assertTrue("Nikon opcode 0x${opcode.toString(16)}",
                PtpShootingSafety.isAllowed(opcode, 0x04b0, parameters))
        }

        assertFalse(PtpShootingSafety.isAllowed(0x9114, 0x04a9, listOf(2L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9116, 0x04a9, listOf(1L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9127, 0x04a9, listOf(0xd11dL)))
        assertFalse(PtpShootingSafety.isAllowed(0x9117, 0x04a9, listOf(0L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9110, 0x04a9))
        assertFalse(PtpShootingSafety.isAllowed(0x90c2, 0x04b0, listOf(1L)))
        assertFalse(PtpShootingSafety.isAllowed(0x90c1, 0x04b0))
        assertFalse(PtpShootingSafety.isAllowed(0x9207, 0x04b0))
        assertFalse(PtpShootingSafety.isAllowed(0x9417, 0x04b0))
        assertFalse(PtpShootingSafety.isAllowed(0x90c2, 0x04a9, listOf(0L)))
        assertFalse(PtpShootingSafety.isAllowed(0x9114, 0x04b0, listOf(1L)))
    }

    @Test fun libgphoto2AuditClosesRemainingVendorSafetyGaps() {
        val additions = mapOf(
            0x04a9 to listOf(
                0x9002, 0x9003, 0x9004, 0x9005, 0x9008, 0x9009, 0x900a,
                0x900b, 0x900c, 0x900d, 0x9011, 0x9014, 0x9015, 0x9017,
                0x9019, 0x901a, 0x901c, 0x901f, 0x9022, 0x9023, 0x9024,
                0x9025, 0x9026, 0x9032, 0x9034, 0x9120, 0x912a, 0x912b,
                0x9138, 0x9139, 0x913a, 0x913b, 0x913c, 0x913d, 0x913e,
                0x9140, 0x9141, 0x9142, 0x9143, 0x9144, 0x9146, 0x9148,
                0x914b, 0x914c, 0x914d, 0x9150, 0x9152, 0x9154, 0x9155,
                0x9156, 0x9157, 0x9158, 0x9402,
            ),
            0x04cb to listOf(0x9028, 0x90fe),
            0x04da to listOf(
                0x9403, 0x9404, 0x9405, 0x9406, 0x940b, 0x940c, 0x940d,
                0x9410, 0x9411, 0x9412, 0x9415, 0x9416, 0x9704,
            ),
            0x07b4 to listOf(
                0x9101, 0x9103, 0x9106, 0x9107, 0x9108, 0x910b, 0x910c,
                0x9481, 0x9483, 0x9487, 0x9488, 0x948c, 0x948d, 0x94a1,
                0x94ba, 0x94bf, 0x94c1, 0x94c3, 0x9402, 0x9501,
            ),
            0x33a2 to listOf(
                0x9101, 0x9103, 0x9106, 0x9107, 0x9108, 0x910b, 0x910c,
                0x9481, 0x9483, 0x9487, 0x9488, 0x948c, 0x948d, 0x94a1,
                0x94ba, 0x94bf, 0x94c1, 0x94c3, 0x9402, 0x9501,
            ),
            0x1a98 to listOf(
                0x9001, 0x9004, 0x900a, 0x900b, 0x900d, 0x900f,
                0x9016, 0x9019, 0x901a, 0x901b,
                0x901c, 0x901d, 0x901e, 0x9021, 0x9022, 0x9024, 0x9030,
                0x9031, 0x9036, 0x9100, 0x9101, 0x9102, 0x9103, 0x9104,
                0x910a, 0x910b, 0x910c, 0x910d, 0x9110, 0x9112, 0x9113,
                0x9114, 0x9115,
            ),
            0x1003 to listOf(
                0x902f, 0x9035, 0x9038, 0x9401, 0x9402, 0x9404, 0x9411,
                0x9412, 0x9413, 0x9414, 0x9421, 0x9422, 0x9423, 0x9424,
                0x9431, 0x9433,
            ),
        )
        for ((vendor, opcodes) in additions) {
            for (opcode in opcodes) {
                assertTrue(
                    "VID 0x${vendor.toString(16)} opcode 0x${opcode.toString(16)}",
                    PtpShootingSafety.isBlocked(opcode, vendor),
                )
                assertFalse(PtpShootingSafety.isAllowed(opcode, vendor))
            }
        }

        assertTrue(PtpShootingSafety.isBlocked(0x9402, 0x04a9))
        assertTrue(PtpShootingSafety.isBlocked(0x9402, 0x04b0))
        assertTrue(PtpShootingSafety.isBlocked(0x9402, 0x07b4))
        assertTrue(PtpShootingSafety.isBlocked(0x9402, 0x1003))
        assertFalse(PtpShootingSafety.isBlocked(0x9402, 0x04da))
        assertFalse(PtpShootingSafety.isAllowed(0x9402, 0x04da))
        assertTrue(PtpShootingSafety.isBlocked(0x9005, 0x04a9))
        assertFalse(PtpShootingSafety.isBlocked(0x9005, 0x1a98))
        assertTrue(PtpShootingSafety.isBlocked(0x9035, 0x1003))
        assertFalse(PtpShootingSafety.isBlocked(0x9035, 0x04a9))
        assertTrue(PtpShootingSafety.isBlocked(0x9101, 0x07b4))
        assertFalse(PtpShootingSafety.isBlocked(0x9101, 0x04a9))

        assertTrue(PtpShootingSafety.isAllowed(0x9005, 0x1a98, listOf(0L)))
        assertTrue(PtpShootingSafety.isAllowed(0x9006, 0x1a98))
        assertTrue(PtpShootingSafety.isAllowed(0x1016, 0x07b4,
            listOf(0xd052L), byteArrayOf(1, 0)))
        assertTrue(PtpShootingSafety.isAllowed(0x1016, 0x33a2,
            listOf(0xd052L), byteArrayOf(2, 0)))
        assertTrue(PtpShootingSafety.isAllowed(0x940a, 0x04da, listOf(0x08000090L)))
        for (vendor in listOf(0x0a17, 0x05ca, 0x25fb, 0x2756, 0x22db, 0xffff)) {
            assertFalse(PtpShootingSafety.isAllowed(0x9035, vendor))
        }
        assertFalse(PtpShootingSafety.isAllowed(0x9035, 0x1003))
    }

    @Test fun blocksRemoteShutterUiLockAndDeletion() {
        for (opcode in listOf(
            0x100b, 0x100e, 0x100f, 0x1010, 0x100c, 0x100d,
            0x1011, 0x1012, 0x1013, 0x1016, 0x1017, 0x1018,
            0x1019, 0x101a, 0x101c,
        )) {
            try {
                PtpShootingSafety.requirePassive(opcode)
                fail("Expected opcode $opcode to be blocked")
            } catch (error: PtpWireException) {
                assertEquals("PTP_SHOOTING_COMMAND_BLOCKED", error.code)
            }
        }
    }

    @Test fun allowsReadOnlyTetherProtocolAndCameraPriorityCommands() {
        for (opcode in listOf(
            0x1001, 0x1004, 0x1007, 0x1008, 0x1009, 0x101b,
        )) {
            PtpShootingSafety.requirePassive(opcode)
        }
    }
}
