package com.example.carwithin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URLDecoder

class YadeaTipLinksTest {
    @Test fun opensTheAuthorsAlipayAppLinkWithoutOpeningWebWhenItSucceeds() {
        val requests = mutableListOf<Pair<String, String?>>()
        assertTrue(YadeaTipLinks.openAlipay { url, app ->
            requests.add(url to app)
            true
        })
        val (deepLink, app) = requests.single()
        assertEquals("com.eg.android.AlipayGphone", app)
        assertTrue(deepLink.startsWith("alipays://platformapi/startapp?saId=10000007&qrcode="))
        assertEquals("https://qr.alipay.com/fkx154025up47jvwdhfaoc7",
            URLDecoder.decode(deepLink.substringAfter("qrcode="), "UTF-8"))
    }

    @Test fun fallsBackToTheAuthorsHttpsLinkAfterTheAlipayAppFails() {
        val requests = mutableListOf<Pair<String, String?>>()
        assertTrue(YadeaTipLinks.openAlipay { url, app ->
            requests.add(url to app)
            app == null
        })
        assertEquals(listOf(
            YadeaTipLinks.ALIPAY_APP to "com.eg.android.AlipayGphone",
            "https://qr.alipay.com/fkx154025up47jvwdhfaoc7" to null,
        ), requests)
        assertFalse(YadeaTipLinks.openAlipay { _, _ -> false })
    }
}
