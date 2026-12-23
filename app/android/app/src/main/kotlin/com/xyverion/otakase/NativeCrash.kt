package com.xyverion.otakase

/**
 * Reads the useful part of the record Android 12 and later keep of a native
 * crash: the signal, the abort message and the backtrace of the thread that
 * crashed. The record is a protobuf (AOSP debuggerd/proto/tombstone.proto);
 * the few fields needed are read by number here, so no library is needed.
 * Its memory dumps and device log are left out, as they can hold private data.
 */
object NativeCrash {
    private const val maxFrames = 40

    private class Signal(val name: String, val code: String, val address: Long?)
    private class Frame(val pc: Long, val function: String, val offset: Long, val file: String, val buildId: String)
    private class CrashedThread(val name: String, val notes: List<String>, val frames: List<Frame>)

    /** The crash as text, or null when [bytes] is not such a record. A record cut short gives what it has. */
    fun describe(bytes: ByteArray): String? {
        var tid = 0L
        var uptime: Long? = null
        var signal: Signal? = null
        var abort = ""
        val causes = mutableListOf<String>()
        val threads = mutableMapOf<Long, Reader>()
        Reader(bytes).fields { field, value, data ->
            when (field) {
                6 -> tid = value
                10 -> if (data != null) signal = signal(data)
                14 -> if (data != null) abort = data.text()
                15 -> data?.fields { f, _, d -> if (f == 1 && d != null) causes += d.text() }
                16 -> if (data != null) {
                    var id = 0L
                    var thread: Reader? = null
                    data.fields { f, v, d -> if (f == 1) id = v else if (f == 2) thread = d }
                    thread?.let { threads[id] = it }
                }
                20 -> uptime = value
            }
        }
        val crashed = threads[tid]?.let { thread(it) }
        if (signal == null && abort.isEmpty() && crashed == null) return null
        return buildString {
            signal?.let {
                append("Signal ${it.name}")
                if (it.code.isNotEmpty()) append(" (${it.code})")
                it.address?.let { a -> append(" at 0x${hex(a)}") }
                append('\n')
            }
            if (abort.isNotEmpty()) append("Abort message: ${abort.take(2000)}\n")
            for (cause in causes) append("Cause: $cause\n")
            uptime?.let { append("App was open for $it s\n") }
            crashed?.let {
                append("Thread ${it.name}\n")
                for (note in it.notes) append("$note\n")
                it.frames.take(maxFrames).forEachIndexed { i, f ->
                    append("#${i.toString().padStart(2, '0')} pc ${hex(f.pc)}  ${f.file.substringAfterLast('/')}")
                    if (f.function.isNotEmpty()) append(" (${f.function}+${f.offset})")
                    if (f.buildId.isNotEmpty()) append(" (BuildId: ${f.buildId})")
                    append('\n')
                }
                if (it.frames.size > maxFrames) append("${it.frames.size - maxFrames} more\n")
            }
        }.trim()
    }

    private fun hex(value: Long) = java.lang.Long.toHexString(value)

    private fun signal(reader: Reader): Signal {
        var number = 0L
        var name = ""
        var code = ""
        var hasAddress = false
        var address = 0L
        reader.fields { field, value, data ->
            when (field) {
                1 -> number = value
                2 -> name = data?.text().orEmpty()
                4 -> code = data?.text().orEmpty()
                8 -> hasAddress = value != 0L
                9 -> address = value
            }
        }
        return Signal(name.ifEmpty { "$number" }, code, if (hasAddress) address else null)
    }

    private fun thread(reader: Reader): CrashedThread {
        var name = ""
        val notes = mutableListOf<String>()
        val frames = mutableListOf<Frame>()
        reader.fields { field, _, data ->
            when (field) {
                2 -> name = data?.text().orEmpty()
                4 -> if (data != null) frames += frame(data)
                7 -> if (data != null) notes += data.text()
            }
        }
        return CrashedThread(name, notes, frames)
    }

    private fun frame(reader: Reader): Frame {
        var pc = 0L
        var function = ""
        var offset = 0L
        var file = ""
        var buildId = ""
        reader.fields { field, value, data ->
            when (field) {
                1 -> pc = value
                4 -> function = data?.text().orEmpty()
                5 -> offset = value
                6 -> file = data?.text().orEmpty()
                8 -> buildId = data?.text().orEmpty()
            }
        }
        return Frame(pc, function, offset, file, buildId)
    }

    /** Walks protobuf fields in part of [bytes], and stops quietly where the data ends or makes no sense. */
    private class Reader(private val bytes: ByteArray, private val start: Int = 0, private val end: Int = bytes.size) {
        private var at = start

        fun text() = String(bytes, start, end - start, Charsets.UTF_8)

        /** Calls [each] with the field number and its number, or its bytes for text and messages. */
        fun fields(each: (field: Int, value: Long, data: Reader?) -> Unit) {
            at = start
            while (at < end) {
                val tag = varint() ?: return
                val field = (tag ushr 3).toInt()
                if (field == 0) return
                when ((tag and 7).toInt()) {
                    0 -> each(field, varint() ?: return, null)
                    1 -> if (end - at >= 8) at += 8 else return
                    2 -> {
                        val size = varint() ?: return
                        if (size < 0 || size > end - at) return
                        val from = at
                        at += size.toInt()
                        each(field, 0, Reader(bytes, from, at))
                    }
                    5 -> if (end - at >= 4) at += 4 else return
                    else -> return
                }
            }
        }

        private fun varint(): Long? {
            var value = 0L
            var shift = 0
            while (at < end && shift < 64) {
                val b = bytes[at++].toInt()
                value = value or ((b and 0x7f).toLong() shl shift)
                if (b and 0x80 == 0) return value
                shift += 7
            }
            return null
        }
    }
}
