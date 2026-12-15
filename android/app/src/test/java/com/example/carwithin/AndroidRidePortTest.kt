package com.example.carwithin

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.EOFException
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.Proxy
import java.net.SocketException
import java.net.URL
import java.util.concurrent.atomic.AtomicLong

class AndroidRidePortTest {
    @Test fun yadeaViewportPreservesAspectRatioWithoutStretching() {
        val exact = yadeaViewport(800, 384, 800, 384)
        assertEquals(1f, exact.scale, 0.0001f)
        assertEquals(0f, exact.offsetX, 0.0001f)
        assertEquals(0f, exact.offsetY, 0.0001f)

        val taller = yadeaViewport(800, 480, 800, 384)
        assertEquals(1f, taller.scale, 0.0001f)
        assertEquals(0f, taller.offsetX, 0.0001f)
        assertEquals(48f, taller.offsetY, 0.0001f)

        val wider = yadeaViewport(1024, 480, 800, 384)
        assertEquals(1.25f, wider.scale, 0.0001f)
        assertEquals(12f, wider.offsetX, 0.0001f)
        assertEquals(0f, wider.offsetY, 0.0001f)

        val yadea6Profile = StreamProfile.yadea6()
        assertEquals(960, yadea6Profile.width())
        assertEquals(384, yadea6Profile.height())

        val yadea7Profile = StreamProfile.yadea7()
        assertEquals(1024, yadea7Profile.width())
        assertEquals(448, yadea7Profile.height())
        val exact7 = yadeaViewport(1024, 448, yadea7Profile.width(), yadea7Profile.height())
        assertEquals(1f, exact7.scale, 0.0001f)
        assertEquals(0f, exact7.offsetX, 0.0001f)
        assertEquals(0f, exact7.offsetY, 0.0001f)
    }

    @Test fun fiveInchCarLifeRequestsNativeCanvasWithOrWithoutSavedMargins() {
        val model = InstrumentModel.YADEA
        assertEquals(800 to 384, model.carLifeCanvas(model.defaultDisplayArea))
        assertEquals(800 to 384, model.carLifeCanvas(OutputDisplayArea(left = 9, top = 24, bottom = 32)))
        val sixInch = InstrumentModel.YADEA_6
        assertEquals(936 to 368, sixInch.carLifeCanvas(sixInch.defaultDisplayArea))
        assertEquals(934 to 366,
            sixInch.carLifeCanvas(sixInch.defaultDisplayArea.copy(left = 13, top = 9)))
    }

    @Test fun negotiatedWideRideOutputSelectsTheMatchingLayoutWithFiveInchSelected() {
        val fiveInch = MirrorSession.FrameSource { _, _, _ -> false }
        val sixInch = MirrorSession.FrameSource { _, _, _ -> false }
        val sevenInch = MirrorSession.FrameSource { _, _, _ -> false }
        val source = InstrumentRideFrameSource(InstrumentModel.YADEA, mapOf(
            InstrumentModel.YADEA to fiveInch,
            InstrumentModel.YADEA_6 to sixInch,
            InstrumentModel.YADEA_7 to sevenInch,
        ))

        assertSame(sixInch, source.forNegotiatedSize(960, 384))
        assertSame(sevenInch, source.forNegotiatedSize(1024, 448))
        assertNull(source.forNegotiatedSize(800, 384))
        assertNull(source.forNegotiatedSize(1024, 480))
    }

    @Test fun fourThreeInchModelUsesYadeaJpegAt480By272() {
        val model = InstrumentModel.YADEA_43
        val profile = model.profile
        assertTrue(model in InstrumentModel.entries)
        assertEquals("4.3 寸", model.title.substringBefore('·'))
        assertEquals(480, profile.width())
        assertEquals(272, profile.height())
        assertEquals(10, profile.fps())
        assertEquals(StreamProfile.Codec.JPEG, profile.codec())
        assertEquals(StreamProfile.Transport.YADEA_UDP, profile.transport())
        assertEquals(480, model.defaultDisplayArea.contentWidth(profile.width()))
        assertEquals(272, model.defaultDisplayArea.contentHeight(profile.height()))
        val viewport = yadeaViewport(480, 272, profile.width(), profile.height())
        assertEquals(YadeaViewport(1f, 0f, 0f), viewport)
    }

