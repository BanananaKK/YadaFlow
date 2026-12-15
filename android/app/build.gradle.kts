plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "com.example.carwithin"
    compileSdk {
        version = release(37)
    }

    defaultConfig {
        applicationId = "com.jia387912193.yadeadash.android"
        minSdk = 26
        targetSdk = 36
        versionCode = 17
        versionName = "1.0.4"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        // Keep the UI review install separate from the owner’s release and its app data.
        debug {
            applicationIdSuffix = ".r4apreview"
        }
        release {
            isDebuggable = false
            // Historical production builds use the existing project certificate.
            // No fallback signer: signing is enabled only by the verified local workflow.
            if (providers.gradleProperty("yadaVerifiedSigner").orNull == "true") {
                signingConfig = signingConfigs.getByName("debug")
            }
            optimization {
                enable = false
            }
        }
    }
    packaging {
        resources.excludes += "org/bouncycastle/pqc/crypto/picnic/*.bin.properties"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
}

dependencies {
    implementation("org.bouncycastle:bcprov-jdk18on:1.79")
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.compose.material3)
    implementation("androidx.compose.animation:animation")
    implementation("androidx.compose.material:material-icons-core:1.7.8")
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    testImplementation(libs.junit)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.espresso.core)
    androidTestImplementation(libs.androidx.junit)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
    debugImplementation(libs.androidx.compose.ui.tooling)
}
