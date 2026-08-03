allprojects {
    repositories {
        // See settings.gradle.kts: hand-fetched artifacts, then mirrors,
        // then google() as fallback.
        maven { url = uri("file:///C:/localmaven") }
        maven("https://maven.aliyun.com/repository/google")
        maven("https://maven.aliyun.com/repository/central")
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

// Every plugin compiles against 36 -- the one platform this machine actually
// has -- whichever version its own build file names.
//
// Plugins pin compileSdk to whatever was current when that release was cut, and
// they move in both directions relative to us: file_picker 8.3.7 said 34 and
// would not build against a newer lifecycle library, while permission_handler
// 14 says 37 and fails with "Failed to find target with hash string
// 'android-37'". Pinning rather than only raising handles both.
//
// The android-37 platform on this machine is installed but malformed -- its
// source.properties reports AndroidVersion.ApiLevel=37.0, and an API level has
// to be an integer, so AGP cannot match it. Reinstalling it means a download
// from dl.google.com, which is the thing that stalls on this connection.
//
// compileSdk only decides which APIs a module may *reference*. It is not
// targetSdk, which opts into new runtime behaviour, and not minSdk, which
// decides what the app installs on -- neither is touched here. If some plugin
// ever genuinely needs an API newer than 36, this fails loudly at compile time
// rather than at runtime on a customer's phone.
val pluginCompileSdk = 36

subprojects {
    afterEvaluate {
        extensions
            .findByType(com.android.build.api.dsl.LibraryExtension::class.java)
            ?.let { android -> android.compileSdk = pluginCompileSdk }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
