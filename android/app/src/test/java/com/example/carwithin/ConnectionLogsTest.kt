package com.example.carwithin

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.time.LocalDateTime

class ConnectionLogsTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun exportsSelectedDayAndAllDaysFromPersistedLogs() = runBlocking {
        val beforeMidnight = LocalDateTime.parse("2026-12-03T23:59:59")
        val afterMidnight = beforeMidnight.plusSeconds(1)
        val logs = ConnectionLogs(folder.root)

        logs.append(beforeMidnight, ConnectionLogs.format(beforeMidnight, "开始连接")).join()
        logs.append(afterMidnight, ConnectionLogs.format(afterMidnight, "仪表已连接")).join()
        val reopened = ConnectionLogs(folder.root)

        assertEquals(listOf(afterMidnight.toLocalDate(), beforeMidnight.toLocalDate()), reopened.dates())
        val selected = ByteArrayOutputStream()
        reopened.export(afterMidnight.toLocalDate()) { selected }
        assertEquals("2026-12-04 00:00:00 仪表已连接\n", selected.toString(Charsets.UTF_8.name()))

        val all = ByteArrayOutputStream()
        reopened.export(null) { all }
        assertEquals(
            "2026-12-03 23:59:59 开始连接\n2026-12-04 00:00:00 仪表已连接\n",
            all.toString(Charsets.UTF_8.name()),
        )
    }

    @Test fun doesNotOpenOutputWhenSelectedDayHasNoLogs() = runBlocking {
        val logs = ConnectionLogs(folder.root)
        val date = LocalDateTime.parse("2026-12-04T10:00:00")
        logs.append(date, ConnectionLogs.format(date, "开始连接")).join()
        var opened = false
        val result = runCatching {
            logs.export(date.toLocalDate().minusDays(1)) {
                opened = true
                ByteArrayOutputStream()
            }
        }
        assertTrue(result.exceptionOrNull() is FileNotFoundException)
        assertFalse(opened)
    }
}
