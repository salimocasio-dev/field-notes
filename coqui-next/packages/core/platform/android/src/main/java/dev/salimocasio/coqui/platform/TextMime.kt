package dev.salimocasio.coqui.platform

/**
 * The MIME type of a saved text file: `type/subtype` with optional `;name=value` parameters. The
 * same rule as `textMimeEssence` in `src/text-file-saver.ts`. The text is always written as UTF-8.
 */
internal object TextMime {
    private const val TOKEN = "[A-Za-z0-9!#$&^_.+-]+"
    private const val QUOTED = "\"(?:[^\"\\\\]|\\\\.)*\""
    private const val PARAM = "[ \\t]*;[ \\t]*$TOKEN[ \\t]*=[ \\t]*(?:$TOKEN|$QUOTED)"
    private val whole = Regex("^($TOKEN)/($TOKEN)((?:$PARAM)*)$")
    private val parts = Regex(";[ \\t]*($TOKEN)[ \\t]*=[ \\t]*($TOKEN|$QUOTED)")

    /** The lower-case `type/subtype`, or null when the type is not a UTF-8 text type. */
    fun essence(mimeType: String): String? {
        if (hasControlCharacter(mimeType)) return null
        val match = whole.matchEntire(mimeType) ?: return null
        val essence = "${match.groupValues[1]}/${match.groupValues[2]}".lowercase()
        if (!essence.startsWith("text/") && essence != "application/json") return null
        for (param in parts.findAll(match.groupValues[3])) {
            if (!param.groupValues[1].equals("charset", ignoreCase = true)) continue
            val raw = param.groupValues[2]
            val value = if (raw.startsWith("\"")) {
                raw.substring(1, raw.length - 1).replace(Regex("\\\\(.)"), "$1")
            } else {
                raw
            }
            if (!value.equals("utf-8", ignoreCase = true)) return null
        }
        return essence
    }

    /** Same rules as `checkTextFileName`: a plain name, no control characters, 255 units at most. */
    fun isPlainFileName(name: String): Boolean =
        name.isNotEmpty() && name.length <= 255 && !name.contains('/') && !name.contains('\\') &&
            !name.startsWith(".") && !hasControlCharacter(name)

    private fun hasControlCharacter(text: String): Boolean =
        text.any { it.code <= 0x1f || it.code == 0x7f }
}
