#!/usr/bin/env bash
set -euo pipefail

# Integrity check: pasting a long script into a web form can wrap or cut
# lines, which breaks the Kotlin files generated below. Line count must match.
EXPECTED_LINES=3930
if [ -f "$0" ]; then
    ACTUAL_LINES="$(wc -l < "$0" | tr -d ' ')"
    DIFF=$(( ACTUAL_LINES - EXPECTED_LINES ))
    if [ "$DIFF" -gt 3 ] || [ "$DIFF" -lt -3 ]; then
        echo "ERROR: setup.sh has $ACTUAL_LINES lines," >&2
        echo "       expected $EXPECTED_LINES." >&2
        echo "       It was altered while copying (wrapped/cut lines)." >&2
        echo "       Upload setup.sh as a file instead of pasting it." >&2
        exit 1
    fi
fi

echo "Creating Amora Dating App (applicationId Com.amoradatingapp) Native Android Project..."

# 1. Create required Android directory structure
mkdir -p app/src/main/java/Com/DR/AmoraDating
mkdir -p app/src/main/res/values
mkdir -p app/src/main/res/values-night
mkdir -p app/src/main/res/drawable

# A differently-cased source folder (app/src/main/java/com) is a stale copy of the sources generated below.
# Compiling both gives duplicate-class and syntax errors, so it is moved out of the source set (not deleted).
# On case-insensitive file systems "com" and "Com" are the same folder and nothing is moved.
if [ -d "app/src/main/java/com" ] && [ ! "app/src/main/java/com" -ef "app/src/main/java/Com" ]; then
    STALE_DIR="stale-sources-backup/com-$(date +%s)"
    mkdir -p stale-sources-backup
    mv app/src/main/java/com "$STALE_DIR"
    echo "Moved stale app/src/main/java/com to $STALE_DIR (it duplicated the generated sources)"
fi

# --- Firebase config: app/google-services.json -------------------------------------------------
# The Google Services plugin turns this file into the Firebase resources (google_app_id, API key, ...)
# that FirebaseInitProvider reads at startup. If the file is missing, stale or for another package,
# the app fails at runtime with "Default FirebaseApp is not initialized".
GS_APP_ID="1:791906002776:android:9b1c4aefa11897cbe1672d"
GS_PACKAGE="Com.amoradatingapp"

# True when the given file belongs to this app (same Firebase app id AND same package name)
gs_is_current() {
    [ -f "$1" ] \
        && grep -q "\"mobilesdk_app_id\": *\"$GS_APP_ID\"" "$1" \
        && grep -q "\"package_name\": *\"$GS_PACKAGE\"" "$1"
}

GS_TMP="$(mktemp)"
cat << 'AMORA_EOF' > "$GS_TMP"
{
  "project_info": {
    "project_number": "791906002776",
    "project_id": "amora-dating-app-d7c8a",
    "storage_bucket": "amora-dating-app-d7c8a.firebasestorage.app"
  },
  "client": [
    {
      "client_info": {
        "mobilesdk_app_id": "1:791906002776:android:9b1c4aefa11897cbe1672d",
        "android_client_info": {
          "package_name": "Com.amoradatingapp"
        }
      },
      "oauth_client": [],
      "api_key": [
        {
          "current_key": "AIzaSyAxNqDRZBsdXjH71-qpqLYoWyxRTj3Og28"
        }
      ],
      "services": {
        "appinvite_service": {
          "other_platform_oauth_client": []
        }
      }
    }
  ],
  "configuration_version": "1"
}
AMORA_EOF

if gs_is_current "app/google-services.json"; then
    echo "app/google-services.json is valid for $GS_PACKAGE, leaving it unchanged"
elif gs_is_current "google-services.json"; then
    cp google-services.json app/google-services.json
    echo "Copied the matching google-services.json from the repository root into app/"
else
    if [ -f "app/google-services.json" ]; then
        cp app/google-services.json app/google-services.json.bak
        echo "Existing app/google-services.json did not match this app; saved as app/google-services.json.bak"
    fi
    if [ -f "google-services.json" ]; then
        echo "Ignoring google-services.json in the repository root: it does not match $GS_PACKAGE"
    fi
    cp "$GS_TMP" app/google-services.json
    chmod 644 app/google-services.json
    echo "Created app/google-services.json from the embedded Firebase config"
fi
rm -f "$GS_TMP"

# Fail early (before Gradle runs) if the file is still not usable
if ! gs_is_current "app/google-services.json"; then
    echo "ERROR: app/google-services.json is not valid for package $GS_PACKAGE" >&2
    exit 1
fi

# 2. Create gradle.properties
cat << 'AMORA_EOF' > gradle.properties
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
kotlin.code.style=official
android.nonTransitiveRClass=true
# Reuse task outputs from earlier builds (kept in the cached Gradle home)
org.gradle.caching=true
# Be patient with repositories that answer slowly or rate limit: longer
# timeouts, a few more attempts per file and a growing pause between them
systemProp.org.gradle.internal.http.connectionTimeout=60000
systemProp.org.gradle.internal.http.socketTimeout=60000
systemProp.org.gradle.internal.repository.max.tentatives=5
systemProp.org.gradle.internal.repository.initial.backoff=2000
AMORA_EOF

# 3. Create settings.gradle.kts
cat << 'AMORA_EOF' > settings.gradle.kts
pluginManagement {
    repositories {
        // Maven Central limits how many requests one address may make, and the
        // shared addresses of CI runners often reach that limit (HTTP 429).
        // Files are requested from Google's public Maven Central mirror first;
        // Gradle only asks Maven Central itself for files the mirror lacks.
        // Set MAVEN_CENTRAL_MIRROR to another URL, or to "off" to skip it.
        val mirrorSetting = System.getenv("MAVEN_CENTRAL_MIRROR")
        val centralMirror = if (mirrorSetting.isNullOrBlank()) {
            "https://maven-central.storage-download.googleapis.com/maven2/"
        } else {
            mirrorSetting.trim()
        }
        if (centralMirror != "off") {
            maven(url = centralMirror) {
                content {
                    // these groups live on Google's Maven repository, not on Central
                    excludeGroupByRegex("androidx.*")
                    excludeGroupByRegex("com\\.android.*")
                    excludeGroupByRegex("com\\.google\\.android.*")
                    excludeGroupByRegex("com\\.google\\.firebase.*")
                    excludeGroupByRegex("com\\.google\\.gms.*")
                }
            }
        }
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        // Maven Central limits how many requests one address may make, and the
        // shared addresses of CI runners often reach that limit (HTTP 429).
        // Files are requested from Google's public Maven Central mirror first;
        // Gradle only asks Maven Central itself for files the mirror lacks.
        // Set MAVEN_CENTRAL_MIRROR to another URL, or to "off" to skip it.
        val mirrorSetting = System.getenv("MAVEN_CENTRAL_MIRROR")
        val centralMirror = if (mirrorSetting.isNullOrBlank()) {
            "https://maven-central.storage-download.googleapis.com/maven2/"
        } else {
            mirrorSetting.trim()
        }
        if (centralMirror != "off") {
            maven(url = centralMirror) {
                content {
                    // these groups live on Google's Maven repository, not on Central
                    excludeGroupByRegex("androidx.*")
                    excludeGroupByRegex("com\\.android.*")
                    excludeGroupByRegex("com\\.google\\.android.*")
                    excludeGroupByRegex("com\\.google\\.firebase.*")
                    excludeGroupByRegex("com\\.google\\.gms.*")
                }
            }
        }
        google()
        mavenCentral()
    }
}

rootProject.name = "AmoraDatingApp"
include(":app")
AMORA_EOF

# 4. Create root build.gradle.kts
cat << 'AMORA_EOF' > build.gradle.kts
plugins {
    id("com.android.application") version "8.7.2" apply false
    id("org.jetbrains.kotlin.android") version "2.3.0" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.3.0" apply false
    id("com.google.gms.google-services") version "4.6.0" apply false
}
AMORA_EOF

# 5. Create app/build.gradle.kts
cat << 'AMORA_EOF' > app/build.gradle.kts
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    // Turns app/google-services.json into the Firebase resources the app reads at startup.
    // The build fails if the file is missing or does not match the applicationId, so an APK
    // without Firebase configuration can never be produced.
    id("com.google.gms.google-services")
}

// Optional release signing, driven by environment variables
val keystorePath: String? = System.getenv("KEYSTORE_PATH")
val hasKeystore: Boolean = (keystorePath ?: "").let { it.isNotBlank() && file(it).exists() }

// Gemini API key: never stored in the repository. It comes from the GEMINI_API_KEY
// environment variable (a GitHub Actions secret) or from -PGEMINI_API_KEY.
val geminiApiKey: String =
    ((project.findProperty("GEMINI_API_KEY") as String?)
        ?: System.getenv("GEMINI_API_KEY")
        ?: "")
        .filter { it.isLetterOrDigit() || it == '_' || it == '-' || it == '.' }

android {
    namespace = "Com.DR.AmoraDating"
    compileSdk = 35

    defaultConfig {
        applicationId = "Com.amoradatingapp"
        minSdk = 24
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.0"

        vectorDrawables {
            useSupportLibrary = true
        }

        buildConfigField("String", "GEMINI_API_KEY", "\"" + geminiApiKey + "\"")
    }

    signingConfigs {
        if (hasKeystore) {
            create("release") {
                storeFile = file(requireNotNull(keystorePath))
                storePassword = System.getenv("KEYSTORE_PASSWORD") ?: ""
                keyAlias = System.getenv("KEY_ALIAS") ?: ""
                keyPassword = System.getenv("KEY_PASSWORD") ?: ""
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Without a keystore, fall back to the debug key so the release APK is still installable
            signingConfig = if (hasKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        debug {
            isMinifyEnabled = false
        }
    }

    lint {
        abortOnError = false
        checkReleaseBuilds = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

// Firebase BoM 35 ships Kotlin 2.4 metadata, so the project needs Kotlin 2.3 or newer.
kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    // AndroidX
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    // Jetpack Compose (versions managed by the BOM)
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    debugImplementation("androidx.compose.ui:ui-tooling")

    // Image loading
    implementation("io.coil-kt:coil-compose:2.7.0")

    // Firebase (versions managed by the BOM)
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-analytics")
    implementation("com.google.firebase:firebase-auth")
    implementation("com.google.firebase:firebase-firestore")
    implementation("com.google.firebase:firebase-storage")
    implementation("com.google.firebase:firebase-messaging")
}
AMORA_EOF

# 6. Create app/proguard-rules.pro
cat << 'AMORA_EOF' > app/proguard-rules.pro
-keep class Com.DR.AmoraDating.** { *; }
-dontwarn com.google.firebase.**
AMORA_EOF

# 7. Create launcher icon drawable
cat << 'AMORA_EOF' > app/src/main/res/drawable/ic_amora_logo.xml
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#E11D48"
        android:pathData="M0,0h108v108h-108z" />
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M54,79L50.38,75.7C37.5,64.02 29,56.32 29,46.88C29,39.18 35.05,33.12 42.75,33.12C47.1,33.12 51.28,35.15 54,38.35C56.72,35.15 60.9,33.12 65.25,33.12C72.95,33.12 79,39.18 79,46.88C79,56.32 70.5,64.02 57.62,75.72L54,79Z" />
</vector>
AMORA_EOF

# 8. Create AndroidManifest.xml
cat << 'AMORA_EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

    <application
        android:name=".AmoraApplication"
        android:allowBackup="false"
        android:icon="@drawable/ic_amora_logo"
        android:roundIcon="@drawable/ic_amora_logo"
        android:label="@string/app_name"
        android:supportsRtl="true"
        android:theme="@style/Theme.AmoraNative"
        android:usesCleartextTraffic="false">

        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:windowSoftInputMode="adjustResize">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

    </application>
</manifest>
AMORA_EOF

# 9. Create strings.xml and themes.xml
cat << 'AMORA_EOF' > app/src/main/res/values/strings.xml
<resources>
    <string name="app_name">Amora 18+</string>
</resources>
AMORA_EOF

cat << 'AMORA_EOF' > app/src/main/res/values/themes.xml
<resources>
    <style name="Theme.AmoraNative" parent="android:Theme.Material.Light.NoActionBar" />
</resources>
AMORA_EOF

cat << 'AMORA_EOF' > app/src/main/res/values-night/themes.xml
<resources>
    <style name="Theme.AmoraNative" parent="android:Theme.Material.NoActionBar" />
</resources>
AMORA_EOF

# 10. Create Theme.kt
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/Theme.kt
package Com.DR.AmoraDating

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp

// ---------------------------------------------------------------------------
// Amora palette: rose -> fuchsia -> violet
// ---------------------------------------------------------------------------

private val Rose = Color(0xFFE11D48)
private val Fuchsia = Color(0xFFC026D3)
private val Violet = Color(0xFF7C3AED)

// The signature gradient used for buttons, bars, chat bubbles and rings
val AmoraGradient: Brush = Brush.linearGradient(listOf(Rose, Fuchsia, Violet))

private val AmoraLightColors = lightColorScheme(
    primary = Color(0xFFE11D48),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFFFD9E4),
    onPrimaryContainer = Color(0xFF40001A),
    secondary = Color(0xFF7C3AED),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFEBDDFF),
    onSecondaryContainer = Color(0xFF260068),
    tertiary = Color(0xFFA21CAF),
    onTertiary = Color.White,
    tertiaryContainer = Color(0xFFFBD5FF),
    onTertiaryContainer = Color(0xFF38003F),
    background = Color(0xFFFFF7FB),
    onBackground = Color(0xFF2B1B31),
    surface = Color(0xFFFFF7FB),
    onSurface = Color(0xFF2B1B31),
    surfaceVariant = Color(0xFFF4E4F6),
    onSurfaceVariant = Color(0xFF5A4560),
    outline = Color(0xFF8C7392),
    outlineVariant = Color(0xFFE5D0EA),
    surfaceContainerLowest = Color(0xFFFFFFFF),
    surfaceContainerLow = Color(0xFFFFF0F7),
    surfaceContainer = Color(0xFFFBEAF6),
    surfaceContainerHigh = Color(0xFFF7E3F3),
    surfaceContainerHighest = Color(0xFFF2DDF0)
)

private val AmoraDarkColors = darkColorScheme(
    primary = Color(0xFFFF7A9C),
    onPrimary = Color(0xFF4D0020),
    primaryContainer = Color(0xFF7E1B44),
    onPrimaryContainer = Color(0xFFFFD9E4),
    secondary = Color(0xFFD0B4FF),
    onSecondary = Color(0xFF3C0F80),
    secondaryContainer = Color(0xFF53308E),
    onSecondaryContainer = Color(0xFFEBDDFF),
    tertiary = Color(0xFFF0A8F7),
    onTertiary = Color(0xFF560A60),
    tertiaryContainer = Color(0xFF7A2285),
    onTertiaryContainer = Color(0xFFFBD5FF),
    background = Color(0xFF160A1D),
    onBackground = Color(0xFFF1E3F5),
    surface = Color(0xFF160A1D),
    onSurface = Color(0xFFF1E3F5),
    surfaceVariant = Color(0xFF3B2745),
    onSurfaceVariant = Color(0xFFD8C1DE),
    outline = Color(0xFFA38BAA),
    outlineVariant = Color(0xFF4B3655),
    surfaceContainerLowest = Color(0xFF100717),
    surfaceContainerLow = Color(0xFF1E1226),
    surfaceContainer = Color(0xFF24162D),
    surfaceContainerHigh = Color(0xFF2F1F39),
    surfaceContainerHighest = Color(0xFF3A2845)
)

// Soft, deeply rounded corners for cards, dialogs, menus and text fields
private val AmoraShapes = Shapes(
    extraSmall = RoundedCornerShape(16.dp),
    small = RoundedCornerShape(20.dp),
    medium = RoundedCornerShape(24.dp),
    large = RoundedCornerShape(28.dp),
    extraLarge = RoundedCornerShape(32.dp)
)

// Follows the device setting: light or dark mode switches automatically.
// The Amora rose-purple palette is used by default. Set dynamicColor = true
// to use wallpaper colors (Material You) on Android 12 and newer instead.
@Composable
fun AmoraTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    dynamicColor: Boolean = false,
    content: @Composable () -> Unit
) {
    val colorScheme = when {
        dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
            val context = LocalContext.current
            if (darkTheme) {
                dynamicDarkColorScheme(context)
            } else {
                dynamicLightColorScheme(context)
            }
        }
        darkTheme -> AmoraDarkColors
        else -> AmoraLightColors
    }
    MaterialTheme(
        colorScheme = colorScheme,
        shapes = AmoraShapes,
        content = content
    )
}

