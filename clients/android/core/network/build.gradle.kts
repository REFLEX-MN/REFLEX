import java.net.URI

plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.hilt)
    alias(libs.plugins.ksp)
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
val qaEnabled = rootProject.extra["reflexQaEnabled"] as Boolean
val qaBackendUrl = providers.gradleProperty("REFLEX_QA_BACKEND_BASE_URL")
    .getOrElse("http://10.0.2.2:18787").removeSuffix("/")
if (qaEnabled) {
    val endpoint = URI(qaBackendUrl)
    require(endpoint.scheme == "http" && endpoint.host == "10.0.2.2" &&
        endpoint.port in 1024..65535 && endpoint.userInfo == null &&
        endpoint.query == null && endpoint.fragment == null) {
        "QA backend must be an HTTP endpoint on the Android emulator host 10.0.2.2."
    }
}

fun qaPort(name: String, default: Int): Int = providers.gradleProperty(name)
    .map { it.toInt().also { port -> require(port in 1024..65535) } }.getOrElse(default)

android {
    namespace = "mn.reflex.core.network"
    compileSdk = 36

    defaultConfig {
        minSdk = 26

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        consumerProguardFiles("consumer-rules.pro")
    }

    buildTypes {
        debug {
            buildConfigField("boolean", "REFLEX_QA_EMULATORS", "$qaEnabled")
            buildConfigField("String", "REFLEX_BACKEND_BASE_URL", "\"${if (qaEnabled) qaBackendUrl else debugBackendBaseUrl}\"")
            buildConfigField("int", "QA_AUTH_PORT", "${qaPort("REFLEX_QA_AUTH_PORT", 19099)}")
            buildConfigField("int", "QA_FIRESTORE_PORT", "${qaPort("REFLEX_QA_FIRESTORE_PORT", 18380)}")
            buildConfigField("int", "QA_STORAGE_PORT", "${qaPort("REFLEX_QA_STORAGE_PORT", 9199)}")
            buildConfigField("int", "QA_FUNCTIONS_PORT", "${qaPort("REFLEX_QA_FUNCTIONS_PORT", 5001)}")
        }
        release {
            buildConfigField("boolean", "REFLEX_QA_EMULATORS", "false")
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

    if (qaEnabled) {
        sourceSets.getByName("testDebug").java.srcDir("src/qaTest/kotlin")
    }
}

dependencies {
    // Core modules
    implementation(project(":core:common"))
    implementation(project(":core:domain"))

    // Hilt
    implementation(libs.hilt.android)
    ksp(libs.hilt.android.compiler)

    // Firebase
    implementation(platform(libs.firebase.bom))
    api(libs.bundles.firebase)
    implementation(libs.firebase.appcheck.ktx)

    // Network
    api(libs.bundles.network)
    api(libs.kotlinx.coroutines.play.services)

    // Algolia
    api(libs.algolia.client)

    // Testing
    testImplementation(libs.bundles.testing)
    androidTestImplementation(libs.androidx.junit)
}
