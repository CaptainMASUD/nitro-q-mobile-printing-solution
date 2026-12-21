import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.universalprint.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.universalprint.app"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        val keyPropsFile = rootProject.file("key.properties")
        val keyProps = Properties()
        if (keyPropsFile.exists()) {
            keyPropsFile.inputStream().use { keyProps.load(it) }
        }

        val storePath = System.getenv("NITROQ_KEYSTORE_PATH")
            ?: keyProps.getProperty("storeFile")
        val storePasswordVal = System.getenv("NITROQ_KEYSTORE_PASSWORD")
            ?: keyProps.getProperty("storePassword")
        val keyAliasVal = System.getenv("NITROQ_KEY_ALIAS")
            ?: keyProps.getProperty("keyAlias")
        val keyPasswordVal = System.getenv("NITROQ_KEY_PASSWORD")
            ?: keyProps.getProperty("keyPassword")

        if (!storePath.isNullOrBlank() &&
            !storePasswordVal.isNullOrBlank() &&
            !keyAliasVal.isNullOrBlank() &&
            !keyPasswordVal.isNullOrBlank()
        ) {
            create("release") {
                val resolvedStore = file(storePath)
                storeFile = if (resolvedStore.exists()) {
                    resolvedStore
                } else {
                    rootProject.file(storePath)
                }
                storePassword = storePasswordVal
                keyAlias = keyAliasVal
                keyPassword = keyPasswordVal
            }
        }
    }

    buildTypes {
        release {
            val releaseSigning = signingConfigs.findByName("release")
            val isBundleTask = gradle.startParameter.taskNames.any {
                it.contains("bundleRelease", ignoreCase = true)
            }
            val requireReleaseSigning = isBundleTask ||
                System.getenv("NITROQ_REQUIRE_RELEASE_SIGNING")
                    ?.equals("true", ignoreCase = true) == true

            if (releaseSigning != null) {
                if (releaseSigning.storeFile?.exists() != true) {
                    throw GradleException(
                        "Configured Android release keystore not found at: ${releaseSigning.storeFile?.path}"
                    )
                }
                signingConfig = releaseSigning
            } else if (requireReleaseSigning) {
                throw GradleException(
                    "Production release signing is required for AAB / hardened builds. " +
                        "Configure android/key.properties (see android/key.properties.example) " +
                        "or NITROQ_KEYSTORE_* environment variables."
                )
            } else {
                logger.warn(
                    "NitroQ WARNING: android/key.properties or NITROQ_KEYSTORE_* not found. " +
                        "Falling back to debug signing for local APK testing ONLY."
                )
                signingConfig = signingConfigs.getByName("debug")
            }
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
