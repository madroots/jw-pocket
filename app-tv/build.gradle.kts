plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

// F-Droid builds (gradle -Pfdroid): see app-phone/build.gradle.kts.
val fdroid = providers.gradleProperty("fdroid").isPresent

android {
    namespace = "app.jwpocket.tv"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.jwpocket.tv"
        minSdk = 23
        targetSdk = 35
        // One version for both apps and every build: gradle.properties.
        versionCode = providers.gradleProperty("appVersionCode").get().toInt()
        versionName = providers.gradleProperty("appVersionName").get()
        buildConfigField("String", "UPDATE_REPO", if (fdroid) "null" else "\"madroots/jw-pocket\"")
        buildConfigField("String", "UPDATE_APK", "\"jw-pocket-tv.apk\"")
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (!fdroid) signingConfig = signingConfigs.getByName("debug")
        }
    }
    if (fdroid) sourceSets {
        getByName("debug").manifest.srcFile(rootProject.file("fdroid/AndroidManifest.xml"))
        getByName("release").manifest.srcFile(rootProject.file("fdroid/AndroidManifest.xml"))
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    packaging {
        resources { excludes += "/META-INF/{AL2.0,LGPL2.1}" }
    }
}

dependencies {
    implementation(project(":media"))
    implementation(project(":brand"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.profileinstaller)

    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material.icons)
    implementation(libs.tv.material)
    // Only for its progress indicators (TV Material has none).
    implementation(libs.compose.material3)
    implementation(libs.coil.compose)
}
