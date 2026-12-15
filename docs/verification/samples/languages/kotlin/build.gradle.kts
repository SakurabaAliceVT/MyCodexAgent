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

tasks.jacocoTestReport {
    dependsOn(tasks.test)
    reports {
        xml.required.set(true)
        html.required.set(true)
    }
}
tasks.jacocoTestCoverageVerification {
    dependsOn(tasks.test)
    violationRules {
        rule {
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
