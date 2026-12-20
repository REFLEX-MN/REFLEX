import org.gradle.api.DefaultTask
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.TaskAction

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.hilt)
    alias(libs.plugins.ksp)
    alias(libs.plugins.google.services)
    alias(libs.plugins.firebase.crashlytics)
}

fun inputOrNull(name: String): String? =
    providers.environmentVariable(name).orNull
        ?: providers.gradleProperty(name).orNull

val releaseVersionCode = inputOrNull("REFLEX_RELEASE_VERSION_CODE")
    ?.trim()
    ?.toIntOrNull()
    ?: 1
val releaseVersionName = inputOrNull("REFLEX_RELEASE_VERSION_NAME")
    ?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?: "1.0.0"
val releaseStoreFile = inputOrNull("REFLEX_UPLOAD_STORE_FILE")?.trim().orEmpty()
val releaseStorePassword = inputOrNull("REFLEX_UPLOAD_STORE_PASSWORD")?.trim().orEmpty()
val releaseKeyAlias = inputOrNull("REFLEX_UPLOAD_KEY_ALIAS")?.trim().orEmpty()
val releaseKeyPassword = inputOrNull("REFLEX_UPLOAD_KEY_PASSWORD")?.trim().orEmpty()
val hasReleaseSigning = listOf(
    releaseStoreFile,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword
).all { it.isNotEmpty() }
val qaEnabled = rootProject.extra["reflexQaEnabled"] as Boolean
if (qaEnabled) {
    tasks.matching { it.name == "processDebugGoogleServices" }.configureEach { enabled = false }
}

abstract class PrintReleaseArtifactSummaryTask : DefaultTask() {
    @get:Internal
    abstract val signedApk: RegularFileProperty

    @get:Internal
    abstract val unsignedApk: RegularFileProperty

    @get:Internal
    abstract val aab: RegularFileProperty

    @get:Internal
    abstract val mapping: RegularFileProperty

    @get:Internal
    abstract val symbols: DirectoryProperty

    @TaskAction
    fun printSummary() {
        val signedApkFile = signedApk.orNull?.asFile
        val unsignedApkFile = unsignedApk.orNull?.asFile
        val apkFile = listOfNotNull(signedApkFile, unsignedApkFile)
            .firstOrNull { it.exists() }
            ?: signedApkFile

        val artifacts = listOf(
            "APK" to apkFile,
            "AAB" to aab.orNull?.asFile,
            "Mapping" to mapping.orNull?.asFile,
            "Symbols" to symbols.orNull?.asFile
        )

        println()
        println("Release artifacts:")
        artifacts.forEach { (label, file) ->
            val status = if (file?.exists() == true) "ok" else "missing"
            val path = file?.absolutePath ?: "(not configured)"
            println("  $label: $status $path")
        }
    }
}

android {
    namespace = "mn.reflex"
    compileSdk = 36

    defaultConfig {
        applicationId = "mn.reflex"
        minSdk = 26
        targetSdk = 36
        versionCode = releaseVersionCode
        versionName = releaseVersionName

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        vectorDrawables {
            useSupportLibrary = true
        }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            isDebuggable = true
            manifestPlaceholders["verifyAppLinks"] = !qaEnabled
            applicationIdSuffix = if (qaEnabled) ".qa" else ".debug"
            versionNameSuffix = "-DEBUG"
        }
        release {
            manifestPlaceholders["verifyAppLinks"] = true
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    if (qaEnabled) {
        sourceSets.getByName("debug") {
            manifest.srcFile("src/qa/AndroidManifest.xml")
            res.srcDir("src/qa/res")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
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

val signedReleaseApk = layout.buildDirectory.file("outputs/apk/release/app-release.apk")
val unsignedReleaseApk = layout.buildDirectory.file("outputs/apk/release/app-release-unsigned.apk")
val releaseAab = layout.buildDirectory.file("outputs/bundle/release/app-release.aab")
val releaseMapping = layout.buildDirectory.file("outputs/mapping/release/mapping.txt")
val releaseSymbols = layout.buildDirectory.dir("intermediates/native_symbol_tables/release/extractReleaseNativeSymbolTables/out")

tasks.register<PrintReleaseArtifactSummaryTask>("printReleaseArtifactSummary") {
    group = "verification"
    description = "Prints release artifact paths after a release build."
    dependsOn("assembleRelease", "bundleRelease")
    signedApk.set(signedReleaseApk)
    unsignedApk.set(unsignedReleaseApk)
    aab.set(releaseAab)
    mapping.set(releaseMapping)
    symbols.set(releaseSymbols)
}

dependencies {
    // Core modules
    implementation(project(":core:designsystem"))
    implementation(project(":core:domain"))
    implementation(project(":core:data"))
    implementation(project(":core:network"))
    implementation(project(":core:common"))

    // Feature modules
    implementation(project(":feature:home"))
    implementation(project(":feature:shop"))
    implementation(project(":feature:productdetail"))
    implementation(project(":feature:cart"))
    implementation(project(":feature:checkout"))
    implementation(project(":feature:favorites"))
    implementation(project(":feature:profile"))
    implementation(project(":feature:auth"))

    // AndroidX Core
    implementation(libs.androidx.core.ktx)
    implementation(libs.bundles.lifecycle)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.window)

    // Compose
    implementation(platform(libs.compose.bom))
    implementation(libs.bundles.compose)
    debugImplementation(libs.bundles.compose.debug)

    // Navigation
    implementation(libs.navigation.compose)

    // Hilt
    implementation(libs.hilt.android)
    ksp(libs.hilt.android.compiler)
    implementation(libs.hilt.navigation.compose)

    // Firebase
    implementation(platform(libs.firebase.bom))
    implementation(libs.bundles.firebase)
    implementation(libs.firebase.appcheck.ktx)
    implementation(libs.firebase.appcheck.debug)
    implementation(libs.firebase.appcheck.playintegrity)
    debugImplementation("com.google.firebase:firebase-storage")

    // Testing
    testImplementation(libs.bundles.testing)
    androidTestImplementation(libs.bundles.android.testing)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.kotlinx.coroutines.test)
}
