plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.hilt)
    alias(libs.plugins.ksp)
    alias(libs.plugins.room)
}

fun inputOrNull(name: String): String? =
    providers.environmentVariable(name).orNull
        ?: providers.gradleProperty(name).orNull

fun defaultBackendUrl(environment: String): String = when (environment.lowercase()) {
    "dev", "debug" -> "https://api.example.invalid/api"
    "staging" -> "https://api.example.invalid/api"
    else -> "https://api.example.invalid/api"
}

val backendBaseUrlInput = inputOrNull("REFLEX_BACKEND_BASE_URL")
    ?.trim()
    ?.removeSuffix("/")
val backendEnvironmentInput = inputOrNull("REFLEX_ENV_NAME")
    ?.trim()
    ?.lowercase()
    .orEmpty()
val debugBackendBaseUrl = backendBaseUrlInput
    ?: defaultBackendUrl(backendEnvironmentInput.ifBlank { "dev" })
val releaseBackendBaseUrl = backendBaseUrlInput
    ?: defaultBackendUrl(backendEnvironmentInput.ifBlank { "prod" })

android {
    namespace = "mn.reflex.core.data"
    compileSdk = 36

    defaultConfig {
        minSdk = 26

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        consumerProguardFiles("consumer-rules.pro")
    }

    buildTypes {
        debug {
            buildConfigField("String", "REFLEX_BACKEND_BASE_URL", "\"$debugBackendBaseUrl\"")
        }
        release {
            isMinifyEnabled = false
            buildConfigField("String", "REFLEX_BACKEND_BASE_URL", "\"$releaseBackendBaseUrl\"")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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
        buildConfig = true
    }

    room {
        schemaDirectory("$projectDir/schemas")
    }
}

dependencies {
    // Core modules
    implementation(project(":core:common"))
    implementation(project(":core:domain"))
    implementation(project(":core:network"))
    implementation(libs.androidx.core.ktx)

    // Hilt
    implementation(libs.hilt.android)
    ksp(libs.hilt.android.compiler)

    // Room
    api(libs.bundles.room)
    ksp(libs.room.compiler)

    // DataStore
    api(libs.datastore.preferences)
    implementation(libs.androidx.security.crypto)

    // Firebase
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.appcheck.ktx)
    implementation(libs.firebase.crashlytics.ktx)

    // Testing
    testImplementation(libs.bundles.testing)
    androidTestImplementation(libs.androidx.junit)
}
