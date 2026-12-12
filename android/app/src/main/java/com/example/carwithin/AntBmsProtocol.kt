package com.example.carwithin

internal class AntBmsProtocol {
    private var pending = ByteArray(0)

    fun push(chunk: ByteArray): List<BmsReading> {
        val data = (pending + chunk.takeLast(4096).toByteArray()).takeLast(4096).toByteArray()
        val readings = mutableListOf<BmsReading>()
        var offset = 0
        while (data.size - offset >= 6) {
            val address = data[offset + 1].toInt() and 255
            if (data[offset] != 0x7e.toByte() || (address != 0xa1 && address != 0xc1) ||
                data[offset + 2] != 0x11.toByte() || data[offset + 3] != 0.toByte() || data[offset + 4] != 0.toByte()) {
                offset++
                continue
            }
            val end = offset + 8 + (data[offset + 5].toInt() and 255)
            if (end > data.size) break
            val reading = ReadOnlyBms.ANT.decode(data.copyOfRange(offset, end))
            if (reading == null) {
                offset++
            } else {
                readings += reading
                offset = end
            }
        }
        pending = data.copyOfRange(offset, data.size)
        return readings
    }
}
