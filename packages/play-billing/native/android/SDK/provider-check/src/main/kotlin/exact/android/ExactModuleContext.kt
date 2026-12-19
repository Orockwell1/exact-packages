package exact.android

import android.content.Context

/** Compile-time stand-in for Exact's generated module context. */
class ExactModuleContext {
    var androidContext: Context? = null

    fun onStop(stop: () -> Unit) = Unit
}
