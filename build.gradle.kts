plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.android.test) apply false
    alias(libs.plugins.androidx.baselineprofile) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.ksp) apply false
}

// The version in gradle.properties: the code must follow the name, or F-Droid and the in-app
// update check would disagree about which build is newer.
val appVersionName = providers.gradleProperty("appVersionName").get()
val appVersionCode = providers.gradleProperty("appVersionCode").get().toInt()
val versionParts = appVersionName.split(".").mapNotNull(String::toIntOrNull)
check(versionParts.size == 3 && versionParts.all { it in 0..99 } && appVersionCode == versionParts[0] * 10000 + versionParts[1] * 100 + versionParts[2]) {
    "gradle.properties: appVersionCode $appVersionCode doesn't match appVersionName $appVersionName (MAJOR*10000 + MINOR*100 + PATCH)"
}
