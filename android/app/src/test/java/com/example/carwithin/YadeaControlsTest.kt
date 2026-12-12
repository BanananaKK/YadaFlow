package com.example.carwithin

import org.junit.Assert.assertEquals
import org.junit.Test

class YadeaControlsTest {
    @Test fun formatsInstrumentLogBytes() {
        assertEquals("1A 01 FF", YadeaControls.token(0x1a, byteArrayOf(1, -1)))
    }
}
