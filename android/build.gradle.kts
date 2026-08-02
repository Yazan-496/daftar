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

// Drags every plugin up to the app's own compileSdk.
//
// Plugins pin their compileSdk in their own build.gradle, and they pin it to
// whatever was current when that release was cut -- file_picker 8.3.7 says 34.
// Their *dependencies* keep moving, though, and a newer
// flutter_plugin_android_lifecycle refuses to be compiled against anything
// below 36. The result is a build failure inside a package this project does
// not control and cannot patch.
//
// Raising compileSdk only changes which APIs a module may reference. It is not
// targetSdk, which opts into new runtime behaviour, and not minSdk, which
// decides what the app installs on -- neither is touched here.
subprojects {
    afterEvaluate {
        extensions
            .findByType(com.android.build.api.dsl.LibraryExtension::class.java)
            ?.let { android ->
                if ((android.compileSdk ?: 0) < 36) android.compileSdk = 36
            }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