    @Test fun sixInchDisplayAreaReservesStatusBarsAndFitsCarLife() {
        val model = InstrumentModel.YADEA_6
        val profile = model.profile
        val area = OutputDisplayArea.decode(null, model.defaultDisplayArea)
        assertEquals(OutputDisplayArea(left = 12, right = 12, top = 8, bottom = 8), area)
        val width = area.contentWidth(profile.width())
        val height = area.contentHeight(profile.height())
        assertEquals(936, width)
        assertEquals(368, height)
        assertArrayEquals(floatArrayOf(0f, 0f, 936f, 368f),
            profile.rect(936, 368, width, height, StreamProfile.Scale.FIT), 0.01f)
        assertArrayEquals(floatArrayOf(142.93f, 0f, 793.07f, 368f),
            profile.rect(848, 480, width, height, StreamProfile.Scale.FIT), 0.01f)
        assertEquals(OutputDisplayArea(top = 32, bottom = 64),
            OutputDisplayArea.decode("0,0,32,64", model.defaultDisplayArea))
        assertEquals(OutputDisplayArea(), InstrumentModel.YADEA.defaultDisplayArea)
        assertEquals(OutputDisplayArea(), InstrumentModel.YADEA_7.defaultDisplayArea)
    }

    @Test fun yadeaSendsAnImmediateHeartbeatBetweenTheReplyAndFirstFrame() {
        val timing = YadeaSessionTiming(1000L)
        assertFalse(timing.canSendFrame(1120L))
        assertFalse(timing.takeHeartbeat(1120L))

        timing.beginOutput(1120L)
        assertTrue(timing.canSendFrame(1120L))
        assertTrue(timing.takeHeartbeat(1120L))

        timing.beginOutput(1200L)
        assertFalse(timing.takeHeartbeat(1200L))
        assertTrue(timing.takeHeartbeat(2120L))
    }

    @Test fun yadeaRecoversFromNetworkErrorsAfterOutputBecomesStable() {
        val timing = YadeaSessionTiming(1000L)
        val networkError = SocketException("Network changed")
        timing.beginOutput(1120L)
        assertFalse(timing.canReconnect(networkError, 25000L))
        timing.frameSent(1140L)
        timing.frameSent(1740L)

        assertFalse(timing.canReconnect(networkError, 1740L))
        assertTrue(timing.canReconnect(networkError, 4140L))
    }

    @Test fun yadeaDoesNotReclaimProjectionAfterTheInstrumentClosesTheConnection() {
        val timing = YadeaSessionTiming(1000L)
        timing.beginOutput(1120L)
        timing.frameSent(1140L)

        assertFalse(timing.canReconnect(EOFException(), 1740L))
        assertFalse(timing.canReconnect(EOFException(), 12000L))
    }

    @Test fun yadeaStillSendsAHeartbeatWhenItFallsBackToDefaultDimensions() {
        val timing = YadeaSessionTiming(1000L)
        assertTrue(timing.takeHeartbeat(4600L))
        assertFalse(timing.canSendFrame(4999L))
        assertTrue(timing.canSendFrame(5000L))
        assertTrue(timing.takeHeartbeat(5000L))
    }

    @Test fun browserUsesAnAvailablePortWhenItsPreferredPortIsBusy() {
        val local = InetAddress.getByName("127.0.0.1") as Inet4Address
        java.net.ServerSocket(0, 1, local).use { occupied ->
            BrowserFrameServer(local, "/test", port = occupied.localPort, fallbackPort = 0).use { server ->
                assertTrue(server.port > 0)
                assertTrue(server.port != occupied.localPort)
                assertEquals(server.port, URL(server.url).port)
                val request = URL(server.url).openConnection(Proxy.NO_PROXY) as HttpURLConnection
                try {
                    assertEquals(200, request.responseCode)
                } finally {
                    request.disconnect()
                }
            }
        }
    }

    @Test fun measuresAccelerationOnlyAfterAStandingStart() {
        val saved = mutableMapOf<Int, Double>()
        val timer = RideAcceleration(emptyMap()) { target, time -> saved[target] = time }
        timer.sample(23f, 500)
        timer.sample(31f, 700)
        assertTrue(saved.isEmpty())
        timer.sample(0f, 1000)
        timer.sample(10f, 2000)
        timer.sample(50f, 4000)
        val readings = timer.readings(4000)
        assertEquals(listOf(2.0, 2.5, 3.0), readings.map { it.seconds })
        assertFalse(readings.any { it.running })
        assertEquals(mapOf(30 to 2.0, 40 to 2.5, 50 to 3.0), saved)
    }

