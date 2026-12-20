// Top-level build file where you can add configuration options common to all sub-projects/modules.
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.hilt) apply false
    alias(libs.plugins.ksp) apply false
    alias(libs.plugins.google.services) apply false
    alias(libs.plugins.firebase.crashlytics) apply false
    alias(libs.plugins.room) apply false
}

extra["reflexQaEnabled"] = providers.gradleProperty("REFLEX_QA_EMULATORS")
    .map(String::toBooleanStrict).getOrElse(false)
if (extra["reflexQaEnabled"] == true) {
    logger.warn("WARNING: REFLEX_QA_EMULATORS isolates Debug only. Release targets production and is NOT isolated. Do not install or run Release for emulator QA.")
}

val releaseChecks = tasks.register("checkReleaseLocal") {
    group = "verification"
    description = "Runs release unit tests and lint in every Android module without packaging or uploads."
}

val localBuildRoot = providers.gradleProperty("REFLEX_LOCAL_BUILD_ROOT").orNull
val localValidation = providers.gradleProperty("REFLEX_LOCAL_VALIDATION").map(String::toBooleanStrict).getOrElse(false)
subprojects {
    val modulePath = path
    if (localBuildRoot != null) {
        layout.buildDirectory.set(file("$localBuildRoot/${modulePath.trim(':').replace(':', '/')}/build"))
    }
    listOf("com.android.application", "com.android.library").forEach { pluginId ->
        pluginManager.withPlugin(pluginId) {
            releaseChecks.configure {
                dependsOn("$modulePath:testReleaseUnitTest", "$modulePath:lintRelease")
            }
        }
    }
    if (localValidation) {
        tasks.configureEach {
            if (name.startsWith("uploadCrashlytics")) enabled = false
        }
    }
}

// Task to clean build directory
tasks.register("clean", Delete::class) {
    delete(rootProject.layout.buildDirectory)
}