// ---------------------------------------------------------------------------
// Reusable gradient pieces
// ---------------------------------------------------------------------------

// A soft wash behind every screen
@Composable
fun appBackgroundBrush(): Brush {
    val scheme = MaterialTheme.colorScheme
    return Brush.verticalGradient(
        listOf(
            scheme.background,
            scheme.primaryContainer.copy(alpha = 0.45f),
            scheme.secondaryContainer.copy(alpha = 0.35f)
        )
    )
}

// Pill-shaped button with the Amora gradient. Same parameters as Button.
@Composable
fun GradientButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable RowScope.() -> Unit
) {
    val shape = RoundedCornerShape(28.dp)
    val fill = if (enabled) {
        Modifier.background(AmoraGradient, shape)
    } else {
        Modifier.background(
            MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f),
            shape
        )
    }
    val contentColor = if (enabled) {
        Color.White
    } else {
        MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
    }
    Row(
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(shape)
            .then(fill)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        CompositionLocalProvider(LocalContentColor provides contentColor) {
            ProvideTextStyle(MaterialTheme.typography.labelLarge) {
                content()
            }
        }
    }
}

// Gradient top bar with rounded bottom corners. Content is white.
@Composable
fun GradientBar(content: @Composable RowScope.() -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(bottomStart = 28.dp, bottomEnd = 28.dp))
            .background(AmoraGradient)
            .padding(horizontal = 8.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        CompositionLocalProvider(LocalContentColor provides Color.White) {
            content()
        }
    }
}
AMORA_EOF

# 11. Create Models.kt
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/Models.kt
package Com.DR.AmoraDating

data class UserProfile(
    val id: String = "",
    val name: String = "",
    val age: Int = 24,
    val gender: String = "male",
    val city: String = "",
    val profession: String = "",
    val statusTag: String = "💖 Searching for Love",
    val bio: String = "",
    val photoUrl: String = "",
    val interests: List<String> = listOf("Music", "Travel"),
    val online: Boolean = true,
    // True for built-in sample profiles. These are NOT real users and are labelled as such in the UI.
    val demo: Boolean = false
)

data class ChatMessage(
    val id: String = "",
    val sender: String = "me",
    val text: String = "",
    val time: String = "Now",
    val liked: Boolean = false
)

object AmoraData {
    // Plug in your live Payment Gateway URL (Razorpay / Cashfree / Stripe) when ready
    const val PAYMENT_GATEWAY_URL = ""
    const val PLAN_PRICE_INR = 99
    const val FREE_MESSAGE_LIMIT = 5

    val STATUS_TAGS = listOf(
        "💖 Searching for Love",
        "🤝 Searching for Friends",
        "💑 In a Relationship",
        "✨ Happily Single",
        "💍 Ready for Commitment",
        "☕ Coffee & Casual Dates",
        "💬 Just Here to Chat",
        "✈️ Travel Partner"
    )

    val ALL_INTERESTS = listOf(
        "Music", "Travel", "Movies", "Coffee", "Cooking",
        "Fitness", "Books", "Photography", "Cricket", "Art", "Gaming", "Dance"
    )

    val SAMPLE_PROFILES: List<UserProfile> = listOf(
        UserProfile(
            id = "p1", name = "Ananya Sharma", age = 24, gender = "female",
            city = "Guwahati", profession = "Graphic Designer",
            statusTag = "💖 Searching for Love",
            bio = "Chai lover who enjoys mountain trips and genuine conversations.",
            photoUrl = "https://images.pexels.com/photos/16605844/pexels-photo-16605844.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Art", "Travel", "Music", "Coffee"), online = true
        ),
        UserProfile(
            id = "p2", name = "Aarav Verma", age = 26, gender = "male",
            city = "Delhi", profession = "Software Engineer",
            statusTag = "💍 Ready for Commitment",
            bio = "Coding, cricket, and late-night coffee. Looking for meaningful chats.",
            photoUrl = "https://images.pexels.com/photos/39474045/pexels-photo-39474045.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Cricket", "Coffee", "Movies", "Fitness"), online = true
        ),
        UserProfile(
            id = "p3", name = "Priya Nair", age = 23, gender = "female",
            city = "Bengaluru", profession = "Data Analyst",
            statusTag = "☕ Coffee & Casual Dates",
            bio = "Books, cafe hopping, and street photography are my favorite things.",
            photoUrl = "https://images.pexels.com/photos/39002915/pexels-photo-39002915.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Books", "Photography", "Coffee", "Travel"), online = true
        ),
        UserProfile(
            id = "p4", name = "Kabir Mehta", age = 27, gender = "male",
            city = "Mumbai", profession = "Music Producer",
            statusTag = "🤝 Searching for Friends",
            bio = "Playing guitar, evening walks by the sea, and making indie tracks.",
            photoUrl = "https://images.pexels.com/photos/18176286/pexels-photo-18176286.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Music", "Photography", "Movies", "Travel"), online = false
        ),
        UserProfile(
            id = "p5", name = "Riya Das", age = 22, gender = "female",
            city = "Kolkata", profession = "MBA Student",
            statusTag = "✨ Happily Single",
            bio = "Dance, street food, and classic Bollywood movies. Always smiling!",
            photoUrl = "https://images.pexels.com/photos/18451847/pexels-photo-18451847.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Dance", "Movies", "Cooking", "Music"), online = true
        ),
        UserProfile(
            id = "p6", name = "Rohan Joshi", age = 25, gender = "male",
            city = "Pune", profession = "Architect",
            statusTag = "✈️ Travel Partner",
            bio = "Trekking, cooking new recipes, and weekend road trips.",
            photoUrl = "https://images.pexels.com/photos/39264623/pexels-photo-39264623.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Travel", "Cooking", "Fitness", "Art"), online = true
        ),
        UserProfile(
            id = "p7", name = "Meera Rajput", age = 25, gender = "female",
            city = "Jaipur", profession = "Fashion Stylist",
            statusTag = "💑 In a Relationship",
            bio = "In love with art, colors, and Jaipur heritage.",
            photoUrl = "https://images.pexels.com/photos/26423890/pexels-photo-26423890.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Art", "Photography", "Travel", "Books"), online = false
        ),
        UserProfile(
            id = "p8", name = "Vihaan Singh", age = 24, gender = "male",
            city = "Chandigarh", profession = "Fitness Coach",
            statusTag = "💬 Just Here to Chat",
            bio = "Morning runs, gaming nights, and Punjabi playlists.",
            photoUrl = "https://images.pexels.com/photos/18304918/pexels-photo-18304918.jpeg?auto=compress&cs=tinysrgb&w=600",
            interests = listOf("Fitness", "Gaming", "Music", "Cricket"), online = true
        )
    ).map { it.copy(demo = true) }

    fun computeMatchScore(me: UserProfile, other: UserProfile): Int {
        var score = 70
        val shared = other.interests.count { it in me.interests }
        score += (shared * 6).coerceAtMost(18)
        if (other.statusTag == me.statusTag) score += 5
        if (other.online) score += 4
        if (me.city.isNotBlank() && other.city.equals(me.city, ignoreCase = true)) score += 5
        return score.coerceAtMost(99)
    }

    fun getOppositeGenderMatches(
        me: UserProfile,
        allProfiles: List<UserProfile>,
        blockedIds: Set<String>
    ): List<Pair<UserProfile, Int>> {
        val targetGender = when (me.gender) {
            "male" -> "female"
            "female" -> "male"
            else -> "all"
        }
        return allProfiles
            .filter { it.id !in blockedIds && it.id != me.id }
            .filter { targetGender == "all" || it.gender == targetGender }
            .map { it to computeMatchScore(me, it) }
            .sortedByDescending { it.second }
    }

    // Whole-word matching so ordinary words such as "cupid" or "hotpot" are not flagged
    private val SCAM_REGEX = Regex(
        "\\b(otp|upi|cvv|password|bank\\s*account|send\\s*money|paytm\\s*pin)\\b|bit\\.ly|https?://",
        RegexOption.IGNORE_CASE
    )

    fun containsScamPattern(text: String): Boolean = SCAM_REGEX.containsMatchIn(text)
}
AMORA_EOF

# 11b. Create ProfileStore.kt (persistent profile storage on the device)
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/ProfileStore.kt
package Com.DR.AmoraDating

import android.content.Context

// User id used when the app runs without any Firebase account (offline mode)
const val OFFLINE_USER_ID = "local"

// Saves the profile on the device so the onboarding form is only filled once.
// Every value is stored per user id, so several accounts can share one phone.
class ProfileStore(context: Context) {
    private val prefs = context.applicationContext
        .getSharedPreferences("amora_store", Context.MODE_PRIVATE)

    private fun key(uid: String, field: String): String {
        return "u." + uid + "." + field
    }

    fun isOfflineMode(): Boolean {
        return prefs.getBoolean("offline_mode", false)
    }

    fun setOfflineMode(enabled: Boolean) {
        prefs.edit().putBoolean("offline_mode", enabled).apply()
    }

    fun isAnalyticsEnabled(): Boolean {
        return prefs.getBoolean("analytics_enabled", true)
    }

