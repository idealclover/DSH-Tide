plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "cn.idealclover.kite"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "cn.idealclover.kite"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Flutter's split APK task selects a single architecture. Keep the
    // matching native barcode libraries only for this distribution.
    if (providers.gradleProperty("target-platform").orNull == "android-arm64" ||
        System.getenv("TIDE_ARM64_ONLY") == "1") {
        packaging.jniLibs.excludes.addAll(listOf("**/armeabi-v7a/*.so","**/x86_64/*.so","**/x86/*.so"))
    }

    // The self-updater belongs only in the directly distributed APK.
    if (providers.environmentVariable("TIDE_STORE_BUILD").orNull != "1") {
        sourceSets.getByName("release").manifest.srcFile("src/direct/AndroidManifest.xml")
    }

    val keyPath = rootProject.file("../../.signing/kite.p12")
    val passPath = rootProject.file("../../.signing/password")
    if (keyPath.exists() && passPath.exists()) {
        signingConfigs {
            create("kite") {
                storeFile = keyPath
                storePassword = passPath.readText().trim()
                keyAlias = "kite"
                keyPassword = storePassword
            }
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("kite")
    }
}

flutter {
    source = "../.."
}
