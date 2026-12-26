plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// PR/preview builds: `flutter build apk --android-project-arg=preview=true`
// installs side by side with the real app as "TanakaCast Preview".
val isPreview = (project.findProperty("preview") as String?)?.toBoolean() == true

android {
    namespace = "com.mazivanhanga.tanaka.pod_cast_app"
    // flutter_local_notifications needs 37; Flutter's default is 36.
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.mazivanhanga.tanaka.pod_cast_app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (isPreview) {
            applicationIdSuffix = ".preview"
        }
        manifestPlaceholders["appLabel"] = if (isPreview) "TanakaCast Preview" else "TanakaCast"
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("ANDROID_KEYSTORE_PATH")
            if (!ksPath.isNullOrBlank() && file(ksPath).exists()) {
                storeFile = file(ksPath)
                storeType = "PKCS12"
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    lint {
        // Android lint crashes analyzing some plugin sources under AGP 9
        // (firebase_core). Dart code is checked by `flutter analyze` in CI.
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            // Release keystore when CI provides it, otherwise debug keys so local/fork builds still work.
            val release = signingConfigs.getByName("release")
            signingConfig =
                if (release.storeFile != null) release else signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
