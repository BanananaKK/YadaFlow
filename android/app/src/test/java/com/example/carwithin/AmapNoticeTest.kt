package com.example.carwithin
import org.junit.Assert.*
import org.junit.Test

class AmapNoticeTest {
    @Test fun meters() {
        val cue = AmapNotice.parse("前方 55 米后右转进入学院路")!!
        assertEquals(55, cue.distanceMeters)
        assertEquals(RideTurn.RIGHT, cue.turn)
        assertEquals("学院路", cue.road)
        assertTrue(cue.upcoming.isEmpty())
    }
    @Test fun kilometers() {
        assertEquals(1200, AmapNotice.parse("1.2公里 左转")?.distanceMeters)
        assertEquals(RideTurn.STRAIGHT, AmapNotice.parse("300m后直行")?.turn)
    }
    @Test fun rejectAmbiguous() {
        listOf("剩余3公里", "剩余 3公里 左转", "已到达目的地 55米右转", "右转", "0米后右转", "12分钟").forEach {
            assertNull(it, AmapNotice.parse(it))
        }
    }
}
