package com.example.carwithin

import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.OutputStream
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

internal class ConnectionLogs(filesDir: File) {
    private val directory = File(filesDir, "connection-logs")

    fun append(at: LocalDateTime, line: String) = writer.launch {
        try {
            directory.mkdirs()
            File(directory, "${at.toLocalDate()}.txt").appendText(line + "\n", Charsets.UTF_8)
        } catch (failure: IOException) {
            Log.w("YadaFlow", "无法保存连接日志", failure)
        }
    }

    suspend fun dates(): List<LocalDate> = withContext(io) {
        savedFiles().keys.sortedDescending()
    }

    suspend fun export(date: LocalDate?, openOutput: () -> OutputStream) = withContext(io) {
        val files = savedFiles()
        val selected = if (date == null) files.toSortedMap().values.toList() else listOfNotNull(files[date])
        if (selected.isEmpty()) throw FileNotFoundException("所选日期没有日志")
        openOutput().use { output ->
            selected.forEach { file -> file.inputStream().use { it.copyTo(output) } }
        }
    }

    private fun savedFiles(): Map<LocalDate, File> =
        directory.listFiles { file -> file.isFile && file.extension == "txt" && file.length() > 0 }
            .orEmpty()
            .mapNotNull { file ->
                try {
                    LocalDate.parse(file.nameWithoutExtension) to file
                } catch (_: DateTimeParseException) {
                    null
                }
            }
            .toMap()

    companion object {
        private val io = Dispatchers.IO.limitedParallelism(1)
        private val writer = CoroutineScope(SupervisorJob() + io)
        private val timestamp = DateTimeFormatter.ofPattern("uuuu-MM-dd HH:mm:ss", Locale.ROOT)

        fun format(at: LocalDateTime, message: String) = "${at.format(timestamp)} $message"
    }
}
