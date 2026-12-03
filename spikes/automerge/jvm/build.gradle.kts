// Run with Android's Gradle wrapper and JDK: see ../run.sh.
plugins {
    kotlin("jvm") version "2.4.21"
    application
}

dependencies {
    implementation("org.automerge:automerge:0.0.9")
    implementation("org.automerge:automerge-websocket:0.0.9")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    runtimeOnly("org.slf4j:slf4j-nop:2.0.9")
}

kotlin { jvmToolchain(21) }

// The Android app's Apple-style JSON writer, so the bytes are compared the way Android writes them.
val androidFormat = file("../../../apps/android/app/src/main/java/app/stickler/android/format")
sourceSets.main {
    kotlin.srcDir("src")
    kotlin.srcDir(androidFormat)
    kotlin.exclude { it.file.parentFile == androidFormat && it.file.name != "AppleJson.kt" }
}

application { mainClass.set("MainKt") }
