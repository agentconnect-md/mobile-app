plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Server hosts come from the same file as iOS (ios/Flutter/Environment.xcconfig,
// plus the optional git-ignored Environment.local.xcconfig), so they live in one place.
fun readXcconfig(): Map<String, String> {
    val out = mutableMapOf<String, String>()
    for (name in listOf("Environment.xcconfig", "Environment.local.xcconfig")) {
        val f = rootProject.file("../ios/Flutter/$name")
        if (!f.exists()) continue
        f.readLines().forEach { raw ->
            val line = raw.substringBefore("//").trim()
            if (line.isEmpty() || line.startsWith("#")) return@forEach
            val i = line.indexOf('=')
            if (i > 0) out[line.substring(0, i).trim()] = line.substring(i + 1).trim()
        }
    }
    return out
}
val acEnv = readXcconfig()
fun ac(key: String, fallback: String) = acEnv[key]?.takeIf { it.isNotEmpty() } ?: fallback

// One Android app for every environment (Test and Production servers are
// chosen at sign-in), so one package and one Firebase project.
val acApplicationId = "md.agentconnect.app"

// Firebase (server push) from google-services.json, which is never committed:
// the path in AC_GOOGLE_SERVICES_JSON (CI writes it there from a secret), else
// android/app/google-services.json for a local build. Read here
// rather than with the google-services Gradle plugin so a build without the file
// still works: Firebase is then not set up and the app keeps its local
// notifications. Only the client for this package is used: a file for another
// package is ignored (with a warning) rather than half-working.
fun firebaseValues(packageName: String): Map<String, String> {
    val path = System.getenv("AC_GOOGLE_SERVICES_JSON")?.takeIf { it.isNotBlank() }
    val f = if (path != null) file(path) else file("google-services.json")
    if (!f.exists()) {
        if (path != null) logger.warn("AC_GOOGLE_SERVICES_JSON names a missing file: push is off in this build.")
        return emptyMap()
    }
    val json = groovy.json.JsonSlurper().parse(f) as? Map<*, *> ?: return emptyMap()
    val project = json["project_info"] as? Map<*, *> ?: return emptyMap()
    val client = (json["client"] as? List<*>).orEmpty().mapNotNull { it as? Map<*, *> }.firstOrNull {
        val info = it["client_info"] as? Map<*, *>
        (info?.get("android_client_info") as? Map<*, *>)?.get("package_name") == packageName
    }
    if (client == null) {
        logger.warn("google-services.json has no Android app $packageName: push is off in this build.")
        return emptyMap()
    }
    val appId = (client["client_info"] as? Map<*, *>)?.get("mobilesdk_app_id") as? String
    val apiKey = ((client["api_key"] as? List<*>)?.firstOrNull() as? Map<*, *>)?.get("current_key") as? String
    val sender = project["project_number"]?.toString()
    val projectId = project["project_id"]?.toString()
    if (appId == null || apiKey == null || sender == null || projectId == null) {
        logger.warn("google-services.json is incomplete: push is off in this build.")
        return emptyMap()
    }
    // The resource names FirebaseInitProvider reads (as the google-services plugin writes them).
    return mapOf(
        "google_app_id" to appId,
        "google_api_key" to apiKey,
        "gcm_defaultSenderId" to sender,
        "project_id" to projectId,
    ) + listOfNotNull(project["storage_bucket"]?.toString()?.let { "google_storage_bucket" to it })
}

android {
    namespace = "com.yulong.agentconnect"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The Kotlin namespace stays com.yulong.agentconnect.
        applicationId = acApplicationId
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        val apiHost = ac("AC_API_HOST", "api.example.test")
        resValue("string", "ac_env_name", ac("AC_ENV_NAME", "Test"))
        resValue("string", "ac_api_base", "https://" + apiHost + ac("AC_API_PATH", "/v1"))
        resValue("string", "ac_callback_host", ac("AC_CALLBACK_HOST", "console.example.test"))
        resValue("string", "ac_callback_path", ac("AC_CALLBACK_PATH", "/mobile/oauth/callback"))
        resValue("string", "ac_url_scheme", ac("AC_URL_SCHEME", "agentconnect-test"))
        manifestPlaceholders["acUrlScheme"] = ac("AC_URL_SCHEME", "agentconnect-test")
        manifestPlaceholders["acCallbackHost"] = ac("AC_CALLBACK_HOST", "console.example.test")
        // The second server offered at sign-in (Production in the Test xcconfig):
        // its callback scheme and console links reach the app too. Without one,
        // the placeholders repeat the package's own.
        resValue("string", "ac_alt_name", ac("AC_ALT_ENV_NAME", ""))
        resValue("string", "ac_alt_api_host", ac("AC_ALT_API_HOST", ""))
        resValue("string", "ac_alt_api_path", ac("AC_ALT_API_PATH", "/v1"))
        resValue("string", "ac_alt_callback_host", ac("AC_ALT_CALLBACK_HOST", ""))
        resValue("string", "ac_alt_url_scheme", ac("AC_ALT_URL_SCHEME", ""))
        val hasAlt = ac("AC_ALT_API_HOST", "").isNotEmpty() && ac("AC_ALT_CALLBACK_HOST", "").isNotEmpty()
        manifestPlaceholders["acAltUrlScheme"] =
            if (hasAlt) ac("AC_ALT_URL_SCHEME", ac("AC_URL_SCHEME", "agentconnect-test")) else ac("AC_URL_SCHEME", "agentconnect-test")
        manifestPlaceholders["acAltCallbackHost"] =
            if (hasAlt) ac("AC_ALT_CALLBACK_HOST", "") else ac("AC_CALLBACK_HOST", "console.example.test")
        for ((name, value) in firebaseValues(acApplicationId)) resValue("string", name, value)
    }

    buildFeatures {
        resValues = true
    }

    // Release signing from the environment (CI secrets). Without them a release
    // build is signed with the debug key, so `flutter run --release` still works.
    val keystorePath = System.getenv("AC_ANDROID_KEYSTORE")
    signingConfigs {
        if (!keystorePath.isNullOrEmpty()) {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("AC_ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("AC_ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("AC_ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (!keystorePath.isNullOrEmpty()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Custom Tabs for the sign-in page (shares the browser's console session).
    implementation("androidx.browser:browser:1.8.0")
    // Server push. Inert without google-services.json (Firebase is then not set up).
    implementation("com.google.firebase:firebase-messaging:26.0.1")
    // Background checks where push can't be used (BackgroundPoll.kt): periodic, kept across reboots.
    implementation("androidx.work:work-runtime-ktx:2.10.1")
    // The artifact web view's bridge (addWebMessageListener) and "Open with another app" (FileProvider).
    implementation("androidx.webkit:webkit:1.15.0")
    implementation("androidx.core:core:1.13.1")
}
