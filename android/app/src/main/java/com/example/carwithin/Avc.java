package com.example.carwithin;

import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;

public final class Avc {
    private Avc() {}
    private static final byte[] START_CODE = {0, 0, 0, 1};

    /** Normalizes start-code and length-prefixed AVC packets to Annex B. */
    public static byte[] annexB(byte[] bytes) {
        if (bytes.length == 0) return bytes;
        // A four-byte length in 256..511 can begin with the three-byte Annex B prefix.
        if (startLength(bytes, 0) == 4 && validNalHeader(bytes, 4)) return bytes.clone();
        byte[] converted = lengthPrefixed(bytes, 4);
        if (converted != null) return converted;

        int offset = 0;
        while (offset < bytes.length && bytes[offset] == 0) {
            int prefix = startLength(bytes, offset);
            if (prefix != 0 && validNalHeader(bytes, offset + prefix)) {
                return java.util.Arrays.copyOfRange(bytes, offset, bytes.length);
            }
            offset++;
        }

        converted = lengthPrefixed(bytes, 2);
        if (converted != null) return converted;
        converted = lengthPrefixed(bytes, 1);
        if (converted != null) return converted;
        throw new IllegalArgumentException("未知 H.264 封装");
    }

    private static byte[] lengthPrefixed(byte[] bytes, int prefix) {
        ByteArrayOutputStream out = null;
        int at = 0;
        while (at < bytes.length) {
            if (bytes.length - at <= prefix) return null;
            long length = 0;
            for (int b = 0; b < prefix; b++) length = (length << 8) | (bytes[at++] & 0xffL);
            if (length <= 0 || length > bytes.length - at || !validNalHeader(bytes, at)) return null;
            if (out == null) out = new ByteArrayOutputStream(bytes.length);
            out.write(START_CODE, 0, START_CODE.length);
            out.write(bytes, at, (int) length);
            at += (int) length;
        }
        return out == null ? null : out.toByteArray();
    }

    private static boolean validNalHeader(byte[] bytes, int at) {
        if (at >= bytes.length) return false;
        int header = bytes[at] & 0xff;
        int type = header & 31;
        return (header & 0x80) == 0 && type >= 1 && type <= 23;
    }

    public static byte[] bytes(ByteBuffer b) {ByteBuffer c=b.duplicate();byte[] out=new byte[c.remaining()];c.get(out);return out;}
    public static boolean hasNal(byte[] b,int type) {
        for(int i=0;i<b.length-3;i++) {
            int n=startLength(b,i);
            if(n>0 && i+n<b.length && (b[i+n]&31)==type)return true;
        }
        return false;
    }
    public static byte[] join(byte[] a,byte[] b) {
        byte[] c=new byte[a.length+b.length];System.arraycopy(a,0,c,0,a.length);System.arraycopy(b,0,c,a.length,b.length);return c;
    }
    public static byte[] parameterSet(byte[] data, int type) {
        for (int i = 0; i < data.length - 3; i++) {
            int prefix = startLength(data, i);
            if (prefix == 0 || i + prefix >= data.length || (data[i + prefix] & 31) != type) continue;
            int end = i + prefix + 1;
            while (end < data.length && startLength(data, end) == 0) end++;
            return java.util.Arrays.copyOfRange(data, i, end);
        }
        return null;
    }
    private static int startLength(byte[] b,int i) {
        if(i+2<b.length && b[i]==0 && b[i+1]==0) {
            if(b[i+2]==1)return 3;
            if(i+3<b.length && b[i+2]==0 && b[i+3]==1)return 4;
        }
        return 0;
    }
}
