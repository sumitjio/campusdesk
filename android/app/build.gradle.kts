plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.campusdesk.campus_desk"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.campusdesk.campus_desk"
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
    }

    // Keep plugin libraries aligned with the ABIs that Flutter builds.
    val flutterTargets = providers.gradleProperty("target-platform").orNull?.split(',')
    if (flutterTargets != null) {
        val androidAbis = mapOf(
            "android-arm" to "armeabi-v7a",
            "android-arm64" to "arm64-v8a",
            "android-x64" to "x86_64",
        )
        for ((target, abi) in androidAbis) {
            if (target !in flutterTargets) packaging.jniLibs.excludes.add("lib/$abi/**")
        }
    }

    val uploadKeystore = providers.environmentVariable("CAMPUSDESK_UPLOAD_KEYSTORE").orNull
    if (uploadKeystore != null) {
        signingConfigs.create("playUpload") {
            storeFile = file(uploadKeystore)
            storeType = "PKCS12"
            storePassword = providers.environmentVariable("CAMPUSDESK_UPLOAD_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("CAMPUSDESK_UPLOAD_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("CAMPUSDESK_UPLOAD_KEY_PASSWORD").get()
        }
    }

    buildTypes {
        release {
            // Local APKs may use the debug key. Play bundles use the private upload key.
            signingConfig = signingConfigs.getByName(if (uploadKeystore == null) "debug" else "playUpload")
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
