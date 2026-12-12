package com.example.carwithin;

import static org.junit.Assert.*;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.Test;

public class YadeaProtocolTest {
    @Test public void startupKeepsHeartbeatAndNavStartInTheSameWrite() {
        byte[] startup = YadeaProtocol.startup();
        List<YadeaProtocol.Control> controls = new ArrayList<>();
        new YadeaProtocol.Reader().accept(startup, startup.length, controls::add);
        assertEquals(2, controls.size());
        assertEquals(0x1f, controls.get(0).type());
        assertEquals(0x10, controls.get(1).type());
    }

    @Test public void navigationRequestMatchesVerifiedWireFormat() {
        byte[] start = YadeaProtocol.start();
        assertEquals(23, start.length);
        assertArrayEquals(new byte[]{0x59, 0x44, 0x3c, 0, 0, 0, 16, 16, 0, 0, 0, 8,
            5, (byte) 0x9a, (byte) 0xf0, -1, 0, 0, 5, (byte) 0x9a, (byte) 0x91, 0x4b, 0x4a}, start);
    }

    @Test public void navigationEndMatchesFiveInchCapture() {
        assertArrayEquals(new byte[]{0x59, 0x44, 0x3c, 0, 0, 0, 8, 0x13, 0, 0, 0, 0,
            0x57, 0x4b, 0x4a}, YadeaProtocol.end());
    }

    @Test public void parsesSplitAndCoalescedControlPackets() {
        byte[] payload = {3, 32, 1, (byte) 128, 0, 0x0f, 2, 10};
        byte[] reply = {0x59, 0x44, 0x4c, 0, 0, 0, 0x10, 0x20, 0, 0, 0, 8,
            3, 32, 1, (byte) 128, 0, 0x0f, 2, 10, 0x43, 0x4b, 0x4a};
        byte[] end = {0x59, 0x44, 0x4c, 0, 0, 0, 8, 0x23, 0, 0, 0, 0,
            0x77, 0x4b, 0x4a};
        YadeaProtocol.Reader reader = new YadeaProtocol.Reader();
        List<YadeaProtocol.Control> controls = new ArrayList<>();
        reader.accept(new byte[]{9, 8, 0x59}, 3, controls::add);
        reader.accept(Arrays.copyOfRange(reply, 1, 11), 10, controls::add);
        assertTrue(controls.isEmpty());
        byte[] tail = ByteBuffer.allocate(reply.length - 11 + end.length)
            .put(reply, 11, reply.length - 11).put(end).array();
        reader.accept(tail, tail.length, controls::add);
        assertEquals(2, controls.size());
        assertEquals(0x20, controls.get(0).type());
        assertArrayEquals(payload, controls.get(0).payload());
        assertEquals(0x23, controls.get(1).type());
    }

    @Test public void fragmentsJpegWithSharedCrcAndPerPacketOffset() {
        assertEquals(0x4b37, YadeaProtocol.crc16("123456789".getBytes(StandardCharsets.US_ASCII)));
        byte[] jpeg = new byte[1600];
        Arrays.fill(jpeg, (byte) 3);
        List<byte[]> packets = new ArrayList<>();
        AtomicInteger timestamp = new AtomicInteger(17);
        YadeaProtocol.image(jpeg, 16, timestamp::getAndIncrement, packets::add);
        assertEquals(2, packets.size());
        ByteBuffer first = ByteBuffer.wrap(packets.get(0));
        ByteBuffer second = ByteBuffer.wrap(packets.get(1));
        assertEquals(0x1a, first.get(7));
        assertEquals(0x1a, second.get(7));
        assertEquals(first.getShort(12), second.getShort(12));
        assertEquals(1434, first.getShort(14));
        assertEquals(166, second.getShort(14));
        assertEquals(16, first.getInt(16));
        assertEquals(1600, second.getInt(20));
        assertEquals(1434, second.getInt(24));
        assertEquals(17, first.getInt(28));
        assertEquals(18, second.getInt(28));
    }
}
