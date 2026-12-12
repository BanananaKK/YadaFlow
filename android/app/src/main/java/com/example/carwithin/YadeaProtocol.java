package com.example.carwithin;

import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.Calendar;
import java.util.function.Consumer;
import java.util.function.IntSupplier;

/** Android port of the Yadea Dash wire format, based on the YuRong protocol work. */
final class YadeaProtocol {
    static final int CONTROL_PORT = 8888;
    static final int IMAGE_PORT = 8889;
    static final int CHUNK_SIZE = 1434;
    static final int MAX_JPEG = 81920;
    static final int NAV_REPLY = 0x20;
    record Control(int type, byte[] payload) {}

    private YadeaProtocol() {}

    static byte[] frame(int type, byte[] payload) {
        ByteBuffer out = ByteBuffer.allocate(15 + payload.length);
        out.put((byte) 0x59).put((byte) 0x44).put((byte) 0x3c).putInt(8 + payload.length);
        out.put((byte) type).putInt(payload.length).put(payload);
        int checksum = 0;
        for (int i = 2; i < out.position(); i++) checksum += out.array()[i] & 255;
        out.put((byte) checksum).put((byte) 0x4b).put((byte) 0x4a);
        return out.array();
    }

    static byte[] startup() {
        byte[] heartbeat = heartbeat(), start = start();
        byte[] startup = Arrays.copyOf(heartbeat, heartbeat.length + start.length);
        System.arraycopy(start, 0, startup, heartbeat.length, start.length);
        return startup;
    }

    static byte[] start() {
        return frame(0x10, new byte[]{5, (byte) 0x9a, (byte) 0xf0, -1, 0, 0, 5, (byte) 0x9a});
    }

    static byte[] end() {
        return frame(0x13, new byte[0]);
    }

    static byte[] heartbeat() {
        Calendar now = Calendar.getInstance();
        return frame(0x1f, new byte[]{(byte) (now.get(Calendar.YEAR) % 100),
            (byte) (now.get(Calendar.MONTH) + 1), (byte) now.get(Calendar.DAY_OF_MONTH),
            (byte) now.get(Calendar.HOUR_OF_DAY), (byte) now.get(Calendar.MINUTE),
            (byte) now.get(Calendar.SECOND), -1, -1});
    }

    static void image(byte[] jpeg, int sequence, IntSupplier timestamp, Consumer<byte[]> send) {
        if (jpeg.length == 0 || jpeg.length > MAX_JPEG) throw new IllegalArgumentException("Invalid Yadea JPEG length");
        int crc = crc16(jpeg);
        for (int offset = 0; offset < jpeg.length; offset += CHUNK_SIZE) {
            int length = Math.min(CHUNK_SIZE, jpeg.length - offset);
            ByteBuffer payload = ByteBuffer.allocate(20 + length);
            payload.put((byte) crc).put((byte) (crc >>> 8)).putShort((short) length)
                .putInt(sequence).putInt(jpeg.length).putInt(offset).putInt(timestamp.getAsInt()).put(jpeg, offset, length);
            send.accept(frame(0x1a, payload.array()));
        }
    }

    static int crc16(byte[] bytes) {
        int crc = 0xffff;
        for (byte value : bytes) {
            crc ^= value & 255;
            for (int bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) == 0 ? 0 : 0xa001);
        }
        return crc;
    }

    static final class Reader {
        private byte[] pending = new byte[0];

        void accept(byte[] chunk, int length, Consumer<Control> receive) {
            int previous = pending.length;
            pending = Arrays.copyOf(pending, previous + length);
            System.arraycopy(chunk, 0, pending, previous, length);
            ByteBuffer data = ByteBuffer.wrap(pending);
            int offset = 0;
            while (offset + 1 < pending.length) {
                if (pending[offset] != 0x59 || pending[offset + 1] != 0x44) {
                    offset++;
                    continue;
                }
                if (pending.length - offset < 12) break;
                int declared = data.getInt(offset + 3);
                if (declared < 6 || declared > 65536) {
                    offset++;
                    continue;
                }
                int next = offset + declared + 7;
                if (next - offset < 15 || !hasTail(next)) {
                    // Some observed instrument responses use a two-byte length adjustment.
                    next += 2;
                    if (next > pending.length) break;
                    if (!hasTail(next)) {
                        offset++;
                        continue;
                    }
                }
                int payloadLength = data.getInt(offset + 8);
                if (payloadLength >= 0 && payloadLength <= next - offset - 15) {
                    byte[] payload = Arrays.copyOfRange(pending, offset + 12, offset + 12 + payloadLength);
                    receive.accept(new Control(pending[offset + 7] & 255, payload));
                }
                offset = next;
            }
            pending = Arrays.copyOfRange(pending, offset, pending.length);
        }

        private boolean hasTail(int end) {
            return end <= pending.length && pending[end - 2] == 0x4b && pending[end - 1] == 0x4a;
        }
    }
}