    @Test fun staleGpsDoesNotCompleteAcceleration() {
        val timer = RideAcceleration(emptyMap()) { _, _ -> error("Stale samples must not produce a best time.") }
        timer.sample(0f, 1000)
        timer.sample(9f, 1500)
        assertTrue(timer.readings(2000).all { it.running })
        assertTrue(timer.readings(7000).all { it.seconds == null })
        timer.sample(48f, 7100)
        assertTrue(timer.readings(7100).all { it.seconds == null })
    }

    @Test fun routeSnapsToLocalSegmentAndReturnsTheUpcomingTurn() {
        val start = RideCoordinate(113.0, 23.0)
        val corner = RideCoordinate(113.0, 23.001)
        val destination = RideCoordinate(113.002, 23.001)
        val route = RideRoute(listOf(
            RideRouteStep(listOf(start, corner), RideTurn.RIGHT, "示例路"),
            RideRouteStep(listOf(corner, destination), null, "终点路"),
        ))
        val (progress, separation) = route.nearest(RideCoordinate(113.0, 23.0005), 0.0)
            ?: error("Rider should match the first segment.")
        assertEquals(55.6, progress, 0.2)
        assertEquals(0.0, separation, 0.01)
        val cue = route.cue(progress, "终点")
        assertEquals(RideTurn.RIGHT, cue.turn)
        assertEquals("示例路", cue.road)
        assertEquals(56, cue.distanceMeters)
        assertTrue(cue.upcoming.size >= 2)
        val distant = route.nearest(destination, 0.0)
        assertTrue(distant == null || (distant.first <= 120 && distant.second > 100))
    }

    @Test fun sensorSpeedRespectsBearingAndExpires() {
        val estimator = RideSpeedEstimator()
        estimator.fix(8f, 0f, 1000)
        estimator.motion(0f, 2f, 1100, 800)
        assertEquals(8.2f, estimator.speed(1100, 800)!!, 0.01f)
        assertNull(estimator.speed(2000, 800))
        estimator.fix(8f, 90f, 2100)
        estimator.motion(0f, 2f, 2200, 800)
        assertEquals(8f, estimator.speed(2200, 800)!!, 0.01f)
        estimator.fix(8f, null, 2300)
        assertNull(estimator.speed(2301, 800))
    }

    @Test fun bmsReadsTheRecordedFrameAtEveryFragmentBoundary() {
        val fixture = "7E A1 11 00 00 A8 01 03 04 14 00 00 00 00 00 00 00 00 01 00 80 05 00 00 00 00 00 00 00 00 00 00 00 00\nAB 10 AF 10 AB 10 AB 10 AB 10 B0 10 AD 10 AF 10 AC 10 AB 10 AB 10 AB 10 AE 10 AB 10 AA 10 AB 10 AB 10 AB 10 AB 10\nAD 10 17 00 17 00 17 00 16 00 17 00 17 00\n58 21 01 00 64 00 64 00 01 01 00 00 40 3E BC 06 79 33 BC 06 A8 CE 46 00 08 00 00 00 FB EF 1D 02 00 00 00 00\nB0 10 06 00 AA 10 0F 00 06 00 AC 10 00 00 7C 00 78 00 A8 02 F1 FA EF 7D 42 00 61 1F 4B 00 9F 86 0B 00 03 8B 0F 00\n00 00 00 00 AD 13 00 00 00 00 58 29 01 00 1A 6A AA 55"
            .split(Regex("\\s+")).map { it.toInt(16).toByte() }.toByteArray()
        for (split in 0..fixture.size) {
            val reader = AntBmsProtocol()
            val sample = (reader.push(fixture.copyOfRange(0, split)) +
                reader.push(fixture.copyOfRange(split, fixture.size))).single()
            assertEquals(85.36, sample.volts!!, 0.001)
            assertEquals(0.1, sample.amps!!, 0.001)
            assertEquals(8, sample.power)
            assertEquals(100, sample.percent)
            assertEquals(23.0, sample.temperature!!, 0.001)
            assertEquals(0.006, sample.cellDelta!!, 0.0001)
            assertTrue(sample.hasAlarm)
        }
        val corrupt = fixture.clone()
        corrupt[40] = (corrupt[40].toInt() xor 1).toByte()
        assertTrue(AntBmsProtocol().push(corrupt).isEmpty())
    }

