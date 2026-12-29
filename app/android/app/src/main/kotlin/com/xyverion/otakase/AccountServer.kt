package com.xyverion.otakase

import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/// The account server, asked without a sign-in while the app may be closed.
internal object AccountServer {
    /// Some networks block the first name.
    private val hosts = listOf("https://account.otakase.com", "https://otakase.xyverion.com/account")

    /// The status and the text of the answer, or null when no host answered.
    /// Sends [body] when there is one.
    fun ask(path: String, body: JSONObject? = null): Pair<Int, String>? {
        for (host in hosts) {
            try {
                val connection = URL(host + path).openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = 15000
                    connection.readTimeout = 15000
                    connection.setRequestProperty("Accept", "application/json")
                    if (body != null) {
                        connection.doOutput = true
                        connection.setRequestProperty("Content-Type", "application/json")
                        connection.outputStream.use { it.write(body.toString().toByteArray()) }
                    }
                    val status = connection.responseCode
                    if (status != 200) return status to ""
                    return status to connection.inputStream.bufferedReader().use { it.readText() }
                } finally {
                    connection.disconnect()
                }
            } catch (_: IOException) {
                continue
            }
        }
        return null
    }
}
