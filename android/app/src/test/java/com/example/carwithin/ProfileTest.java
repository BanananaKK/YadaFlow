package com.example.carwithin;
import org.junit.Test;
import static org.junit.Assert.*;

public class ProfileTest {
    @Test public void transportSurvivesEncodeRoundTripAndLegacyConfigsStayDirect() {
        StreamProfile yadea=StreamProfile.yadea5();
        assertEquals(yadea,StreamProfile.decode(yadea.encode()));
        assertEquals(StreamProfile.Transport.DIRECT,StreamProfile.decode("848,480,20,2000000,0,0").transport());
        assertEquals(StreamProfile.Transport.DIRECT,StreamProfile.decode("848,480,20,2000000,0,0,0,80").transport());
    }

    @Test public void h264LevelAccountsForFrameRateAndMacroblockPadding() {
        assertFalse(StreamProfile.defaults().requiresLevel4());
        assertEquals(30,StreamProfile.defaults().avcLevel());
        assertEquals(30,new StreamProfile(848,480,20,1500000,0,StreamProfile.Scale.FIT).avcLevel());
        assertEquals(31,new StreamProfile(848,480,30,1500000,0,StreamProfile.Scale.FIT).avcLevel());
        assertTrue(new StreamProfile(1920,1080,20,3000000,0,StreamProfile.Scale.FIT).requiresLevel4());
    }
    @Test public void portraitFitsWithoutStretching() {
        assertArrayEquals(new float[]{264,0,584,480},StreamProfile.defaults().rect(640,960),.01f);
    }
    @Test public void cropFillsAndExtendsPastBounds() {
        StreamProfile p=new StreamProfile(848,480,20,1500000,0,StreamProfile.Scale.CROP);
        assertArrayEquals(new float[]{0,-396,848,876},p.rect(640,960),.01f);
    }
    @Test public void rotationChangesAspectBeforeFitting() {
        StreamProfile p=new StreamProfile(848,480,20,1500000,90,StreamProfile.Scale.FIT);
        assertArrayEquals(new float[]{64,0,784,480},p.rect(640,960),.01f);
    }
    @Test public void stretchUsesWholeCanvas() {
        StreamProfile p=new StreamProfile(800,480,10,1000000,0,StreamProfile.Scale.STRETCH);
        assertArrayEquals(new float[]{0,0,800,480},p.rect(640,960),.01f);
    }
    @Test(expected=IllegalArgumentException.class) public void oddSizeRejected(){new StreamProfile(849,480,20,1500000,0,StreamProfile.Scale.FIT);}
    @Test(expected=IllegalArgumentException.class) public void excessivePixelsRejected(){new StreamProfile(1920,1920,20,1500000,0,StreamProfile.Scale.FIT);}

}
