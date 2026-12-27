import org.gradle.testing.jacoco.plugins.JacocoTaskExtension

plugins {
    kotlin("jvm") version "@kotlinVersion@"
    id("io.gitlab.arturbosch.detekt") version "@detektVersion@"
    id("org.jlleitschuh.gradle.ktlint") version "@ktlintPluginVersion@"
    jacoco
}

group = "@groupId@"
version = "@projectVersion@"

repositories { mavenCentral() }

dependencies {
    testImplementation(kotlin("test"))
    testImplementation("org.junit.jupiter:junit-jupiter:@junitVersion@")
    testImplementation("org.mockito:mockito-junit-jupiter:@mockitoVersion@")
    if (project.findProperty("enableCoroutinesTests") == "true") {
        testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:@coroutinesTestVersion@")
    }
}

tasks.test { useJUnitPlatform() }
detekt {
    config.setFrom(files("detekt.yml"))
    buildUponDefaultConfig = true
}
ktlint { version.set("@ktlintVersion@") }

jacoco { toolVersion = "@jacocoVersion@" }

val jacocoExecutionFile = layout.buildDirectory.file("jacoco/test.exec")
val discardPreviousJacocoData by tasks.registering {
    doLast {
        val executionFile = jacocoExecutionFile.get().asFile
        check(!executionFile.exists() || executionFile.delete()) {
            "Unable to remove previous JaCoCo execution data."
        }
    }
}

tasks.test {
    dependsOn(discardPreviousJacocoData)
    outputs.upToDateWhen { false }
    extensions.configure<JacocoTaskExtension> {
        destinationFile = jacocoExecutionFile.get().asFile
    }
}

val verifyJacocoExecutionData by tasks.registering {
    dependsOn(discardPreviousJacocoData, tasks.test)
    doLast {
        val executionFile = jacocoExecutionFile.get().asFile
        check(executionFile.isFile && executionFile.length() > 0) {
            "JaCoCo execution data is missing or empty."
        }
        val mainOutput = sourceSets["main"].output
        val classDirectories = mainOutput.classesDirs
        val classFiles = classDirectories.asFileTree.filter { it.extension == "class" }
        check(!classFiles.isEmpty) {
            "No production classes available for JaCoCo verification."
        }
    }
}

tasks.jacocoTestReport {
    dependsOn(verifyJacocoExecutionData)
    reports {
        xml.required.set(true)
        html.required.set(true)
    }
}
tasks.jacocoTestCoverageVerification {
    dependsOn(verifyJacocoExecutionData)
    violationRules {
        rule {
            limit {
                counter = "INSTRUCTION"
                value = "COVEREDCOUNT"
                minimum = 1.toBigDecimal()
            }
            limit {
                counter = "LINE"
                value = "COVEREDRATIO"
                minimum = "1.00".toBigDecimal()
            }
            limit {
                counter = "BRANCH"
                value = "COVEREDRATIO"
                minimum = "1.00".toBigDecimal()
            }
            limit {
                counter = "METHOD"
                value = "COVEREDRATIO"
                minimum = "1.00".toBigDecimal()
            }
            limit {
                counter = "INSTRUCTION"
                value = "COVEREDRATIO"
                minimum = "1.00".toBigDecimal()
            }
        }
    }
}
tasks.check { dependsOn(tasks.detekt, tasks.ktlintCheck, tasks.jacocoTestReport, tasks.jacocoTestCoverageVerification) }