    fun setAnalyticsEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("analytics_enabled", enabled).apply()
    }

    fun save(uid: String, p: UserProfile) {
        prefs.edit()
            .putBoolean(key(uid, "saved"), true)
            .putString(key(uid, "name"), p.name)
            .putInt(key(uid, "age"), p.age)
            .putString(key(uid, "gender"), p.gender)
            .putString(key(uid, "city"), p.city)
            .putString(key(uid, "profession"), p.profession)
            .putString(key(uid, "statusTag"), p.statusTag)
            .putString(key(uid, "bio"), p.bio)
            .putString(key(uid, "interests"), p.interests.joinToString("|"))
            .apply()
    }

    fun load(uid: String): UserProfile? {
        if (!prefs.getBoolean(key(uid, "saved"), false)) return null
        val name = prefs.getString(key(uid, "name"), "") ?: ""
        if (name.isBlank()) return null
        val interests = (prefs.getString(key(uid, "interests"), "") ?: "")
            .split("|")
            .filter { it.isNotBlank() }
        return UserProfile(
            id = uid,
            name = name,
            age = prefs.getInt(key(uid, "age"), 24),
            gender = prefs.getString(key(uid, "gender"), "male") ?: "male",
            city = prefs.getString(key(uid, "city"), "") ?: "",
            profession = prefs.getString(key(uid, "profession"), "") ?: "",
            statusTag = prefs.getString(key(uid, "statusTag"), "")
                ?: AmoraData.STATUS_TAGS.first(),
            bio = prefs.getString(key(uid, "bio"), "") ?: "",
            interests = interests
        )
    }

    fun saveBlocked(uid: String, ids: List<String>) {
        prefs.edit()
            .putString(key(uid, "blocked"), ids.joinToString("|"))
            .apply()
    }

    fun loadBlocked(uid: String): List<String> {
        return (prefs.getString(key(uid, "blocked"), "") ?: "")
            .split("|")
            .filter { it.isNotBlank() }
    }
}
AMORA_EOF

# 11c. Create Analytics.kt (custom Firebase Analytics events)
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/Analytics.kt
package Com.DR.AmoraDating

import android.content.Context
import android.os.Bundle
import com.google.firebase.analytics.FirebaseAnalytics

// Custom analytics events (Firebase Analytics).
// Names, emails, bios and message texts are never logged.
object Analytics {
    private var analytics: FirebaseAnalytics? = null

    fun init(context: Context) {
        if (analytics != null) return
        analytics = try {
            FirebaseAnalytics.getInstance(context.applicationContext)
        } catch (e: Exception) {
            null
        }
    }

    fun setEnabled(enabled: Boolean) {
        analytics?.setAnalyticsCollectionEnabled(enabled)
    }

    fun setUser(uid: String?, accountType: String) {
        val fa = analytics ?: return
        fa.setUserId(uid)
        fa.setUserProperty("account_type", accountType)
    }

    fun log(name: String, vararg params: Pair<String, Any>) {
        val fa = analytics ?: return
        val bundle = Bundle()
        for (param in params) {
            val value = param.second
            if (value is Int) {
                bundle.putLong(param.first, value.toLong())
            } else if (value is Long) {
                bundle.putLong(param.first, value)
            } else if (value is Boolean) {
                bundle.putString(param.first, if (value) "true" else "false")
            } else {
                bundle.putString(param.first, value.toString().take(100))
            }
        }
        fa.logEvent(name, bundle)
    }
}
AMORA_EOF

# 11d. Create GeminiClient.kt (Gemini API over HTTPS)
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/GeminiClient.kt
package Com.DR.AmoraDating

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

class GeminiException(message: String) : Exception(message)

// Calls the Gemini API over HTTPS. The key is injected at build time
// (GEMINI_API_KEY secret) and is never stored in the repository.
object GeminiClient {
    private const val MODEL = "gemini-3.5-flash-lite"
    private const val BASE_URL =
        "https://generativelanguage.googleapis.com/v1beta/models/"

    private const val MSG_NOT_SET_UP =
        "AI suggestions are not set up in this build."
    private const val MSG_NETWORK =
        "No network connection. Please try again."
    private const val MSG_FAILED =
        "AI suggestions failed. Please try again."
    private const val MSG_KEY =
        "The Gemini API key was rejected. Check the key in Google AI Studio."
    private const val MSG_DENIED =
        "The Gemini API key is not allowed to use this model. " +
            "Check its restrictions."
    private const val MSG_MODEL =
        "The AI model is not available. Please update the app."
    private const val MSG_BUSY =
        "The AI service is busy or the free quota is used up. " +
            "Try again later."
    private const val MSG_BLOCKED =
        "The AI did not return a usable answer. Please try again."

    private val LIST_PREFIX = Regex("^\\s*(\\d+[.)]|[-*\\u2022])\\s*")

    val isConfigured: Boolean
        get() = BuildConfig.GEMINI_API_KEY.isNotBlank()

    // Three short opening messages for a chat with `other`
    suspend fun icebreakers(me: UserProfile, other: UserProfile): List<String> {
        val prompt = buildString {
            append("You help people start friendly, respectful chats on a ")
            append("dating app. Write exactly 3 different opening messages, ")
            append("each at most 20 words, that I could send to ")
            append(clean(other.name))
            append(", who works as ")
            append(clean(other.profession))
            append(" and lives in ")
            append(clean(other.city))
            append(". Their bio: ")
            append(clean(other.bio, 200))
            append(". Their interests: ")
            append(clean(other.interests.joinToString(", ")))
            append(". My interests: ")
            append(clean(me.interests.joinToString(", ")))
            append(". Rules: no links, no requests for money or personal ")
            append("details, nothing sexual, no emojis. Return only the 3 ")
            append("messages, one per line, without numbering or quotes.")
        }
        val lines = generate(prompt, 1024)
            .lines()
            .map { cleanLine(it) }
            .filter { it.length in 3..200 && !AmoraData.containsScamPattern(it) }
            .take(3)
        if (lines.isEmpty()) {
            throw GeminiException(MSG_BLOCKED)
        }
        return lines
    }

    // A short first-person bio for the onboarding form
    suspend fun writeBio(profile: UserProfile): String {
        val prompt = buildString {
            append("Write a warm, honest dating profile bio in the first ")
            append("person, at most 40 words, for ")
            append(clean(profile.name))
            if (profile.age >= 18) {
                append(", age ").append(profile.age)
            }
            if (profile.profession.isNotBlank()) {
                append(", who works as ").append(clean(profile.profession))
            }
            if (profile.city.isNotBlank()) {
                append(", living in ").append(clean(profile.city))
            }
            append(". Interests: ")
            append(clean(profile.interests.joinToString(", ")))
            append(". Rules: no links, no contact details, nothing sexual, ")
            append("no emojis. Return only the bio text.")
        }
        val bio = generate(prompt, 1024).trim().trim('"', '\u201C', '\u201D')
        if (bio.isEmpty() || AmoraData.containsScamPattern(bio)) {
            throw GeminiException(MSG_BLOCKED)
        }
        return bio.take(300)
    }

    private const val PERSONA =
        "You are Amora AI, a friendly dating coach inside the Amora app " +
            "for adults aged 18 and over. Give short, practical, respectful " +
            "advice (under 120 words) about profiles, conversations and " +
            "dates. Never ask for or share phone numbers, bank, UPI or OTP " +
            "details. Encourage meeting in public places and telling a " +
            "friend. Politely refuse sexual, harassing or deceptive requests."

    // Conversation with Amora AI. Each turn is (role, text), where role is
    // "user" or "model".
    suspend fun chat(history: List<Pair<String, String>>): String {
        if (!isConfigured) {
            throw GeminiException(MSG_NOT_SET_UP)
        }
        return withContext(Dispatchers.IO) {
            try {
                post(buildChatBody(history))
            } catch (e: GeminiException) {
                throw e
            } catch (e: IOException) {
                throw GeminiException(MSG_NETWORK)
            } catch (e: Exception) {
                throw GeminiException(MSG_FAILED)
            }
        }
    }

    private fun buildChatBody(history: List<Pair<String, String>>): String {
        val turns = history.takeLast(14).dropWhile { it.first != "user" }
        val contents = JSONArray()
        for (turn in turns) {
            val part = JSONObject().put("text", turn.second.take(1500))
            contents.put(
                JSONObject()
                    .put("role", turn.first)
                    .put("parts", JSONArray().put(part))
            )
        }
        val system = JSONObject()
            .put("parts", JSONArray().put(JSONObject().put("text", PERSONA)))
        return JSONObject()
            .put("systemInstruction", system)
            .put("contents", contents)
            .put("generationConfig", JSONObject().put("maxOutputTokens", 700))
            .toString()
    }

    private fun clean(text: String, max: Int = 120): String {
        return text.replace("\n", " ").trim().take(max)
    }

    private fun cleanLine(line: String): String {
        return line.replace(LIST_PREFIX, "").trim().trim('"', '\u201C', '\u201D')
    }

    private suspend fun generate(prompt: String, maxTokens: Int): String {
        if (!isConfigured) {
            throw GeminiException(MSG_NOT_SET_UP)
        }
        return withContext(Dispatchers.IO) {
            request(prompt, maxTokens)
        }
    }

    // Blocking call: always run on Dispatchers.IO
    private fun request(prompt: String, maxTokens: Int): String {
        try {
            return post(buildBody(prompt, maxTokens))
        } catch (e: GeminiException) {
            throw e
        } catch (e: IOException) {
            throw GeminiException(MSG_NETWORK)
        } catch (e: Exception) {
            throw GeminiException(MSG_FAILED)
        }
    }

    private fun buildBody(prompt: String, maxTokens: Int): String {
        val part = JSONObject().put("text", prompt)
        val content = JSONObject().put("parts", JSONArray().put(part))
        // Gemini 3.x models reject temperature, top_p and top_k
        val config = JSONObject().put("maxOutputTokens", maxTokens)
        return JSONObject()
            .put("contents", JSONArray().put(content))
            .put("generationConfig", config)
            .toString()
    }

