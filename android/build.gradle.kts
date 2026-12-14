// Keep Flutter plugins on the same Android and Kotlin toolchain as the app.
subprojects {
    buildscript.configurations.configureEach {
        if (name == "classpath") {
            resolutionStrategy.force("com.android.tools.build:gradle:9.3.1", "org.jetbrains.kotlin:kotlin-gradle-plugin:2.4.20")
        }
    }
}

allprojects {
    repositories {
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
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
