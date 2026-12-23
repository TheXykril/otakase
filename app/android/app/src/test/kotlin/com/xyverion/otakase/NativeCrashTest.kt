package com.xyverion.otakase

import java.io.ByteArrayOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeCrashTest {
    private class Message {
        private val out = ByteArrayOutputStream()

        private fun varint(value: Long) {
            var v = value
            while (v and 0x7fL.inv() != 0L) {
                out.write((v and 0x7f or 0x80).toInt())
                v = v ushr 7
            }
            out.write(v.toInt())
        }

        fun number(field: Int, value: Long) = apply {
            varint((field shl 3).toLong())
            varint(value)
        }

        fun bytes(field: Int, value: ByteArray) = apply {
            varint((field shl 3 or 2).toLong())
            varint(value.size.toLong())
            out.write(value)
        }

        fun text(field: Int, value: String) = bytes(field, value.toByteArray())
        fun message(field: Int, value: Message) = bytes(field, value.done())
        fun done(): ByteArray = out.toByteArray()
    }

    private fun thread(id: Long, name: String, vararg frames: Message) =
        Message().number(1, id).message(2, Message().number(1, id).text(2, name).also { t -> frames.forEach { t.message(4, it) } })

    private fun record() = Message()
        .text(2, "brand/device")
        .number(5, 100)
        .number(6, 107)
        .message(10, Message().number(1, 11).text(2, "SIGSEGV").number(3, 1).text(4, "SEGV_MAPERR").number(8, 1).number(9, 0x10))
        .text(14, "surface is gone")
        .message(15, Message().text(1, "null pointer dereference"))
        .message(16, thread(100, "main", Message().number(1, 1).text(6, "/system/lib64/libc.so")))
        .message(
            16,
            thread(
                107,
                "mpv/vo",
                Message().number(1, 0x1a2b).number(2, -1).text(4, "mpv_render").number(5, 40)
                    .text(6, "/data/app/~~x==/com.xyverion.otakase/lib/arm64/libmpv.so").text(8, "abc123"),
                Message().number(1, 0x20).text(6, "/apex/com.android.runtime/lib64/bionic/libc.so"),
            ),
        )
        .message(18, Message().text(1, "main").message(2, Message().text(6, "private log line")))
        .number(20, 95)

    @Test
    fun namesTheSignalAndTheThreadThatCrashed() {
        assertEquals(
            """
            Signal SIGSEGV (SEGV_MAPERR) at 0x10
            Abort message: surface is gone
            Cause: null pointer dereference
            App was open for 95 s
            Thread mpv/vo
            #00 pc 1a2b  libmpv.so (mpv_render+40) (BuildId: abc123)
            #01 pc 20  libc.so
            """.trimIndent(),
            NativeCrash.describe(record().done()),
        )
    }

    @Test
    fun leavesTheDeviceLogOut() {
        assertFalse(NativeCrash.describe(record().done())!!.contains("private"))
    }

    @Test
    fun neverFailsOnACutRecord() {
        val whole = record().done()
        for (n in whole.indices) NativeCrash.describe(whole.copyOf(n))
        assertTrue(NativeCrash.describe(whole.copyOf(whole.size - 20))!!.startsWith("Signal SIGSEGV"))
    }

    @Test
    fun ignoresOtherData() {
        assertNull(NativeCrash.describe(ByteArray(0)))
        assertNull(NativeCrash.describe("not a crash record".toByteArray()))
    }
}
