package io.github.aerocyber.sitemarker

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        android.util.Log.d("SitemarkerShare", "onNewIntent: action=${intent.action}, text=${intent.getStringExtra(Intent.EXTRA_TEXT)}")
        setIntent(intent)
    }
}