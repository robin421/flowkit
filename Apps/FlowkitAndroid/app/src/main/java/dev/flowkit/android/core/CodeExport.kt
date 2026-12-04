package dev.flowkit.android.core

object CodeExport {
    enum class Language(val title: String) {
        CURL("cURL"),
        HTTPIE("HTTPie"),
        FETCH("JavaScript fetch"),
        PYTHON("Python requests"),
        SWIFT("Swift URLSession"),
    }

    /** Headers that make no sense to copy into a standalone request. */
    private val skipped = setOf(
        "host", "content-length", "connection", "proxy-connection", "proxy-authorization",
        "transfer-encoding", "accept-encoding", "x-flowkit-replay-of",
    )

    fun render(language: Language, flow: Flow): String =
        render(language, flow.method, flow.urlString, flow.requestFinal.headers, flow.requestFinal.body)

    fun render(language: Language, method: String, url: String, headers: List<Header>, body: ByteArray): String {
        val fields = headers.filter { it.name.lowercase() !in skipped }
        val text = if (body.isEmpty()) null else Json.utf8(body)
        return when (language) {
            Language.CURL -> curl(method, url, fields, text, binary = body.isNotEmpty() && text == null)
            Language.HTTPIE -> httpie(method, url, fields, text)
            Language.FETCH -> fetch(method, url, fields, text)
            Language.PYTHON -> python(method, url, fields, text)
            Language.SWIFT -> swift(method, url, fields, text)
        }
    }

    fun shellQuote(value: String): String = "'" + value.replace("'", "'\\''") + "'"

    private fun curl(method: String, url: String, headers: List<Header>, body: String?, binary: Boolean): String {
        val parts = mutableListOf("curl")
        if (method != "GET" || body != null) parts += "-X $method"
        parts += shellQuote(url)
        headers.forEach { parts += "-H " + shellQuote("${it.name}: ${it.value}") }
        if (body != null) {
            parts += "--data-raw " + shellQuote(body)
        } else if (binary) {
            parts += "# 正文是二进制，未包含"
        }
        return parts.joinToString(" \\\n  ")
    }

    private fun httpie(method: String, url: String, headers: List<Header>, body: String?): String {
        val parts = mutableListOf("http", method, shellQuote(url))
        headers.forEach { parts += shellQuote("${it.name}:${it.value}") }
        var line = parts.joinToString(" ")
        if (body != null) line = "printf %s ${shellQuote(body)} | $line"
        return line
    }

    private fun fetch(method: String, url: String, headers: List<Header>, body: String?): String {
        val q = Json::quote
        val lines = mutableListOf("await fetch(${q(url)}, {", "  method: ${q(method)},", "  headers: {")
        headers.forEach { lines += "    ${q(it.name)}: ${q(it.value)}," }
        lines += "  },"
        if (body != null) lines += "  body: ${q(body)},"
        lines += "});"
        return lines.joinToString("\n")
    }

    private fun python(method: String, url: String, headers: List<Header>, body: String?): String {
        val q = Json::quote
        val lines = mutableListOf("import requests", "", "headers = {")
        headers.forEach { lines += "    ${q(it.name)}: ${q(it.value)}," }
        lines += "}"
        var call = "response = requests.request(${q(method)}, ${q(url)}, headers=headers"
        if (body != null) {
            lines += "data = ${q(body)}"
            call += ", data=data.encode(\"utf-8\")"
        }
        lines += "$call)"
        lines += "print(response.status_code, response.text)"
        return lines.joinToString("\n")
    }

    private fun swift(method: String, url: String, headers: List<Header>, body: String?): String {
        val q = Json::quote
        val lines = mutableListOf(
            "var request = URLRequest(url: URL(string: ${q(url)})!)",
            "request.httpMethod = ${q(method)}",
        )
        headers.forEach { lines += "request.setValue(${q(it.value)}, forHTTPHeaderField: ${q(it.name)})" }
        if (body != null) lines += "request.httpBody = Data(${q(body)}.utf8)"
        lines += "let (data, response) = try await URLSession.shared.data(for: request)"
        return lines.joinToString("\n")
    }
}
