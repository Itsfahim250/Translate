#!/usr/bin/env bash
set -euo pipefail

mkdir -p app/src/main/java/com/cloudnest/translate
mkdir -p app/src/main/res/values
mkdir -p app/src/main/res/xml

cat > settings.gradle.kts <<'EOF'
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "CloudNestTranslator"
include(":app")
EOF

cat > build.gradle.kts <<'EOF'
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
EOF

cat > gradle.properties <<'EOF'
org.gradle.jvmargs=-Xmx4g -Dfile.encoding=UTF-8
android.useAndroidX=true
android.nonTransitiveRClass=true
kotlin.code.style=official
EOF

cat > app/build.gradle.kts <<'EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.cloudnest.translate"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.cloudnest.translate"
        minSdk = 26
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    composeOptions {
        kotlinCompilerExtensionVersion = "1.5.14"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.06.00"))
    implementation("androidx.activity:activity-compose:1.9.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.3")
    implementation("androidx.core:core-ktx:1.13.1")
    debugImplementation("androidx.compose.ui:ui-tooling")
}
EOF

cat > app/src/main/AndroidManifest.xml <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

    <application
        android:allowBackup="true"
        android:label="@string/app_name"
        android:supportsRtl="true"
        android:theme="@style/Theme.CloudNestTranslator">

        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <activity
            android:name=".TranslateOverlayActivity"
            android:exported="false" />

        <service
            android:name=".FloatingBubbleService"
            android:exported="false" />

        <service
            android:name=".TranslatorAccessibilityService"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"
            android:exported="true">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/translator_accessibility_service" />
        </service>

    </application>
</manifest>
EOF

cat > app/src/main/res/values/strings.xml <<'EOF'
<resources>
    <string name="app_name">CloudNest Translator</string>
</resources>
EOF

cat > app/src/main/res/values/themes.xml <<'EOF'
<resources xmlns:tools="http://schemas.android.com/tools">
    <style name="Theme.CloudNestTranslator" parent="Theme.Material3.DayNight.NoActionBar" />
</resources>
EOF

cat > app/src/main/res/xml/translator_accessibility_service.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityEventTypes="typeViewFocused|typeViewTextChanged|typeViewTextSelectionChanged"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:canRetrieveWindowContent="true"
    android:notificationTimeout="100"
    android:accessibilityFlags="flagReportViewIds|flagRetrieveInteractiveWindows" />
EOF

cat > app/src/main/java/com/cloudnest/translate/ApiConfig.kt <<'EOF'
package com.cloudnest.translate

object ApiConfig {
    const val BASE_URL = "https://translate01.pythonanywhere.com"
    const val API_KEY = "PASTE_YOUR_API_KEY_HERE"
}
EOF

cat > app/src/main/java/com/cloudnest/translate/SharedState.kt <<'EOF'
package com.cloudnest.translate

object SharedState {
    @Volatile
    var latestCapturedText: String = ""
}
EOF

cat > app/src/main/java/com/cloudnest/translate/TranslateRepository.kt <<'EOF'
package com.cloudnest.translate

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

object TranslateRepository {
    suspend fun translate(text: String, targetLang: String): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            val url = URL("${ApiConfig.BASE_URL}/api/translate")
            val connection = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 15000
                readTimeout = 20000
                doInput = true
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
            }

            val payload = JSONObject()
                .put("api_key", ApiConfig.API_KEY)
                .put("text", text)
                .put("target_lang", targetLang)
                .toString()

            OutputStreamWriter(connection.outputStream, Charsets.UTF_8).use { it.write(payload) }

            val body = (if (connection.responseCode in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()
                ?.use { it.readText() }
                .orEmpty()

            val json = runCatching { JSONObject(body) }.getOrNull()
            when {
                json == null -> body
                json.has("translated_text") -> json.optString("translated_text")
                json.has("translation") -> json.optString("translation")
                json.has("result") -> json.optString("result")
                else -> body
            }
        }
    }
}
EOF

cat > app/src/main/java/com/cloudnest/translate/ClipboardUtils.kt <<'EOF'
package com.cloudnest.translate

import android.content.ClipboardManager
import android.content.Context

object ClipboardUtils {
    fun readText(context: Context): String {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = cm.primaryClip ?: return ""
        if (clip.itemCount == 0) return ""
        return clip.getItemAt(0).coerceToText(context)?.toString().orEmpty()
    }
}
EOF