    private fun post(body: String): String {
        val connection = URL(BASE_URL + MODEL + ":generateContent")
            .openConnection() as HttpURLConnection
        return try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty(
                "x-goog-api-key",
                BuildConfig.GEMINI_API_KEY
            )
            connection.outputStream.use { out ->
                out.write(body.toByteArray(Charsets.UTF_8))
            }
            val code = connection.responseCode
            val stream = if (code in 200..299) {
                connection.inputStream
            } else {
                connection.errorStream
            }
            val text = stream?.bufferedReader()?.use { it.readText() } ?: ""
            if (code !in 200..299) {
                throw GeminiException(errorMessage(code, text))
            }
            parseText(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun errorMessage(code: Int, body: String): String {
        val detail = try {
            JSONObject(body).optJSONObject("error")
                ?.optString("message", "") ?: ""
        } catch (e: Exception) {
            ""
        }
        if (code == 400 && detail.contains("API key", ignoreCase = true)) {
            return MSG_KEY
        }
        if (code == 401 || code == 403) {
            return MSG_DENIED
        }
        if (code == 404) {
            return MSG_MODEL
        }
        if (code == 429) {
            return MSG_BUSY
        }
        return "AI suggestions are unavailable right now (error " + code + ")."
    }

    private fun parseText(json: String): String {
        val root = JSONObject(json)
        val candidates = root.optJSONArray("candidates")
        if (candidates == null || candidates.length() == 0) {
            throw GeminiException(MSG_BLOCKED)
        }
        val parts = candidates.getJSONObject(0)
            .optJSONObject("content")
            ?.optJSONArray("parts")
        val out = StringBuilder()
        if (parts != null) {
            for (i in 0 until parts.length()) {
                out.append(parts.getJSONObject(i).optString("text", ""))
            }
        }
        val text = out.toString().trim()
        if (text.isEmpty()) {
            throw GeminiException(MSG_BLOCKED)
        }
        return text
    }
}
AMORA_EOF

# 12. Create FirebaseRepo.kt
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/FirebaseRepo.kt
package Com.DR.AmoraDating

import android.app.Application
import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions

object FirebaseRepo {
    private const val PACKAGE_NAME = "Com.amoradatingapp"

    private const val MSG_NO_CONFIG =
        "Firebase is not configured: google-services.json " +
            "was missing from this build."
    private const val MSG_AUTH_NOT_SET_UP =
        "Firebase Authentication is not set up for this project. " +
            "In the Firebase Console open Authentication, tap " +
            "Get started and enable a sign-in provider."
    private const val MSG_METHOD_DISABLED =
        "This sign-in method is disabled. In the Firebase Console " +
            "open Authentication, Sign-in method, and enable " +
            "Email/Password (and Anonymous for guests)."
    private const val MSG_API_KEY =
        "The Firebase API key was rejected. Check the key " +
            "restrictions in Google Cloud Console."
    private const val MSG_NETWORK =
        "No network connection. Please try again when you are online."
    private const val MSG_BAD_CREDENTIALS = "Wrong email or password."
    private const val MSG_EMAIL_IN_USE =
        "That email is already registered. Try signing in."
    private const val MSG_BAD_EMAIL = "Enter a valid email address."
    private const val MSG_WEAK_PASSWORD =
        "Password must be at least 6 characters."
    private const val MSG_TOO_MANY =
        "Too many attempts. Please try again later."
    private const val MSG_RULES =
        "The cloud database rules block this account. In the Firebase " +
            "Console open Firestore, Rules, and let signed-in users " +
            "read and write their own profile."
    private const val MSG_NO_DATABASE =
        "Create a Firestore database in the Firebase Console."
    private const val MSG_DB_OFFLINE =
        "The cloud database is unreachable. Your profile is saved " +
            "on this device and will sync when you are online."

    private fun authOrNull(): FirebaseAuth? {
        return try {
            FirebaseAuth.getInstance()
        } catch (e: Exception) {
            null
        }
    }

    private fun dbOrNull(): FirebaseFirestore? {
        return try {
            FirebaseFirestore.getInstance()
        } catch (e: Exception) {
            null
        }
    }

    val currentUid: String?
        get() = authOrNull()?.currentUser?.uid

    val currentEmail: String?
        get() {
            val email = authOrNull()?.currentUser?.email
            if (email.isNullOrBlank()) return null
            return email
        }

    val isAnonymous: Boolean
        get() = authOrNull()?.currentUser?.isAnonymous == true

    // ---------------------------------------------------------------
    // Start-up status. Settings shows it, so a failed connection is visible.
    // ---------------------------------------------------------------

    var initMessage: String = "Firebase has not started yet."
        private set

    val isInitialized: Boolean
        get() {
            return try {
                FirebaseApp.getInstance()
                true
            } catch (e: IllegalStateException) {
                false
            }
        }

    val projectId: String
        get() {
            return try {
                FirebaseApp.getInstance().options.projectId ?: ""
            } catch (e: IllegalStateException) {
                ""
            }
        }

    val statusText: String
        get() {
            if (!isInitialized) return initMessage
            return "Ready (" + projectId + ")"
        }

    // Called from AmoraApplication.onCreate, before any screen is shown
    fun ensureInitialized(context: Context) {
        try {
            if (FirebaseApp.getApps(context).isEmpty()) {
                // Normally the Google Services plugin has already done this
                val app = FirebaseApp.initializeApp(context)
                initMessage = if (app == null) {
                    "Firebase is not configured: google-services.json " +
                        "was not processed into this build."
                } else {
                    "Firebase started."
                }
            } else {
                initMessage = "Firebase started."
            }
        } catch (e: Exception) {
            initMessage = "Firebase failed to start: " +
                (e.message ?: e.javaClass.simpleName)
        }
    }

    // ---------------------------------------------------------------
    // Accounts. Each callback receives (uid, errorMessage).
    // ---------------------------------------------------------------

    fun signInWithEmail(
        email: String,
        password: String,
        onResult: (String?, String?) -> Unit
    ) {
        val auth = authOrNull()
        if (auth == null) {
            onResult(null, MSG_NO_CONFIG)
            return
        }
        auth.signInWithEmailAndPassword(email, password)
            .addOnSuccessListener { result ->
                onResult(result.user?.uid, null)
            }
            .addOnFailureListener { e ->
                onResult(null, describeAuthError(e))
            }
    }

    fun registerWithEmail(
        email: String,
        password: String,
        onResult: (String?, String?) -> Unit
    ) {
        val auth = authOrNull()
        if (auth == null) {
            onResult(null, MSG_NO_CONFIG)
            return
        }
        auth.createUserWithEmailAndPassword(email, password)
            .addOnSuccessListener { result ->
                onResult(result.user?.uid, null)
            }
            .addOnFailureListener { e ->
                onResult(null, describeAuthError(e))
            }
    }

    fun signInAsGuest(onResult: (String?, String?) -> Unit) {
        val auth = authOrNull()
        if (auth == null) {
            onResult(null, MSG_NO_CONFIG)
            return
        }
        auth.signInAnonymously()
            .addOnSuccessListener { result ->
                onResult(result.user?.uid, null)
            }
            .addOnFailureListener { e ->
                onResult(null, describeAuthError(e))
            }
    }

    fun signOut() {
        authOrNull()?.signOut()
    }

    // onResult receives null on success, otherwise an error message.
    fun sendPasswordReset(email: String, onResult: (String?) -> Unit) {
        val auth = authOrNull()
        if (auth == null) {
            onResult(MSG_NO_CONFIG)
            return
        }
        auth.sendPasswordResetEmail(email)
            .addOnSuccessListener {
                onResult(null)
            }
            .addOnFailureListener { e ->
                onResult(describeAuthError(e))
            }
    }

    // ---------------------------------------------------------------
    // Profile data in Firestore: users/<uid>
    // ---------------------------------------------------------------

    fun setOnlineStatus(isOnline: Boolean) {
        val uid = currentUid ?: return
        val db = dbOrNull() ?: return
        val data = hashMapOf(
            "online" to isOnline,
            "packageName" to PACKAGE_NAME,
            "lastSeen" to FieldValue.serverTimestamp()
        )
        db.collection("users").document(uid)
            .set(data, SetOptions.merge())
    }

    // onDone receives null on success, otherwise an error message.
    fun saveUserProfile(
        profile: UserProfile,
        onDone: (String?) -> Unit = {}
    ) {
        val uid = currentUid
        val db = dbOrNull()
        if (uid == null || db == null) {
            onDone(MSG_NO_CONFIG)
            return
        }
        val map = hashMapOf(
            "id" to uid,
            "name" to profile.name,
            "age" to profile.age,
            "gender" to profile.gender,
            "city" to profile.city,
            "profession" to profile.profession,
            "statusTag" to profile.statusTag,
            "bio" to profile.bio,
            "interests" to profile.interests,
            "online" to true,
            "packageName" to PACKAGE_NAME,
            "updatedAt" to FieldValue.serverTimestamp()
        )
        db.collection("users").document(uid)
            .set(map, SetOptions.merge())
            .addOnSuccessListener {
                onDone(null)
            }
            .addOnFailureListener { e ->
                onDone(describeFirestoreError(e))
            }
    }

    // Reads the saved profile. Gives (null, null) when none exists yet.
    fun loadProfile(uid: String, onResult: (UserProfile?, String?) -> Unit) {
        val db = dbOrNull()
        if (db == null) {
            onResult(null, MSG_NO_CONFIG)
            return
        }
        db.collection("users").document(uid).get()
            .addOnSuccessListener { doc ->
                onResult(profileFrom(uid, doc), null)
            }
            .addOnFailureListener { e ->
                onResult(null, describeFirestoreError(e))
            }
    }

    private fun profileFrom(uid: String, doc: DocumentSnapshot): UserProfile? {
        if (!doc.exists()) return null
        // setOnlineStatus creates a document without a name; ignore that one
        val name = doc.getString("name") ?: ""
        if (name.isBlank()) return null
        val interests = (doc.get("interests") as? List<*>)
            ?.filterIsInstance<String>() ?: emptyList()
        return UserProfile(
            id = uid,
            name = name,
            age = (doc.getLong("age") ?: 24L).toInt(),
            gender = doc.getString("gender") ?: "male",
            city = doc.getString("city") ?: "",
            profession = doc.getString("profession") ?: "",
            statusTag = doc.getString("statusTag")
                ?: AmoraData.STATUS_TAGS.first(),
            bio = doc.getString("bio") ?: "",
            interests = interests
        )
    }

    fun sendMessageToCloud(targetProfileId: String, message: ChatMessage) {
        val uid = currentUid ?: return
        val db = dbOrNull() ?: return
        val roomId = listOf(uid, targetProfileId).sorted().joinToString("_")
        val map = hashMapOf(
            "id" to message.id,
            "fromUid" to uid,
            "toProfileId" to targetProfileId,
            "text" to message.text,
            "time" to message.time,
            "packageName" to PACKAGE_NAME,
            "createdAt" to FieldValue.serverTimestamp()
        )
        db.collection("chats").document(roomId)
            .collection("messages").add(map)
    }

    fun reportUser(targetProfileId: String, reason: String) {
        val db = dbOrNull() ?: return
        val uid = currentUid ?: "anonymous"
        val map = hashMapOf(
            "reporterUid" to uid,
            "targetProfileId" to targetProfileId,
            "reason" to reason,
            "packageName" to PACKAGE_NAME,
            "createdAt" to FieldValue.serverTimestamp()
        )
        db.collection("reports").add(map)
    }

    // ---------------------------------------------------------------
    // Error messages
    // ---------------------------------------------------------------

    private fun describeAuthError(e: Exception): String {
        val raw = e.localizedMessage ?: e.message ?: e.javaClass.simpleName
        if (raw.contains("CONFIGURATION_NOT_FOUND", ignoreCase = true)) {
            return MSG_AUTH_NOT_SET_UP
        }
        if (raw.contains("OPERATION_NOT_ALLOWED", ignoreCase = true) ||
            raw.contains("not allowed", ignoreCase = true)
        ) {
            return MSG_METHOD_DISABLED
        }
        if (raw.contains("at least 6", ignoreCase = true) ||
            raw.contains("WEAK_PASSWORD", ignoreCase = true)
        ) {
            return MSG_WEAK_PASSWORD
        }
        if (raw.contains("already in use", ignoreCase = true)) {
            return MSG_EMAIL_IN_USE
        }
        if (raw.contains("badly formatted", ignoreCase = true)) {
            return MSG_BAD_EMAIL
        }
        if (raw.contains("credential", ignoreCase = true) ||
            raw.contains("password is invalid", ignoreCase = true) ||
            raw.contains("no user record", ignoreCase = true)
        ) {
            return MSG_BAD_CREDENTIALS
        }
        if (raw.contains("too many", ignoreCase = true)) {
            return MSG_TOO_MANY
        }
        if (raw.contains("API key", ignoreCase = true) ||
            raw.contains("API_KEY", ignoreCase = true)
        ) {
            return MSG_API_KEY
        }
        if (raw.contains("network", ignoreCase = true)) {
            return MSG_NETWORK
        }
        return "Sign-in failed: " + raw
    }

    private fun describeFirestoreError(e: Exception): String {
        val raw = e.localizedMessage ?: e.message ?: e.javaClass.simpleName
        if (raw.contains("PERMISSION_DENIED", ignoreCase = true)) {
            return MSG_RULES
        }
        if (raw.contains("NOT_FOUND", ignoreCase = true) ||
            raw.contains("does not exist", ignoreCase = true)
        ) {
            return MSG_NO_DATABASE
        }
        if (raw.contains("offline", ignoreCase = true) ||
            raw.contains("UNAVAILABLE", ignoreCase = true)
        ) {
            return MSG_DB_OFFLINE
        }
        return "Cloud sync failed: " + raw
    }
}

// Runs before any screen: makes sure Firebase is started and records the result
class AmoraApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        FirebaseRepo.ensureInitialized(this)
    }
}
AMORA_EOF

# 13. Create AmoraViewModel.kt
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/AmoraViewModel.kt
package Com.DR.AmoraDating

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

enum class SendResult { SENT, EMPTY, SCAM, LIMIT }

// LOADING: checking the saved session / profile
// LOGIN: nobody is signed in
// ONBOARDING: signed in but no profile saved yet
// MAIN: profile exists, show the matching screens
enum class Stage { LOADING, LOGIN, ONBOARDING, MAIN }

private const val OFFLINE_MESSAGE =
    "Offline mode: your profile is saved on this device only."

class AmoraViewModel(application: Application) : AndroidViewModel(application) {

    private val store = ProfileStore(application)

    var stage by mutableStateOf(Stage.LOADING)
        private set

    var userId by mutableStateOf("")
        private set

    var authBusy by mutableStateOf(false)
        private set

    var authError by mutableStateOf("")
        private set

    var authInfo by mutableStateOf("")
        private set

    var me by mutableStateOf(UserProfile(id = "me"))
        private set

    // Empty when everything is fine; otherwise shown in a banner
    var cloudMessage by mutableStateOf("")
        private set

    // Only set this to true after you have verified a real payment on your own backend
    var isPremium by mutableStateOf(false)
        private set

    // Compose state behind the analytics switch
    private var analyticsOn by mutableStateOf(store.isAnalyticsEnabled())

    // Changing this saves the choice and turns analytics collection on or off
    var analyticsEnabled: Boolean
        get() = analyticsOn
        set(value) {
            analyticsOn = value
            store.setAnalyticsEnabled(value)
            Analytics.setEnabled(value)
        }

    // Conversation with Amora AI (kept in memory while the app is open)
    val aiMessages = mutableStateListOf<ChatMessage>()

    var aiChatBusy by mutableStateOf(false)
        private set

    var aiChatError by mutableStateOf("")
        private set

    val blockedIds = mutableStateListOf<String>()
    val messages = mutableStateMapOf<String, List<ChatMessage>>()

    private val demoReplies = listOf(
        "Hey! Nice to meet you 😊",
        "That sounds fun! Tell me more.",
        "Haha, I like your vibe.",
        "What do you usually do on weekends?",
        "Interesting! I'd love to hear the story behind that."
    )

    val isOffline: Boolean
        get() = userId == OFFLINE_USER_ID

    val isGuestOrOffline: Boolean
        get() = isOffline || FirebaseRepo.isAnonymous

    val accountLabel: String
        get() {
            if (isOffline) return "Offline mode (this device only)"
            val email = FirebaseRepo.currentEmail
            if (email != null) return email
            return "Guest account"
        }

    init {
        Analytics.init(application)
        Analytics.setEnabled(analyticsEnabled)
        bootstrap()
    }

    // "email", "guest" or "offline"; used for analytics only
    private fun accountType(uid: String): String {
        if (uid == OFFLINE_USER_ID) return "offline"
        if (FirebaseRepo.isAnonymous) return "guest"
        return "email"
    }

