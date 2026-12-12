package com.example.carwithin

internal object YadeaControls {
    fun token(type: Int, payload: ByteArray): String =
        (listOf(type) + payload.take(11).map { it.toInt() and 255 }).joinToString(" ") { "%02X".format(it) }
}
