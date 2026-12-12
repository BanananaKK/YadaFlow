package com.example.carwithin;

import org.junit.Test;
import java.util.*;
import static org.junit.Assert.*;

public class ProtocolTest {
    @Test public void avccConvertsToAnnexBAndFindsNalTypes() {
        byte[] b=Avc.annexB(new byte[]{0,0,0,2,0x67,0x42,0,0,0,1,0x68});
        assertArrayEquals(new byte[]{0,0,0,1,0x67,0x42,0,0,0,1,0x68},b);
        assertTrue(Avc.hasNal(b,7));assertTrue(Avc.hasNal(b,8));assertFalse(Avc.hasNal(b,5));
        assertArrayEquals(b,Avc.annexB(b));
    }
    @Test(expected=IllegalArgumentException.class) public void malformedAvccIsRejected() {Avc.annexB(new byte[]{0,0,0,12,0x65});}
    @Test public void acceptsShortAvcLengthPrefixes() {
        byte[] expected = {0,0,0,1,0x67,0x42,0,0,0,1,0x65,0x11};
        assertArrayEquals(expected, Avc.annexB(new byte[]{0,2,0x67,0x42,0,2,0x65,0x11}));
        assertArrayEquals(expected, Avc.annexB(new byte[]{2,0x67,0x42,2,0x65,0x11}));
    }
    @Test public void largeAvcLengthIsNotMistakenForAnAnnexBPrefix() {
        byte[] packet = new byte[4 + 296];
        packet[2] = 1;
        packet[3] = 0x28;
        packet[4] = 0x65;
        byte[] expected = packet.clone();
        expected[2] = 0;
        expected[3] = 1;
        assertArrayEquals(expected, Avc.annexB(packet));
    }
    @Test public void exactIdentityRequired() {
        Target t=new Target("DIRECT-9c4hTest","02:00:00:00:00:AB");
        assertTrue(t.matches("DIRECT-9c4hTest","02:00:00:00:00:ab"));
        assertFalse(t.matches("DIRECT-9c4hTest-other","02:00:00:00:00:ab"));
        assertFalse(t.matches("DIRECT-9c4hTest","02:00:00:00:00:ac"));
        assertTrue(t.matchesOwner("other","DIRECT-9c4hTest","02:00:00:00:00:ab"));
        assertFalse(t.matchesOwner("other","DIRECT-9c4hTest","02:00:00:00:00:ac"));
    }
}