cat > app/src/main/java/com/cloudnest/translate/MainActivity.kt <<'EOF'
package com.cloudnest.translate

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { MaterialTheme { AppScreen() } }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AppScreen() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var inputText by remember { mutableStateOf("") }
    var resultText by remember { mutableStateOf("") }
    var targetLang by remember { mutableStateOf("bn") }
    var loading by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf("") }

    Scaffold(topBar = { TopAppBar(title = { Text("CloudNest Translator") }) }) { padding ->
        Column(
            modifier = Modifier
                .padding(padding)
                .padding(16.dp)
                .verticalScroll(rememberScrollState())
                .fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            OutlinedTextField(
                value = inputText,
                onValueChange = { inputText = it },
                label = { Text("Type text") },
                modifier = Modifier.fillMaxWidth(),
                minLines = 4
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                listOf("bn", "en", "hi", "es", "fr", "ar", "pt", "ru", "ja", "ko", "zh").forEach { lang ->
                    FilterChip(
                        selected = targetLang == lang,
                        onClick = { targetLang = lang },
                        label = { Text(lang) }
                    )
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Button(
                    onClick = {
                        scope.launch {
                            loading = true
                            errorText = ""
                            resultText = ""
                            TranslateRepository.translate(inputText.trim(), targetLang)
                                .onSuccess { resultText = it }
                                .onFailure { errorText = it.message ?: "Translation failed" }
                            loading = false
                        }
                    },
                    enabled = !loading && inputText.isNotBlank()
                ) { Text(if (loading) "Translating..." else "Translate") }

                OutlinedButton(onClick = { inputText = ClipboardUtils.readText(context) }) {
                    Text("Paste")
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedButton(onClick = {
                    if (Settings.canDrawOverlays(context)) {
                        androidx.core.content.ContextCompat.startForegroundService(
                            context,
                            Intent(context, FloatingBubbleService::class.java)
                        )
                    } else {
                        context.startActivity(
                            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${context.packageName}"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                }) { Text("Enable bubble") }

                OutlinedButton(onClick = {
                    context.startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }) { Text("Accessibility") }
            }

            if (errorText.isNotBlank()) Text(errorText, color = MaterialTheme.colorScheme.error)
            if (resultText.isNotBlank()) {
                Card {
                    Column(Modifier.padding(16.dp)) {
                        Text("Translation", style = MaterialTheme.typography.titleMedium)
                        Text(resultText)
                    }
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Text("Android 13+ এ notification permission লাগতে পারে.")
            }
        }
    }
}
EOF

cat > app/src/main/java/com/cloudnest/translate/FloatingBubbleService.kt <<'EOF'
package com.cloudnest.translate

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.graphics.PixelFormat
import android.os.Build
import android.os.IBinder
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat

class FloatingBubbleService : Service() {

    private lateinit var windowManager: WindowManager
    private var bubble: View? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        startInForeground()
        showBubble()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        bubble?.let { runCatching { windowManager.removeView(it) } }
        super.onDestroy()
    }

    private fun startInForeground() {
        val channelId = "cloudnest_bubble"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(NotificationChannel(channelId, "Bubble", NotificationManager.IMPORTANCE_LOW))
        }

        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

        val pi = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), flags)

        val notification: Notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_menu_edit)
            .setContentTitle("CloudNest Translator")
            .setContentText("Bubble running")
            .setContentIntent(pi)
            .setOngoing(true)
            .build()

        startForeground(1001, notification)
    }

    private fun showBubble() {
        val frame = FrameLayout(this).apply {
            setBackgroundResource(android.R.drawable.btn_default_small)
        }
        val tv = TextView(this).apply {
            text = "T"
            textSize = 20f
            gravity = Gravity.CENTER
        }
        frame.addView(tv)

        frame.setOnClickListener {
            startActivity(Intent(this, TranslateOverlayActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }

        var startX = 0
        var startY = 0
        var touchX = 0f
        var touchY = 0f

        frame.setOnTouchListener { v, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    startX = (v.layoutParams as WindowManager.LayoutParams).x
                    startY = (v.layoutParams as WindowManager.LayoutParams).y
                    touchX = e.rawX
                    touchY = e.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val p = v.layoutParams as WindowManager.LayoutParams
                    p.x = startX + (e.rawX - touchX).toInt()
                    p.y = startY + (e.rawY - touchY).toInt()
                    windowManager.updateViewLayout(v, p)
                    true
                }
                else -> false
            }
        }

        val params = WindowManager.LayoutParams(
            140,
            140,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else
                @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 100
            y = 300
        }

        windowManager.addView(frame, params)
        bubble = frame
    }
}
EOF

cat > app/src/main/java/com/cloudnest/translate/TranslatorAccessibilityService.kt <<'EOF'
package com.cloudnest.translate

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent

class TranslatorAccessibilityService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val txt = event?.source?.text?.toString().orEmpty().trim()
        if (txt.isNotBlank()) SharedState.latestCapturedText = txt
    }
    override fun onInterrupt() = Unit
}
EOF

cat > app/src/main/java/com/cloudnest/translate/TranslateOverlayActivity.kt <<'EOF'
package com.cloudnest.translate

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

class TranslateOverlayActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val initial = SharedState.latestCapturedText.ifBlank { "" }
        setContent { MaterialTheme { OverlayScreen(initial) } }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OverlayScreen(initial: String) {
    var inputText by remember { mutableStateOf(initial) }
    var resultText by remember { mutableStateOf("") }
    var targetLang by remember { mutableStateOf("bn") }
    var loading by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()

    Surface(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(16.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text("Quick Translate", style = MaterialTheme.typography.headlineSmall)
            OutlinedTextField(
                value = inputText,
                onValueChange = { inputText = it },
                modifier = Modifier.fillMaxWidth(),
                label = { Text("Text") },
                minLines = 4
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                listOf("bn", "en", "hi", "es", "fr", "ar", "pt", "ru", "ja", "ko", "zh").forEach { lang ->
                    FilterChip(selected = targetLang == lang, onClick = { targetLang = lang }, label = { Text(lang) })
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Button(
                    enabled = !loading && inputText.isNotBlank(),
                    onClick = {
                        scope.launch {
                            loading = true
                            errorText = ""
                            resultText = ""
                            TranslateRepository.translate(inputText.trim(), targetLang)
                                .onSuccess { resultText = it }
                                .onFailure { errorText = it.message ?: "Translation failed" }
                            loading = false
                        }
                    }
                ) { Text(if (loading) "Working..." else "Translate") }

                OutlinedButton(onClick = { finish() }) { Text("Close") }
            }

            if (errorText.isNotBlank()) Text(errorText, color = MaterialTheme.colorScheme.error)
            if (resultText.isNotBlank()) {
                Card {
                    Column(Modifier.padding(16.dp)) {
                        Text("Result", style = MaterialTheme.typography.titleMedium)
                        Text(resultText)
                    }
                }
            }
        }
    }
}
EOF

cat > README.md <<'EOF'
# CloudNest Translator

Create `test.sh` in the repository root, paste this script there, then run:

```bash
chmod +x test.sh
./test.sh