    // ---------------------------------------------------------------
    // Start-up: restore the saved session and skip onboarding when a
    // profile already exists.
    // ---------------------------------------------------------------

    private fun bootstrap() {
        val uid = FirebaseRepo.currentUid
        if (uid != null) {
            Analytics.log("session_restored", "account_type" to accountType(uid))
            onSignedIn(uid)
        } else if (store.isOfflineMode()) {
            Analytics.log("session_restored", "account_type" to "offline")
            onSignedIn(OFFLINE_USER_ID)
        } else {
            stage = Stage.LOGIN
        }
    }

    private fun onSignedIn(uid: String) {
        userId = uid
        authBusy = false
        authError = ""
        authInfo = ""
        Analytics.setUser(
            if (uid == OFFLINE_USER_ID) null else uid,
            accountType(uid)
        )
        blockedIds.clear()
        blockedIds.addAll(store.loadBlocked(uid))
        messages.clear()
        cloudMessage = if (uid == OFFLINE_USER_ID) OFFLINE_MESSAGE else ""

        // 1. Profile saved on this device: go straight to the matching screens
        val saved = store.load(uid)
        if (saved != null) {
            me = saved
            stage = Stage.MAIN
            syncUp()
            return
        }
        // 2. No profile and no cloud account: onboarding
        if (uid == OFFLINE_USER_ID) {
            stage = Stage.ONBOARDING
            return
        }
        // 3. Signed in on a new device: look for the profile in Firestore
        stage = Stage.LOADING
        FirebaseRepo.loadProfile(uid) { remote, error ->
            if (userId == uid) {
                if (remote != null) {
                    store.save(uid, remote)
                    me = remote
                    stage = Stage.MAIN
                } else {
                    if (error != null) cloudMessage = error
                    stage = Stage.ONBOARDING
                }
            }
        }
    }

    // Pushes the local profile to Firestore (no-op in offline mode)
    private fun syncUp() {
        if (isOffline) return
        val uid = userId
        FirebaseRepo.saveUserProfile(me) { error ->
            if (userId == uid) cloudMessage = error ?: ""
        }
    }

    fun retrySync() {
        syncUp()
    }

    // ---------------------------------------------------------------
    // Accounts
    // ---------------------------------------------------------------

    fun signIn(email: String, password: String) {
        runAuth("password", false) { callback ->
            FirebaseRepo.signInWithEmail(email.trim(), password, callback)
        }
    }

    fun register(email: String, password: String) {
        runAuth("password", true) { callback ->
            FirebaseRepo.registerWithEmail(email.trim(), password, callback)
        }
    }

    fun resetPassword(email: String) {
        authError = ""
        authInfo = ""
        FirebaseRepo.sendPasswordReset(email.trim()) { error ->
            if (error == null) {
                authInfo = "Password reset email sent. Check your inbox."
                Analytics.log("password_reset_requested")
            } else {
                authError = error
            }
        }
    }

    // Guest = anonymous Firebase account. If that is not possible
    // (for example the console is not set up) the app keeps working in
    // offline mode with the profile stored on the device.
    fun continueAsGuest() {
        if (authBusy) return
        authBusy = true
        authError = ""
        authInfo = ""
        FirebaseRepo.signInAsGuest { uid, error ->
            if (uid != null) {
                store.setOfflineMode(false)
                Analytics.log("login", "method" to "guest")
                onSignedIn(uid)
            } else {
                store.setOfflineMode(true)
                Analytics.log(
                    "offline_mode_started",
                    "reason" to (error ?: "unknown").take(40)
                )
                onSignedIn(OFFLINE_USER_ID)
                cloudMessage = OFFLINE_MESSAGE + " " + (error ?: "")
            }
        }
    }

    private fun runAuth(
        method: String,
        isSignUp: Boolean,
        action: ((String?, String?) -> Unit) -> Unit
    ) {
        if (authBusy) return
        authBusy = true
        authError = ""
        authInfo = ""
        action { uid, error ->
            authBusy = false
            if (uid != null) {
                store.setOfflineMode(false)
                Analytics.log(if (isSignUp) "sign_up" else "login", "method" to method)
                onSignedIn(uid)
            } else {
                authError = error ?: "Sign-in failed."
                Analytics.log(
                    "auth_failed",
                    "method" to method,
                    "action" to (if (isSignUp) "sign_up" else "login"),
                    "reason" to authError.take(40)
                )
            }
        }
    }

    // ---------------------------------------------------------------
    // Offline mode -> online mode
    // ---------------------------------------------------------------

    // Tries to reach Firebase again from offline mode. On success the local
    // profile is copied to the new cloud account and the app goes online.
    fun goOnline() {
        if (!isOffline || authBusy) return
        authBusy = true
        Analytics.log("go_online_attempt")
        FirebaseRepo.signInAsGuest { uid, error ->
            authBusy = false
            if (uid != null) {
                val local = store.load(OFFLINE_USER_ID)
                if (local != null) store.save(uid, local.copy(id = uid))
                store.saveBlocked(uid, blockedIds.toList())
                store.setOfflineMode(false)
                Analytics.log("online_restored")
                onSignedIn(uid)
            } else {
                cloudMessage = OFFLINE_MESSAGE + " " + (error ?: "")
            }
        }
    }

    // Called every time the app comes to the foreground
    fun onAppStarted() {
        if (isOffline && stage == Stage.MAIN) goOnline()
    }

    // ---------------------------------------------------------------
    // Amora AI chat
    // ---------------------------------------------------------------

    fun askAmoraAi(question: String) {
        val text = question.trim()
        if (text.isEmpty() || aiChatBusy) return
        aiChatError = ""
        aiMessages.add(
            ChatMessage(
                id = System.nanoTime().toString(),
                sender = "me",
                text = text,
                time = now()
            )
        )
        if (!GeminiClient.isConfigured) {
            aiChatError = "AI is not set up in this build. Add the " +
                "GEMINI_API_KEY secret in GitHub and rebuild the app."
            return
        }
        aiChatBusy = true
        Analytics.log("ai_chat_message")
        val history = aiMessages.map { m ->
            Pair(if (m.sender == "me") "user" else "model", m.text)
        }
        viewModelScope.launch {
            try {
                val answer = GeminiClient.chat(history)
                aiMessages.add(
                    ChatMessage(
                        id = System.nanoTime().toString(),
                        sender = "ai",
                        text = answer,
                        time = now()
                    )
                )
                Analytics.log("ai_chat_reply", "success" to "true")
            } catch (e: GeminiException) {
                aiChatError = e.message ?: "Amora AI is unavailable."
                Analytics.log("ai_chat_reply", "success" to "false")
            }
            aiChatBusy = false
        }
    }

    fun clearAiChat() {
        aiMessages.clear()
        aiChatError = ""
    }

    fun signOut() {
        Analytics.log("logout", "account_type" to accountType(userId))
        FirebaseRepo.setOnlineStatus(false)
        FirebaseRepo.signOut()
        Analytics.setUser(null, "none")
        store.setOfflineMode(false)
        me = UserProfile(id = "me")
        blockedIds.clear()
        messages.clear()
        aiMessages.clear()
        aiChatError = ""
        userId = ""
        cloudMessage = ""
        authError = ""
        authInfo = ""
        authBusy = false
        stage = Stage.LOGIN
    }

    // ---------------------------------------------------------------
    // Profile
    // ---------------------------------------------------------------

    fun completeOnboarding(profile: UserProfile) {
        val saved = profile.copy(id = userId)
        me = saved
        store.save(userId, saved)
        stage = Stage.MAIN
        Analytics.log(
            "onboarding_complete",
            "interests_count" to saved.interests.size,
            "has_bio" to saved.bio.isNotBlank()
        )
        syncUp()
    }

    fun updateStatusTag(tag: String) {
        me = me.copy(statusTag = tag)
        store.save(userId, me)
        Analytics.log("status_updated")
        syncUp()
    }

    fun matches(): List<Pair<UserProfile, Int>> =
        AmoraData.getOppositeGenderMatches(me, AmoraData.SAMPLE_PROFILES, blockedIds.toSet())

    fun conversations(): List<UserProfile> =
        AmoraData.SAMPLE_PROFILES.filter { it.id !in blockedIds && !messages[it.id].isNullOrEmpty() }

    fun freeMessagesLeft(profileId: String): Int {
        val sent = (messages[profileId] ?: emptyList()).count { it.sender == "me" }
        return (AmoraData.FREE_MESSAGE_LIMIT - sent).coerceAtLeast(0)
    }

    fun send(profile: UserProfile, text: String): SendResult {
        val clean = text.trim()
        if (clean.isEmpty()) return SendResult.EMPTY
        if (AmoraData.containsScamPattern(clean)) {
            Analytics.log("message_blocked_scam")
            return SendResult.SCAM
        }
        if (!isPremium && freeMessagesLeft(profile.id) <= 0) {
            Analytics.log("free_limit_reached")
            return SendResult.LIMIT
        }

        val msg = ChatMessage(id = System.nanoTime().toString(), sender = "me", text = clean, time = now())
        append(profile.id, msg)
        Analytics.log("message_sent", "to_demo" to profile.demo)

        if (profile.demo) {
            // Demo profiles are not real people, so nothing is sent to the cloud; replies are canned.
            viewModelScope.launch {
                delay(1200)
                val n = (messages[profile.id] ?: emptyList()).size
                append(
                    profile.id,
                    ChatMessage(
                        id = System.nanoTime().toString(),
                        sender = profile.id,
                        text = demoReplies[n % demoReplies.size],
                        time = now()
                    )
                )
            }
        } else {
            FirebaseRepo.sendMessageToCloud(profile.id, msg)
        }
        return SendResult.SENT
    }

    fun toggleLike(profileId: String, messageId: String) {
        messages[profileId] = (messages[profileId] ?: emptyList()).map {
            if (it.id == messageId) it.copy(liked = !it.liked) else it
        }
    }

    fun block(profileId: String) {
        if (profileId !in blockedIds) blockedIds.add(profileId)
        store.saveBlocked(userId, blockedIds.toList())
        Analytics.log("user_blocked")
    }

    fun unblockAll() {
        blockedIds.clear()
        store.saveBlocked(userId, blockedIds.toList())
    }

    fun report(profileId: String, reason: String) {
        FirebaseRepo.reportUser(profileId, reason)
        Analytics.log("user_reported", "reason" to reason)
    }

    private fun append(profileId: String, msg: ChatMessage) {
        messages[profileId] = (messages[profileId] ?: emptyList()) + msg
    }

    private fun now(): String = SimpleDateFormat("hh:mm a", Locale.getDefault()).format(Date())
}
AMORA_EOF

# 14. Create MainActivity.kt (complete native Jetpack Compose UI)
cat << 'AMORA_EOF' > app/src/main/java/Com/DR/AmoraDating/MainActivity.kt
package Com.DR.AmoraDating

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.CallEnd
import androidx.compose.material.icons.filled.ChatBubble
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.MicOff
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val vm: AmoraViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            AmoraTheme {
                AmoraApp(vm, onExit = { finish() })
            }
        }
    }

    override fun onStart() {
        super.onStart()
        FirebaseRepo.setOnlineStatus(true)
        vm.onAppStarted()
    }

    override fun onStop() {
        FirebaseRepo.setOnlineStatus(false)
        super.onStop()
    }
}

// ---------------------------------------------------------------------------------------------
// Root navigation
// ---------------------------------------------------------------------------------------------

// Name of the visible screen, used for the screen_view analytics event
private fun screenNameFor(
    stage: Stage,
    tab: Int,
    chatWith: String?,
    inCall: Boolean,
    settingsPage: Int
): String {
    if (stage == Stage.LOADING) return "loading"
    if (stage == Stage.LOGIN) return "login"
    if (stage == Stage.ONBOARDING) return "onboarding"
    if (chatWith != null && inCall) return "call"
    if (chatWith != null) return "chat"
    if (settingsPage == 2) return "terms"
    if (settingsPage == 1) return "settings"
    if (tab == 1) return "chats"
    if (tab == 3) return "amora_ai"
    if (tab == 2) return "profile"
    return "discover"
}

