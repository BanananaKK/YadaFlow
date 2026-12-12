package com.example.carwithin

internal object YadeaTipLinks {
    const val ALIPAY_WEB = "https://qr.alipay.com/fkx154025up47jvwdhfaoc7"
    const val ALIPAY_APP = "alipays://platformapi/startapp?saId=10000007&qrcode=https%3A%2F%2Fqr.alipay.com%2Ffkx154025up47jvwdhfaoc7"
    private const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"

    fun openAlipay(launch: (String, String?) -> Boolean): Boolean =
        launch(ALIPAY_APP, ALIPAY_PACKAGE) || launch(ALIPAY_WEB, null)
}