    @Test fun browserPublishesFramesAtTheSessionAddress() {
        val local = InetAddress.getByName("127.0.0.1") as Inet4Address
        assertEquals(9888, BrowserFrameServer.DEFAULT_PORT)
        val clock = AtomicLong(1000L)
        fun get(url: String): Pair<Int, ByteArray> {
            val request = URL(url).openConnection(Proxy.NO_PROXY) as HttpURLConnection
            try {
                request.connectTimeout = 1000
                request.readTimeout = 2000
                val code = request.responseCode
                return code to if (code == 200) request.inputStream.use { it.readBytes() } else byteArrayOf()
            } finally {
                request.disconnect()
            }
        }
        val path = "/test-session"
        val url = BrowserFrameServer(local, path, port = 0, clock = clock::get).use { server ->
            val (pageStatus, page) = get(server.url)
            assertEquals(200, pageStatus)
            val html = page.toString(Charsets.UTF_8)
            assertTrue(html.contains("id=\"size-settings\""))
            assertTrue(html.contains("value=\"480x272\""))
            assertTrue(html.contains("id=\"reset-size\""))
            assertEquals(404, get(URL(URL(server.url), "/").toString()).first)
            assertEquals(0, server.viewerCount())
            assertFalse(server.hasFrame())
            assertEquals(503, get(server.url + "frame.jpg?viewer=first").first)
            assertEquals(1, server.viewerCount())
            val frame = byteArrayOf(-1, -40, -1, -39)
            server.publish(frame)
            assertTrue(server.hasFrame())
            val (status, data) = get(server.url + "frame.jpg?viewer=first")
            assertEquals(200, status)
            assertArrayEquals(frame, data)
            assertEquals(1, server.viewerCount())
            clock.set(2000L)
            assertEquals(200, get(server.url + "frame.jpg?viewer=second").first)
            assertEquals(2, server.viewerCount())
            clock.set(4000L)
            assertEquals(1, server.viewerCount())
            clock.set(5000L)
            assertEquals(0, server.viewerCount())
            server.url
        }
        BrowserFrameServer(local, path, port = URL(url).port).use { server ->
            assertEquals(url, server.url)
            assertEquals(503, get(url + "frame.jpg?viewer=first").first)
            val newFrame = byteArrayOf(-1, -40, 7, -1, -39)
            server.publish(newFrame)
            assertArrayEquals(newFrame, get(url + "frame.jpg?viewer=first").second)
        }
    }

    @Test fun amapWebKeyValidationTrimsAndRejectsInvalidKeys() {
        val exact = validateAmapWebKey("  0123456789abcdefABCDEF0123456789  ")
        assertTrue(exact.valid)
        assertEquals("0123456789abcdefABCDEF0123456789", exact.normalized)
        assertNull(exact.error)

        assertFalse(validateAmapWebKey("").valid)
        assertFalse(validateAmapWebKey("12345").valid)
        assertFalse(validateAmapWebKey("0123456789abcdefABCDEF012345678900").valid)
        assertFalse(validateAmapWebKey("0123456789abcdefABCDEF012345678Z").valid)
    }

    @Test fun homeStageTracksFourStepInstrumentAndBrowserFlow() {
        assertEquals(HomeStage.DISCONNECTED, resolveHomeStage(ProjectionState()))
        assertEquals(HomeStage.READY_TO_HANDSHAKE, resolveHomeStage(ProjectionState(yadeaWifiDetected = true)))
        assertEquals(HomeStage.CONNECTED, resolveHomeStage(ProjectionState(connected = true, yadeaWifiDetected = true)))
        assertEquals(HomeStage.CASTING, resolveHomeStage(ProjectionState(connected = true, outputRunning = true)))

        assertEquals(HomeStage.DISCONNECTED, resolveHomeStage(ProjectionState(destination = OutputDestination.BROWSER)))
        assertEquals(HomeStage.CONNECTED, resolveHomeStage(ProjectionState(destination = OutputDestination.BROWSER, browserIp = "192.168.1.5")))
        assertEquals(HomeStage.CASTING, resolveHomeStage(ProjectionState(destination = OutputDestination.BROWSER, browserIp = "192.168.1.5", browserUrl = "http://192.168.1.5:9888/x")))
    }
}