@Composable
fun AmoraApp(vm: AmoraViewModel, onExit: () -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var chatWith by rememberSaveable { mutableStateOf<String?>(null) }
    var inCall by rememberSaveable { mutableStateOf(false) }
    // 0 = no settings page, 1 = Settings, 2 = Terms and conditions
    var settingsPage by rememberSaveable { mutableIntStateOf(0) }
    var showExit by rememberSaveable { mutableStateOf(false) }

    // Leaving the main screens (sign out, session ended) resets to Discover
    LaunchedEffect(vm.stage) {
        if (vm.stage != Stage.MAIN) {
            tab = 0
            chatWith = null
            inCall = false
            settingsPage = 0
            showExit = false
        }
    }

    val screenName = screenNameFor(vm.stage, tab, chatWith, inCall, settingsPage)
    LaunchedEffect(screenName) {
        Analytics.log("screen_view", "screen_name" to screenName)
    }

    // Back press order: call, chat, settings pages, other tabs -> Discover,
    // and on Discover ask before leaving the app.
    fun goBack() {
        if (inCall) {
            inCall = false
        } else if (chatWith != null) {
            chatWith = null
        } else if (settingsPage == 2) {
            settingsPage = 1
        } else if (settingsPage == 1) {
            settingsPage = 0
        } else if (tab != 0) {
            tab = 0
        } else {
            showExit = true
        }
    }

    BackHandler(enabled = vm.stage == Stage.MAIN) {
        goBack()
    }

    Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
      Box(modifier = Modifier.fillMaxSize().background(appBackgroundBrush())) {
        Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
            when (vm.stage) {
                Stage.LOADING -> LoadingScreen()
                Stage.LOGIN -> LoginScreen(vm)
                Stage.ONBOARDING -> OnboardingScreen(vm)
                Stage.MAIN -> {
                    val partner = AmoraData.SAMPLE_PROFILES.firstOrNull { it.id == chatWith }
                    when {
                        partner != null && inCall -> CallScreen(partner) { inCall = false }
                        partner != null -> ChatScreen(
                            vm = vm,
                            profile = partner,
                            onBack = { chatWith = null },
                            onCall = {
                                inCall = true
                                Analytics.log("call_started")
                            }
                        )
                        settingsPage == 2 -> TermsScreen(onBack = { settingsPage = 1 })
                        settingsPage == 1 -> SettingsScreen(
                            vm = vm,
                            onBack = { settingsPage = 0 },
                            onOpenTerms = { settingsPage = 2 }
                        )
                        else -> MainScreen(
                            vm,
                            tab,
                            { tab = it },
                            { id ->
                                Analytics.log("chat_opened", "profile_id" to id)
                                chatWith = id
                            },
                            { settingsPage = 1 }
                        )
                    }
                }
            }
        }
      }
    }

    if (showExit) {
        AlertDialog(
            onDismissRequest = { showExit = false },
            title = { Text("Exit Amora") },
            text = { Text("Are you sure you want to exit?") },
            confirmButton = {
                TextButton(
                    onClick = {
                        showExit = false
                        Analytics.log("exit_confirmed")
                        onExit()
                    }
                ) {
                    Text("Yes")
                }
            },
            dismissButton = {
                TextButton(onClick = { showExit = false }) {
                    Text("No")
                }
            }
        )
    }
}

// ---------------------------------------------------------------------------------------------
// Amora AI (conversation with Gemini)
// ---------------------------------------------------------------------------------------------

private val AI_STARTERS = listOf(
    "Write me a friendly dating bio",
    "How do I start a conversation?",
    "Give me first date ideas",
    "How do I stay safe meeting someone new?"
)

@Composable
fun AiChatTab(vm: AmoraViewModel) {
    var input by rememberSaveable { mutableStateOf("") }
    val listState = rememberLazyListState()
    val count = vm.aiMessages.size

    LaunchedEffect(count, vm.aiChatBusy) {
        val total = count + (if (vm.aiChatBusy) 1 else 0)
        if (total > 0) listState.animateScrollToItem(total - 1)
    }

    fun ask(text: String) {
        vm.askAmoraAi(text)
        input = ""
    }

    Column(modifier = Modifier.fillMaxSize().imePadding()) {
        GradientBar {
            Icon(
                Icons.Filled.AutoAwesome,
                contentDescription = null,
                modifier = Modifier.padding(start = 8.dp)
            )
            Spacer(modifier = Modifier.width(8.dp))
            Text(
                text = "Amora AI",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.weight(1f)
            )
            if (vm.aiMessages.isNotEmpty()) {
                TextButton(
                    onClick = { vm.clearAiChat() },
                    colors = ButtonDefaults.textButtonColors(contentColor = Color.White)
                ) {
                    Text("Clear")
                }
            }
        }

        if (!GeminiClient.isConfigured) {
            Text(
                text = "AI is not set up in this build. Add the GEMINI_API_KEY " +
                    "secret in GitHub and rebuild the app.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)
            )
        }

        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (vm.aiMessages.isEmpty()) {
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            text = "Hi, I'm Amora AI. Ask me about your profile, " +
                                "conversations or dates.",
                            style = MaterialTheme.typography.bodyMedium
                        )
                        AI_STARTERS.forEach { starter ->
                            SuggestionCard(starter) { ask(starter) }
                        }
                    }
                }
            }
            items(vm.aiMessages, key = { it.id }) { m ->
                MessageBubble(m, m.sender == "me") { }
            }
            if (vm.aiChatBusy) {
                item {
                    Text(
                        text = "Amora AI is thinking...",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        }

        if (vm.aiChatError.isNotEmpty()) {
            Text(
                text = vm.aiChatError,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)
            )
        }
        Text(
            text = "Powered by Google Gemini. Your messages are sent to Google. " +
                "Do not share personal or financial details.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp)
        )
        Row(
            modifier = Modifier.fillMaxWidth().padding(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = input,
                onValueChange = { input = it },
                modifier = Modifier.weight(1f),
                placeholder = { Text("Ask Amora AI") },
                maxLines = 3
            )
            IconButton(
                onClick = { ask(input) },
                enabled = input.isNotBlank() && !vm.aiChatBusy
            ) {
                Icon(
                    Icons.AutoMirrored.Filled.Send,
                    contentDescription = "Send",
                    tint = MaterialTheme.colorScheme.primary
                )
            }
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Settings and terms
// ---------------------------------------------------------------------------------------------

private val TERMS_SECTIONS: List<Pair<String, String>> = listOf(
    "1. Eligibility" to
        "Amora is for adults only. You must be at least 18 years old " +
        "to create an account or use the app.",
    "2. Your account" to
        "Keep your sign-in details private. You are responsible for " +
        "activity on your account and for the information in your profile.",
    "3. Respectful and safe use" to
        "Be kind. Harassment, hate speech, impersonation, spam and any " +
        "request for money, OTPs, UPI or bank details are not allowed. " +
        "Use Report and Block if someone makes you uncomfortable.",
    "4. Profiles and content" to
        "You are responsible for the text you share. Do not post content " +
        "that is illegal, explicit, or that belongs to someone else. " +
        "Accounts that break these rules may be removed.",
    "5. Demo profiles" to
        "Some profiles in the app are demonstration profiles. They are " +
        "not real people and their replies are automated. They are " +
        "labelled as demo profiles.",
    "6. Premium and payments" to
        "Free chats are limited. Paid features, if offered, are handled " +
        "by the payment provider shown at checkout, and refunds follow " +
        "that provider's rules.",
    "7. Privacy and data" to
        "Your profile is stored on your device and, when you are signed " +
        "in, in our cloud database so it can be restored on a new " +
        "device. We collect anonymous usage statistics, which you can " +
        "turn off in Settings. If AI suggestions are on, details you " +
        "choose to use, such as interests, are sent to Google Gemini to " +
        "write text. Do not share sensitive personal data in chats.",
    "8. Ending your use" to
        "You can log out at any time. Accounts that break these terms " +
        "may be suspended.",
    "9. No guarantees" to
        "Amora cannot guarantee matches, the identity of other users or " +
        "uninterrupted service. Meet in public places and tell a friend " +
        "where you are going.",
    "10. Changes" to
        "These terms may be updated. Continuing to use Amora means you " +
        "accept the updated terms."
)

private fun appVersionName(context: Context): String {
    return try {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        info.versionName ?: "1.0.0"
    } catch (e: Exception) {
        "1.0.0"
    }
}

@Composable
fun ScreenHeader(title: String, onBack: () -> Unit) {
    GradientBar {
        IconButton(onClick = onBack) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
        }
        Text(
            text = title,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold
        )
    }
}

@Composable
fun SettingsSection(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = title,
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary
        )
        Card(modifier = Modifier.fillMaxWidth()) {
            Column(
                modifier = Modifier.padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                content = content
            )
        }
    }
}

@Composable
fun InfoRow(label: String, value: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Spacer(modifier = Modifier.width(16.dp))
        Text(
            text = value,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.End,
            modifier = Modifier.weight(1f, fill = false)
        )
    }
}

@Composable
fun SettingsScreen(vm: AmoraViewModel, onBack: () -> Unit, onOpenTerms: () -> Unit) {
    val context = LocalContext.current
    var confirmLogout by remember { mutableStateOf(false) }
    val me = vm.me
    val version = remember { appVersionName(context) }

    Column(modifier = Modifier.fillMaxSize()) {
        ScreenHeader("Settings", onBack)

        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(20.dp)
        ) {
            SettingsSection("Account information") {
                InfoRow("Name", me.name)
                InfoRow("Age", me.age.toString())
                InfoRow("Gender", me.gender.replaceFirstChar { it.uppercase() })
                InfoRow("City", me.city.ifBlank { "Not set" })
                InfoRow("Profession", me.profession.ifBlank { "Not set" })
                InfoRow("Looking for", me.statusTag)
                InfoRow("Account", vm.accountLabel)
            }

            SettingsSection("Login and logout") {
                if (vm.isOffline) {
                    Text(
                        "You are using Amora without an account (offline mode).",
                        style = MaterialTheme.typography.bodyMedium
                    )
                } else if (vm.isGuestOrOffline) {
                    Text(
                        "You are signed in as a guest.",
                        style = MaterialTheme.typography.bodyMedium
                    )
                } else {
                    Text(
                        "You are signed in as " + vm.accountLabel + ".",
                        style = MaterialTheme.typography.bodyMedium
                    )
                }
                if (vm.isGuestOrOffline) {
                    Text(
                        "Guest and offline profiles cannot be recovered " +
                            "after logging out.",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                GradientButton(
                    onClick = { confirmLogout = true },
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text("Log out")
                }
            }

            SettingsSection("App info") {
                InfoRow("App", "Amora 18+")
                InfoRow("Version", version)
                InfoRow("Package", context.packageName)
                InfoRow("Theme", "Follows your device")
                InfoRow("Firebase", FirebaseRepo.statusText)
                InfoRow("Cloud sync", if (vm.isOffline) "Offline" else "Online")
                InfoRow(
                    "AI (Gemini)",
                    if (GeminiClient.isConfigured) "Ready" else "Not set up in this build"
                )
            }

            SettingsSection("Privacy") {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "Share anonymous usage statistics",
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.weight(1f)
                    )
                    Switch(
                        checked = vm.analyticsEnabled,
                        onCheckedChange = { vm.analyticsEnabled = it }
                    )
                }
                Text(
                    "Helps us see which features are used. Names, emails, " +
                        "bios and messages are never included.",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            SettingsSection("Terms and conditions") {
                Text(
                    "Please read the rules for using Amora, including the " +
                        "18+ age requirement and safety guidelines.",
                    style = MaterialTheme.typography.bodyMedium
                )
                TextButton(onClick = onOpenTerms) {
                    Text("Read terms and conditions")
                }
            }
        }
    }

    if (confirmLogout) {
        AlertDialog(
            onDismissRequest = { confirmLogout = false },
            title = { Text("Log out?") },
            text = {
                Text(
                    if (vm.isGuestOrOffline) {
                        "Guest and offline profiles cannot be recovered " +
                            "after logging out. Log out anyway?"
                    } else {
                        "You can sign back in at any time."
                    }
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmLogout = false
                        vm.signOut()
                    }
                ) {
                    Text("Log out")
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmLogout = false }) {
                    Text("Cancel")
                }
            }
        )
    }
}

