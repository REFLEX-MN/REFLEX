pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "REFLEX"

// App module
include(":app")

// Core modules
include(":core:designsystem")
include(":core:domain")
include(":core:data")
include(":core:network")
include(":core:common")

// Feature modules
include(":feature:home")
include(":feature:shop")
include(":feature:productdetail")
include(":feature:cart")
include(":feature:checkout")
include(":feature:favorites")
include(":feature:profile")
include(":feature:auth")

// Benchmark module (optional, can be added later)
// include(":benchmark")
