import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.neonvpn.neonvpn"
    compileSdk = flutter.compileSdkVersion
    // Pinned so AGP finds an NDK on the CI runner (workflow installs ndk;28.2.13676358) and strips
    // libflutter.so (~170 MB unstripped -> ~11 MB). Without an NDK AGP only warns "Unable to strip".
    ndkVersion = "28.2.13676358"

    // mihomo, tun2socks, aether, psiphon-tunnel-core, lyrebird and ovpn are executables shipped as lib*.so and launched with
    // ProcessBuilder from nativeLibraryDir, so native libs must be extracted and are stored
    // compressed in the APK (legacy packaging).
    packaging {
        jniLibs {
            useLegacyPackaging = true
            // The bundled core executables ship stripped by their authors (mihomo/tun2socks, and Aether 2.5.0 with
            // psiphon-tunnel-core and lyrebird from the official release archive) and are left untouched, so their
            // bytes keep matching the verified checksums; everything else (libflutter.so, libapp.so) is stripped.
            keepDebugSymbols += setOf(
                "**/libmihomo.so", "**/libtun2socks.so",
                "**/libaether.so", "**/libpsiphon.so", "**/liblyrebird.so",
                // OpenVPN engine (cores/ovpn): built with -ldflags="-s -w", already stripped
                "**/libovpn.so",
            )
            // arm64 only (Xiaomi & other modern phones).
            excludes += setOf("lib/x86/**", "lib/x86_64/**", "lib/armeabi-v7a/**")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.neonvpn.neonvpn"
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
        ndk { abiFilters += listOf("arm64-v8a") }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            // R8: shrinks the Kotlin/AndroidX/Flutter embedding dex (no reflection in the app code).
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    // Unit tests of the pure Kotlin logic (Engines, ReconnectPolicy, SplitTunnel): ./gradlew :app:testDebugUnitTest
    // (AGP 9 only creates unit-test tasks for the tested build type, debug)
    testImplementation("junit:junit:4.13.2")
    // Add servers: QR decoding (pure Java, no native libraries)
    implementation("com.google.zxing:core:3.5.3")
}

// The build host has no Android NDK (linux-arm64), so AGP cannot strip
// native libs. Strip the (unstripped, ~170MB) libflutter.so with the host's
// aarch64 binutils right after native libs are merged.
tasks.matching { it.name == "mergeReleaseNativeLibs" }.configureEach {
    doLast {
        // Sandbox only (aarch64 host without an NDK). On CI (x86_64) AGP strips with the NDK.
        if (System.getProperty("os.arch") != "aarch64") return@doLast
        val strip = File("/usr/bin/strip")
        if (!strip.exists()) return@doLast
        outputs.files.asFileTree.matching { include("**/arm64-v8a/libflutter.so") }.forEach { so ->
            val code = ProcessBuilder(strip.path, "--strip-unneeded", so.absolutePath)
                .inheritIO().start().waitFor()
            logger.lifecycle("Stripped ${so.name} (exit $code) -> ${so.length() / 1024 / 1024} MB")
        }
    }
}

// AGP's optimizeReleaseResources step silently produces no output with the
// community-built aarch64 aapt2, which would package an APK with no manifest
// or resources. If that happens, fall back to the linked (unoptimized)
// resources so packaging always gets a complete resource archive.
tasks.matching { it.name == "optimizeReleaseResources" }.configureEach {
    doLast {
        val outDirs = outputs.files.files.filter { it.isDirectory || !it.name.contains('.') }
        val linked = inputs.files.files.flatMap { f ->
            if (f.isDirectory) f.walkTopDown().filter { it.name.endsWith(".ap_") }.toList()
            else if (f.name.endsWith(".ap_")) listOf(f) else emptyList()
        }.firstOrNull()
        outDirs.forEach { dir ->
            val target = File(dir, "resources-release-optimize.ap_")
            if (!target.exists() && linked != null) {
                dir.mkdirs()
                linked.copyTo(target, overwrite = true)
                logger.lifecycle("optimizeReleaseResources produced nothing; using ${linked.name}")
            }
        }
    }
}
