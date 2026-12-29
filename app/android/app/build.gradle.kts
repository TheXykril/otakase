import java.net.URI
import java.security.MessageDigest
import java.util.Properties
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val fullMpvDir = layout.buildDirectory.dir("full-mpv/jniLibs")

android {
    namespace = "com.xyverion.otakase"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.xyverion.otakase"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Third-party player libraries also ship x86 binaries. The universal
        // spike APK contains only the same two ARM ABIs as the Go binding.
        // Splits configure their own filters through the Flutter plugin.
        if (project.findProperty("split-per-abi")?.toString() != "true") {
            ndk {
                abiFilters.clear()
                // flutter run selects this target on an Intel TV emulator.
                if (project.findProperty("target-platform")?.toString() == "android-x64") {
                    abiFilters.add("x86_64")
                } else {
                    abiFilters.addAll(listOf("armeabi-v7a", "arm64-v8a"))
                }
            }
        }
    }

    // Release builds are signed with the Otakase key named in
    // android/key.properties (never committed). Without that file they fall
    // back to the local debug key, which cannot update an installed release.
    val keyFile = rootProject.file("key.properties")
    val releaseKey = keyFile.exists()
    signingConfigs {
        if (releaseKey) {
            val key = Properties().apply { keyFile.inputStream().use { load(it) } }
            create("release") {
                storeFile = rootProject.file(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
            }
        }
    }

    // media_kit's libmpv has no audio filters, so the volume leveller (mpv
    // dynaudnorm) would do nothing. The player uses the full ffmpeg/mpv
    // libraries from mpv-android's reproducible F-Droid build instead. Our
    // copy of each library wins over the one media_kit ships.
    sourceSets.getByName("main").jniLibs.srcDir(fullMpvDir.get().asFile)
    packaging {
        jniLibs {
            pickFirsts += listOf("**/libmpv.so", "**/libc++_shared.so")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (releaseKey) "release" else "debug")
        }
    }
}

// mpv-android 2026-09-17 (F-Droid versionCode 48). Bump addresses and checksum together.
// The second address is a mirror, for when f-droid.org is down.
val fullMpvApks = listOf(
    "https://f-droid.org/repo/is.xyz.mpv_48.apk",
    "https://mirror.cyberbits.eu/fdroid/repo/is.xyz.mpv_48.apk",
)
val fullMpvSha256 = "5cba2237b20ba34b79eaccfbd39bdb5b09d2a9a774bdccee09ca450eac4edd34"

val fetchFullMpv by tasks.registering {
    val out = fullMpvDir
    outputs.dir(out)
    inputs.property("sha256", fullMpvSha256)
    doLast {
        val cache = File(gradle.gradleUserHomeDir, "otakase/mpv-android-$fullMpvSha256.apk")
        fun digest(f: File) = MessageDigest.getInstance("SHA-256")
            .digest(f.readBytes()).joinToString("") { "%02x".format(it) }
        if (!cache.exists() || digest(cache) != fullMpvSha256) {
            cache.parentFile.mkdirs()
            val part = File(cache.path + ".part")
            val loaded = fullMpvApks.any { address ->
                try {
                    val connection = URI(address).toURL().openConnection()
                    connection.connectTimeout = 30_000
                    connection.readTimeout = 60_000
                    connection.getInputStream().use { input ->
                        part.outputStream().use { input.copyTo(it) }
                    }
                    val right = digest(part) == fullMpvSha256
                    if (!right) logger.warn("$address: mpv-android APK checksum mismatch")
                    right
                } catch (e: java.io.IOException) {
                    logger.warn("$address: ${e.message}")
                    false
                }
            }
            check(loaded) { "No address gave the right mpv-android APK" }
            part.renameTo(cache)
        }
        val dir = out.get().asFile
        dir.deleteRecursively()
        ZipFile(cache).use { zip ->
            for (entry in zip.entries()) {
                val parts = entry.name.split('/')
                // libplayer.so is mpv-android's own JNI glue, not needed here.
                if (parts.size != 3 || parts[0] != "lib" || !parts[2].endsWith(".so") ||
                    parts[2] == "libplayer.so" ||
                    parts[1] !in listOf("armeabi-v7a", "arm64-v8a", "x86_64")
                ) continue
                val target = File(dir, "${parts[1]}/${parts[2]}")
                target.parentFile.mkdirs()
                zip.getInputStream(entry).use { input ->
                    target.outputStream().use { input.copyTo(it) }
                }
            }
        }
    }
}

tasks.matching { it.name.startsWith("merge") && it.name.endsWith("JniLibFolders") }
    .configureEach { dependsOn(fetchFullMpv) }

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    implementation(files("libs/mobilecore.aar"))
    // Android Auto car screen (parked video).
    implementation("androidx.car.app:app:1.7.0")
    implementation("androidx.car.app:app-projected:1.7.0")
    implementation("androidx.media3:media3-exoplayer:1.8.0")
    implementation("androidx.media3:media3-exoplayer-hls:1.8.0")
    implementation("androidx.media3:media3-ui:1.8.0")
}