@Composable
fun TermsScreen(onBack: () -> Unit) {
    Column(modifier = Modifier.fillMaxSize()) {
        ScreenHeader("Terms and conditions", onBack)
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            TERMS_SECTIONS.forEach { section ->
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        text = section.first,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = section.second,
                        style = MaterialTheme.typography.bodyMedium
                    )
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Loading and login
// ---------------------------------------------------------------------------------------------

@Composable
fun LoadingScreen() {
    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = Alignment.Center
    ) {
        CircularProgressIndicator()
    }
}

private fun validateCredentials(email: String, password: String): String {
    if (email.isBlank() || !email.contains("@")) {
        return "Enter a valid email address."
    }
    if (password.length < 6) {
        return "Password must be at least 6 characters."
    }
    return ""
}

@Composable
fun LoginScreen(vm: AmoraViewModel) {
    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var localError by remember { mutableStateOf("") }
    val error = if (localError.isNotEmpty()) localError else vm.authError

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(24.dp)
            .navigationBarsPadding()
            .imePadding(),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(
            text = "Amora",
            style = MaterialTheme.typography.displayMedium.copy(brush = AmoraGradient),
            fontWeight = FontWeight.Bold
        )
        Spacer(modifier = Modifier.height(8.dp))
        Text(
            text = "Sign in to find your someone",
            style = MaterialTheme.typography.titleMedium
        )
        Spacer(modifier = Modifier.height(28.dp))

        OutlinedTextField(
            value = email,
            onValueChange = {
                email = it
                localError = ""
            },
            label = { Text("Email") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(modifier = Modifier.height(12.dp))
        OutlinedTextField(
            value = password,
            onValueChange = {
                password = it
                localError = ""
            },
            label = { Text("Password") },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            modifier = Modifier.fillMaxWidth()
        )

        if (error.isNotEmpty()) {
            Spacer(modifier = Modifier.height(12.dp))
            Text(
                text = error,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
                textAlign = TextAlign.Center
            )
        }

        if (vm.authInfo.isNotEmpty()) {
            Spacer(modifier = Modifier.height(12.dp))
            Text(
                text = vm.authInfo,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.primary,
                textAlign = TextAlign.Center
            )
        }

        Spacer(modifier = Modifier.height(20.dp))
        GradientButton(
            onClick = {
                localError = validateCredentials(email, password)
                if (localError.isEmpty()) vm.signIn(email, password)
            },
            enabled = !vm.authBusy,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(if (vm.authBusy) "Please wait..." else "Sign in")
        }
        TextButton(
            onClick = {
                localError = validateCredentials(email, password)
                if (localError.isEmpty()) vm.register(email, password)
            },
            enabled = !vm.authBusy
        ) {
            Text("Create account")
        }
        TextButton(
            onClick = {
                if (email.isBlank() || !email.contains("@")) {
                    localError = "Enter your email address first."
                } else {
                    vm.resetPassword(email)
                }
            },
            enabled = !vm.authBusy
        ) {
            Text("Forgot password?")
        }
        TextButton(
            onClick = { vm.continueAsGuest() },
            enabled = !vm.authBusy
        ) {
            Text("Continue as guest")
        }
        Text(
            text = "Guest profiles stay on this device only.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

// ---------------------------------------------------------------------------------------------
// Onboarding (18+ age gate and profile setup)
// ---------------------------------------------------------------------------------------------

@Composable
fun OnboardingScreen(vm: AmoraViewModel) {
    var name by rememberSaveable { mutableStateOf("") }
    var ageText by rememberSaveable { mutableStateOf("") }
    var gender by rememberSaveable { mutableStateOf("male") }
    var city by rememberSaveable { mutableStateOf("") }
    var profession by rememberSaveable { mutableStateOf("") }
    var statusTag by rememberSaveable { mutableStateOf(AmoraData.STATUS_TAGS.first()) }
    var bio by rememberSaveable { mutableStateOf("") }
    var interestsCsv by rememberSaveable { mutableStateOf("Music,Travel") }
    var confirmed by rememberSaveable { mutableStateOf(false) }
    var bioBusy by remember { mutableStateOf(false) }
    var bioError by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()

    val age = ageText.toIntOrNull() ?: 0
    val selectedInterests = interestsCsv.split(",").filter { it.isNotBlank() }
    val ageError = ageText.isNotEmpty() && age < 18
    val canContinue = name.isNotBlank() && age >= 18 && confirmed

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp)
            .navigationBarsPadding()
            .imePadding(),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        TextButton(onClick = { vm.signOut() }) {
            Text("Back to sign in")
        }
        Text(
            text = "Welcome to Amora",
            style = MaterialTheme.typography.headlineMedium.copy(brush = AmoraGradient),
            fontWeight = FontWeight.Bold
        )
        Text(
            text = "Amora is for adults only (18+). Tell us a little about yourself.",
            style = MaterialTheme.typography.bodyMedium
        )

        OutlinedTextField(
            value = name,
            onValueChange = { name = it },
            label = { Text("Name") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = ageText,
            onValueChange = { ageText = it.filter { c -> c.isDigit() }.take(2) },
            label = { Text("Age") },
            singleLine = true,
            isError = ageError,
            supportingText = { if (ageError) Text("You must be 18 or older to use Amora.") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )

        Text("I am", style = MaterialTheme.typography.labelLarge)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("male", "female", "other").forEach { g ->
                TagChip(g.replaceFirstChar { it.uppercase() }, gender == g) { gender = g }
            }
        }

        OutlinedTextField(
            value = city,
            onValueChange = { city = it },
            label = { Text("City") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = profession,
            onValueChange = { profession = it },
            label = { Text("Profession") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )

        Text("Looking for", style = MaterialTheme.typography.labelLarge)
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(AmoraData.STATUS_TAGS) { tag ->
                TagChip(tag, statusTag == tag) { statusTag = tag }
            }
        }

        Text("Interests", style = MaterialTheme.typography.labelLarge)
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(AmoraData.ALL_INTERESTS) { tag ->
                TagChip(tag, tag in selectedInterests) {
                    val updated = if (tag in selectedInterests) selectedInterests - tag else selectedInterests + tag
                    interestsCsv = updated.joinToString(",")
                }
            }
        }

        OutlinedTextField(
            value = bio,
            onValueChange = { bio = it },
            label = { Text("About me") },
            maxLines = 4,
            modifier = Modifier.fillMaxWidth()
        )
        run {
            TextButton(
                enabled = GeminiClient.isConfigured && name.isNotBlank() && !bioBusy,
                onClick = {
                    bioBusy = true
                    bioError = ""
                    Analytics.log("ai_bio_requested")
                    scope.launch {
                        try {
                            bio = GeminiClient.writeBio(
                                UserProfile(
                                    name = name.trim(),
                                    age = age,
                                    city = city.trim(),
                                    profession = profession.trim(),
                                    interests = selectedInterests
                                )
                            )
                            Analytics.log("ai_bio_succeeded")
                        } catch (e: GeminiException) {
                            bioError = e.message ?: "AI is unavailable."
                            Analytics.log("ai_bio_failed")
                        }
                        bioBusy = false
                    }
                }
            ) {
                Text(if (bioBusy) "Writing..." else "Write my bio with AI")
            }
            Text(
                text = "Uses Google Gemini. Your name, age, city, profession " +
                    "and interests are sent to write the text.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (!GeminiClient.isConfigured) {
                Text(
                    text = "AI is not set up in this build (no GEMINI_API_KEY).",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.error
                )
            }
            if (bioError.isNotEmpty()) {
                Text(
                    text = bioError,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.error
                )
            }
        }

        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = confirmed, onCheckedChange = { confirmed = it })
            Text("I confirm that I am 18 years or older.", style = MaterialTheme.typography.bodyMedium)
        }

        GradientButton(
            onClick = {
                vm.completeOnboarding(
                    UserProfile(
                        name = name.trim(),
                        age = age,
                        gender = gender,
                        city = city.trim(),
                        profession = profession.trim(),
                        statusTag = statusTag,
                        bio = bio.trim(),
                        interests = selectedInterests
                    )
                )
            },
            enabled = canContinue,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text("Start matching")
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Main tabs
// ---------------------------------------------------------------------------------------------

private fun tabTitle(tab: Int): String {
    if (tab == 0) return "Discover"
    if (tab == 1) return "Chats"
    return "Profile"
}

@Composable
fun MainScreen(
    vm: AmoraViewModel,
    tab: Int,
    onTab: (Int) -> Unit,
    onOpenChat: (String) -> Unit,
    onOpenSettings: () -> Unit
) {
    Column(modifier = Modifier.fillMaxSize()) {
        if (tab != 3) {
            GradientBar {
                Text(
                    text = "Amora",
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(start = 12.dp)
                )
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = tabTitle(tab),
                    style = MaterialTheme.typography.labelLarge,
                    modifier = Modifier.padding(end = 12.dp)
                )
            }
        }
        Box(modifier = Modifier.weight(1f)) {
            when (tab) {
                0 -> DiscoverTab(vm, onOpenChat)
                1 -> ChatsTab(vm, onOpenChat)
                3 -> AiChatTab(vm)
                else -> ProfileTab(vm, onOpenSettings)
            }
        }
        NavigationBar(
            modifier = Modifier.clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
        ) {
            NavigationBarItem(
                selected = tab == 0,
                onClick = { onTab(0) },
                icon = { Icon(Icons.Filled.Explore, contentDescription = "Discover") },
                label = { Text("Discover") }
            )
            NavigationBarItem(
                selected = tab == 1,
                onClick = { onTab(1) },
                icon = { Icon(Icons.Filled.ChatBubble, contentDescription = "Chats") },
                label = { Text("Chats") }
            )
            NavigationBarItem(
                selected = tab == 3,
                onClick = { onTab(3) },
                icon = { Icon(Icons.Filled.AutoAwesome, contentDescription = "Amora AI") },
                label = { Text("Amora AI") }
            )
            NavigationBarItem(
                selected = tab == 2,
                onClick = { onTab(2) },
                icon = { Icon(Icons.Filled.Person, contentDescription = "Profile") },
                label = { Text("Profile") }
            )
        }
    }
}

@Composable
fun DiscoverTab(vm: AmoraViewModel, onOpenChat: (String) -> Unit) {
    var filter by rememberSaveable { mutableStateOf("All") }
    val all = vm.matches()
    val shown = if (filter == "All") all else all.filter { it.first.statusTag == filter }

    Column(modifier = Modifier.fillMaxSize()) {
        CloudBanner(vm)
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            items(listOf("All") + AmoraData.STATUS_TAGS) { tag ->
                TagChip(tag, filter == tag) { filter = tag }
            }
        }
        if (shown.isEmpty()) {
            Box(
                modifier = Modifier.fillMaxSize().padding(24.dp),
                contentAlignment = Alignment.Center
            ) {
                Text("No profiles match this filter.", textAlign = TextAlign.Center)
            }
        } else {
            LazyColumn(
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                items(shown, key = { it.first.id }) { (profile, score) ->
                    ProfileCard(profile, score) { onOpenChat(profile.id) }
                }
            }
        }
    }
}

@Composable
fun ChatsTab(vm: AmoraViewModel, onOpenChat: (String) -> Unit) {
    val convos = vm.conversations()
    Column(modifier = Modifier.fillMaxSize()) {
        CloudBanner(vm)
        if (convos.isEmpty()) {
            Box(
                modifier = Modifier.fillMaxSize().padding(24.dp),
                contentAlignment = Alignment.Center
            ) {
                Text("No chats yet. Open a profile in Discover and say hi!", textAlign = TextAlign.Center)
            }
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize()) {
                items(convos, key = { it.id }) { p ->
                    Column {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { onOpenChat(p.id) }
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Avatar(p.photoUrl, p.name, 48.dp)
                            Spacer(modifier = Modifier.width(12.dp))
                            Column {
                                Text(p.name, fontWeight = FontWeight.Bold)
                                Text(
                                    text = vm.messages[p.id]?.lastOrNull()?.text ?: "",
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                        HorizontalDivider()
                    }
                }
            }
        }
    }
}

@Composable
fun ProfileTab(vm: AmoraViewModel, onOpenSettings: () -> Unit) {
    var showPaywall by remember { mutableStateOf(false) }
    val me = vm.me

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        CloudBanner(vm)

        Row(verticalAlignment = Alignment.CenterVertically) {
            Avatar("", me.name, 64.dp)
            Spacer(modifier = Modifier.width(14.dp))
            Column {
                Text("${me.name}, ${me.age}", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(
                    text = listOf(me.city, me.profession).filter { it.isNotBlank() }.joinToString(" • "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }

        Text("My status", style = MaterialTheme.typography.labelLarge)
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(AmoraData.STATUS_TAGS) { tag ->
                TagChip(tag, me.statusTag == tag) { vm.updateStatusTag(tag) }
            }
        }

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (vm.isPremium) {
                    Text("Amora Premium is active", fontWeight = FontWeight.Bold)
                    Text("Unlimited messages.", style = MaterialTheme.typography.bodySmall)
                } else {
                    Text("Free plan", fontWeight = FontWeight.Bold)
                    Text(
                        "${AmoraData.FREE_MESSAGE_LIMIT} free messages per chat. Upgrade for unlimited messages.",
                        style = MaterialTheme.typography.bodySmall
                    )
                    GradientButton(onClick = { showPaywall = true }) {
                        Text("Upgrade for ₹${AmoraData.PLAN_PRICE_INR}")
                    }
                }
            }
        }

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(
                modifier = Modifier.padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text("Account", fontWeight = FontWeight.Bold)
                Text(vm.accountLabel, style = MaterialTheme.typography.bodySmall)
                if (vm.isGuestOrOffline) {
                    Text(
                        "Guest and offline profiles cannot be recovered " +
                            "after signing out.",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                GradientButton(onClick = onOpenSettings) {
                    Icon(Icons.Filled.Settings, contentDescription = null)
                    Spacer(modifier = Modifier.width(8.dp))
                    Text("Settings")
                }
            }
        }

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Stay safe", fontWeight = FontWeight.Bold)
                Text(
                    "Never share OTPs, UPI details, bank information or passwords. " +
                        "Report anyone who asks for money or behaves badly.",
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }

        if (vm.blockedIds.isNotEmpty()) {
            TextButton(onClick = { vm.unblockAll() }) {
                Text("Unblock all (${vm.blockedIds.size})")
            }
        }
    }

    if (showPaywall) {
        PaywallDialog { showPaywall = false }
    }
}

// ---------------------------------------------------------------------------------------------
// Chat and call
// ---------------------------------------------------------------------------------------------

@Composable
fun ChatScreen(vm: AmoraViewModel, profile: UserProfile, onBack: () -> Unit, onCall: () -> Unit) {
    val context = LocalContext.current
    val msgs = vm.messages[profile.id] ?: emptyList()
    var input by rememberSaveable(profile.id) { mutableStateOf("") }
    var menuOpen by remember { mutableStateOf(false) }
    var showReport by remember { mutableStateOf(false) }
    var showPaywall by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val scope = rememberCoroutineScope()
    var aiBusy by remember { mutableStateOf(false) }
    var aiError by remember { mutableStateOf("") }
    var openers by remember { mutableStateOf<List<String>>(emptyList()) }

    LaunchedEffect(msgs.size) {
        if (msgs.isNotEmpty()) listState.animateScrollToItem(msgs.lastIndex)
    }

    fun doSend() {
        when (vm.send(profile, input)) {
            SendResult.SENT -> {
                input = ""
            }
            SendResult.SCAM -> {
                Toast.makeText(
                    context,
                    "For your safety, don't share OTPs, bank details, passwords or links.",
                    Toast.LENGTH_LONG
                ).show()
            }
            SendResult.LIMIT -> {
                showPaywall = true
            }
            SendResult.EMPTY -> {
            }
        }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        GradientBar {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
            }
            Avatar(profile.photoUrl, profile.name, 40.dp)
            Spacer(modifier = Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(profile.name, fontWeight = FontWeight.Bold)
                Text(
                    text = if (profile.online) "Online" else "Offline",
                    style = MaterialTheme.typography.labelSmall,
                    color = Color.White.copy(alpha = 0.85f)
                )
            }
            IconButton(onClick = onCall) {
                Icon(Icons.Filled.Call, contentDescription = "Call")
            }
            Box {
                IconButton(onClick = { menuOpen = true }) {
                    Icon(Icons.Filled.MoreVert, contentDescription = "More")
                }
                DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                    DropdownMenuItem(
                        text = { Text("Report") },
                        onClick = {
                            menuOpen = false
                            showReport = true
                        }
                    )
                    DropdownMenuItem(
                        text = { Text("Block") },
                        onClick = {
                            menuOpen = false
                            vm.block(profile.id)
                            onBack()
                        }
                    )
                }
            }
        }

        if (profile.demo) {
            Text(
                text = "Demo profile: this is not a real person and replies are automated.",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.tertiary,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)
            )
        }

        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (msgs.isEmpty()) {
                item {
                    Text(
                        text = "Say hi to ${profile.name}!",
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().padding(24.dp)
                    )
                }
            }
            items(msgs, key = { it.id }) { m ->
                MessageBubble(m, m.sender == "me") { vm.toggleLike(profile.id, m.id) }
            }
        }

        run {
            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                openers.forEach { suggestion ->
                    SuggestionCard(suggestion) {
                        input = suggestion
                        openers = emptyList()
                    }
                }
                if (!GeminiClient.isConfigured) {
                    Text(
                        text = "AI is not set up in this build (no GEMINI_API_KEY).",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.error
                    )
                }
                if (aiError.isNotEmpty()) {
                    Text(
                        text = aiError,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.error
                    )
                }
                TextButton(
                    enabled = GeminiClient.isConfigured && !aiBusy,
                    onClick = {
                        aiBusy = true
                        aiError = ""
                        Analytics.log("ai_icebreaker_requested")
                        scope.launch {
                            try {
                                openers = GeminiClient.icebreakers(vm.me, profile)
                                Analytics.log(
                                    "ai_icebreaker_succeeded",
                                    "count" to openers.size
                                )
                            } catch (e: GeminiException) {
                                aiError = e.message ?: "AI is unavailable."
                                Analytics.log("ai_icebreaker_failed")
                            }
                            aiBusy = false
                        }
                    }
                ) {
                    Text(if (aiBusy) "Thinking..." else "Suggest openers with AI")
                }
            }
        }

        if (!vm.isPremium) {
            Text(
                text = "${vm.freeMessagesLeft(profile.id)} free messages left in this chat",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .padding(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = input,
                onValueChange = { input = it },
                modifier = Modifier.weight(1f),
                placeholder = { Text("Type a message") },
                maxLines = 3
            )
            IconButton(onClick = { doSend() }) {
                Icon(
                    Icons.AutoMirrored.Filled.Send,
                    contentDescription = "Send",
                    tint = MaterialTheme.colorScheme.primary
                )
            }
        }
    }

    if (showReport) {
        AlertDialog(
            onDismissRequest = { showReport = false },
            title = { Text("Report ${profile.name}") },
            text = {
                Column {
                    listOf("Spam or scam", "Fake profile", "Harassment", "Inappropriate content").forEach { reason ->
                        TextButton(
                            onClick = {
                                vm.report(profile.id, reason)
                                showReport = false
                                Toast.makeText(context, "Report submitted.", Toast.LENGTH_SHORT).show()
                            }
                        ) {
                            Text(reason)
                        }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { showReport = false }) { Text("Cancel") } }
        )
    }

    if (showPaywall) {
        PaywallDialog { showPaywall = false }
    }
}

@Composable
fun MessageBubble(m: ChatMessage, mine: Boolean, onLike: () -> Unit) {
    val bubbleShape = RoundedCornerShape(
        topStart = 24.dp,
        topEnd = 24.dp,
        bottomStart = if (mine) 24.dp else 6.dp,
        bottomEnd = if (mine) 6.dp else 24.dp
    )
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start
    ) {
        Column(horizontalAlignment = if (mine) Alignment.End else Alignment.Start) {
            Box(
                modifier = Modifier
                    .widthIn(max = 280.dp)
                    .clip(bubbleShape)
                    .background(
                        if (mine) AmoraGradient
                        else SolidColor(MaterialTheme.colorScheme.surfaceVariant)
                    )
                    .clickable(onClick = onLike)
                    .padding(horizontal = 16.dp, vertical = 10.dp)
            ) {
                Text(
                    text = m.text,
                    color = if (mine) Color.White
                    else MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Text(
                text = if (m.liked) "❤ ${m.time}" else m.time,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
fun CallScreen(profile: UserProfile, onEnd: () -> Unit) {
    var seconds by remember { mutableIntStateOf(0) }
    var muted by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            seconds++
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().padding(24.dp).navigationBarsPadding(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Avatar(profile.photoUrl, profile.name, 140.dp)
        Spacer(modifier = Modifier.height(20.dp))
        Text(profile.name, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            text = "Preview call  " + "%02d:%02d".format(seconds / 60, seconds % 60),
            style = MaterialTheme.typography.bodyMedium
        )
        Spacer(modifier = Modifier.height(8.dp))
        Text(
            text = "Voice calling is a preview. No audio is transmitted yet.",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center
        )
        Spacer(modifier = Modifier.height(40.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(32.dp)) {
            CircleButton(
                icon = if (muted) Icons.Filled.MicOff else Icons.Filled.Mic,
                description = if (muted) "Unmute" else "Mute",
                background = MaterialTheme.colorScheme.secondary,
                tint = MaterialTheme.colorScheme.onSecondary
            ) { muted = !muted }
            CircleButton(
                icon = Icons.Filled.CallEnd,
                description = "End call",
                background = Color(0xFFDC2626),
                tint = Color.White,
                onClick = onEnd
            )
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Shared building blocks
// ---------------------------------------------------------------------------------------------

@Composable
fun ProfileCard(profile: UserProfile, score: Int, onClick: () -> Unit) {
    Card(
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
        shape = RoundedCornerShape(28.dp)
    ) {
        Row(modifier = Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(profile.photoUrl, profile.name, 72.dp)
            Spacer(modifier = Modifier.width(14.dp))
            Column(modifier = Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        text = "${profile.name}, ${profile.age}",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold
                    )
                    if (profile.online) {
                        Spacer(modifier = Modifier.width(8.dp))
                        Box(
                            modifier = Modifier
                                .size(8.dp)
                                .clip(CircleShape)
                                .background(Color(0xFF22C55E))
                        )
                    }
                }
                Text(
                    text = "${profile.city} • ${profile.profession}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Text(
                    text = profile.statusTag,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.primary
                )
                Text(
                    text = profile.bio,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.bodySmall
                )
                Text(
                    text = profile.interests.joinToString(" · "),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                if (profile.demo) {
                    Text(
                        text = "Demo profile",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.tertiary
                    )
                }
            }
            Spacer(modifier = Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(AmoraGradient)
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            ) {
                Text(
                    text = "$score%",
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.Bold,
                    color = Color.White
                )
            }
        }
    }
}

@Composable
fun Avatar(url: String, name: String, size: Dp) {
    Box(
        modifier = Modifier
            .size(size)
            .border(2.dp, AmoraGradient, CircleShape)
            .padding(3.dp)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primaryContainer),
        contentAlignment = Alignment.Center
    ) {
        // The initial stays visible if the photo is missing or fails to load
        Text(
            text = name.take(1).uppercase(),
            style = MaterialTheme.typography.titleLarge,
            color = MaterialTheme.colorScheme.onPrimaryContainer
        )
        if (url.isNotBlank()) {
            AsyncImage(
                model = url,
                contentDescription = name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}

@Composable
fun TagChip(text: String, selected: Boolean, onClick: () -> Unit) {
    val fg = if (selected) Color.White else MaterialTheme.colorScheme.onSurfaceVariant
    val fill = if (selected) {
        Modifier.background(AmoraGradient)
    } else {
        Modifier.background(MaterialTheme.colorScheme.surfaceVariant)
    }
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .then(fill)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 9.dp)
    ) {
        Text(text = text, color = fg, fontSize = 13.sp)
    }
}

@Composable
fun SuggestionCard(text: String, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(20.dp))
            .background(MaterialTheme.colorScheme.secondaryContainer)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp)
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSecondaryContainer
        )
    }
}

@Composable
fun CircleButton(
    icon: ImageVector,
    description: String,
    background: Color,
    tint: Color,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .size(64.dp)
            .clip(CircleShape)
            .background(background)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(imageVector = icon, contentDescription = description, tint = tint)
    }
}

@Composable
fun CloudBanner(vm: AmoraViewModel) {
    val msg = vm.cloudMessage
    if (msg.isNotEmpty()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 6.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(MaterialTheme.colorScheme.errorContainer)
                .padding(horizontal = 14.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = msg,
                modifier = Modifier.weight(1f),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onErrorContainer
            )
            if (vm.isOffline) {
                TextButton(
                    onClick = { vm.goOnline() },
                    enabled = !vm.authBusy
                ) {
                    Text(if (vm.authBusy) "Connecting..." else "Go online")
                }
            } else {
                TextButton(onClick = { vm.retrySync() }) {
                    Text("Retry")
                }
            }
        }
    }
}

@Composable
fun PaywallDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    LaunchedEffect(Unit) {
        Analytics.log("paywall_viewed")
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        icon = { Icon(Icons.Filled.Lock, contentDescription = null) },
        title = { Text("Amora Premium") },
        text = {
            Text(
                "Unlimited messages for ₹${AmoraData.PLAN_PRICE_INR}. " +
                    "You have used your ${AmoraData.FREE_MESSAGE_LIMIT} free messages in this chat."
            )
        },
        confirmButton = {
            GradientButton(
                onClick = {
                    Analytics.log("upgrade_clicked", "price_inr" to AmoraData.PLAN_PRICE_INR)
                    openPayment(context)
                    onDismiss()
                }
            ) {
                Text("Upgrade")
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Not now") }
        }
    )
}

private fun openPayment(context: Context) {
    val url = AmoraData.PAYMENT_GATEWAY_URL
    if (url.isBlank()) {
        Toast.makeText(context, "Payments are not set up yet.", Toast.LENGTH_SHORT).show()
        return
    }
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    } catch (e: Exception) {
        Toast.makeText(context, "Couldn't open the payment page.", Toast.LENGTH_SHORT).show()
    }
}
AMORA_EOF

# 15. Create .gitignore (only if the repository does not have one yet)
if [ ! -f ".gitignore" ]; then
    cat << 'AMORA_EOF' > .gitignore
.gradle/
build/
app/build/
local.properties
.idea/
*.iml
*.jks
*.keystore
.DS_Store
AMORA_EOF
fi

# 16. Generate the Gradle wrapper (Gradle 8.9 is required by AGP 8.7.2)
if [ ! -f "gradlew" ]; then
    if command -v gradle > /dev/null 2>&1; then
        WRAPPER_TMP="$(mktemp -d)"
        # Run from an empty directory so an older installed Gradle never has to configure this project
        if (cd "$WRAPPER_TMP" && gradle wrapper --gradle-version 8.9 --distribution-type bin > /dev/null 2>&1); then
            cp "$WRAPPER_TMP/gradlew" "$WRAPPER_TMP/gradlew.bat" .
            mkdir -p gradle
            cp -r "$WRAPPER_TMP/gradle/wrapper" gradle/
            chmod +x gradlew
            echo "Generated Gradle wrapper (Gradle 8.9)"
        else
            echo "WARNING: could not generate the Gradle wrapper automatically."
        fi
        rm -rf "$WRAPPER_TMP"
    else
        echo "WARNING: 'gradle' not found, so no Gradle wrapper was generated."
        echo "         Install Gradle 8.9+ or run: gradle wrapper --gradle-version 8.9"
    fi
fi

echo ""
echo "Amora Dating App project created."
echo "Build a debug APK with:  ./gradlew assembleDebug   (or: gradle assembleDebug)"
