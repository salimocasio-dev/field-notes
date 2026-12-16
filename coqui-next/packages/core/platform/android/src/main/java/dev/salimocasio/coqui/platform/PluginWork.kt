package dev.salimocasio.coqui.platform

import android.system.ErrnoException
import android.system.OsConstants
import com.getcapacitor.JSObject
import com.getcapacitor.PluginCall
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** An argument JavaScript should never have sent. */
internal class BadArgumentException(message: String) : Exception(message)

/** File and preference work off the main thread, one call at a time, in call order. */
internal object PluginWork {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO.limitedParallelism(1))
    private val mutex = Mutex()

    /** Resolves [call] with what [action] returns, or rejects it with a code. */
    fun run(call: PluginCall, action: suspend () -> JSObject?) {
        scope.launch {
            mutex.withLock {
                try {
                    val result = action()
                    if (result == null) call.resolve() else call.resolve(result)
                } catch (e: Exception) {
                    val code = when {
                        e is BadArgumentException -> "BAD_ARGUMENT"
                        isStorageFull(e) -> "STORAGE_FULL"
                        else -> "IO"
                    }
                    call.reject(e.message ?: e.javaClass.simpleName, code, e)
                }
            }
        }
    }

    private fun isStorageFull(error: Throwable): Boolean =
        generateSequence(error) { it.cause }.any {
            (it is ErrnoException && it.errno == OsConstants.ENOSPC) ||
                it.message?.contains("ENOSPC") == true
        }
}

internal fun PluginCall.requireString(name: String): String =
    getString(name) ?: throw BadArgumentException("$name must be a string")
