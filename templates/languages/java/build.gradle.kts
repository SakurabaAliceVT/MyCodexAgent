plugins {
    java
    checkstyle
    pmd
    jacoco
    id("com.github.spotbugs") version "@spotbugsPluginVersion@"
}

group = "@groupId@"
version = "@projectVersion@"

java {
    toolchain.languageVersion.set(JavaLanguageVersion.of(21))
}

repositories { mavenCentral() }

dependencies {
    testImplementation("org.junit.jupiter:junit-jupiter:@junitVersion@")
    testImplementation("org.mockito:mockito-junit-jupiter:@mockitoVersion@")
}

tasks.test { useJUnitPlatform() }

checkstyle {
    toolVersion = "@checkstyleVersion@"
    configFile = file("config/checkstyle/checkstyle.xml")
}

pmd { toolVersion = "@pmdVersion@"; isConsoleOutput = true }

spotbugs {
    toolVersion = "@spotbugsVersion@"
    ignoreFailures = false
}

tasks.jacocoTestReport { dependsOn(tasks.test); reports { xml.required.set(true); html.required.set(true) } }
tasks.jacocoTestCoverageVerification {
    dependsOn(tasks.test)
    violationRules {
        rule {
            limit { counter = "LINE"; value = "COVEREDRATIO"; minimum = "1.00".toBigDecimal() }
            limit { counter = "BRANCH"; value = "COVEREDRATIO"; minimum = "1.00".toBigDecimal() }
            limit { counter = "METHOD"; value = "COVEREDRATIO"; minimum = "1.00".toBigDecimal() }
            limit { counter = "INSTRUCTION"; value = "COVEREDRATIO"; minimum = "1.00".toBigDecimal() }
        }
    }
}
tasks.check { dependsOn(tasks.jacocoTestReport, tasks.jacocoTestCoverageVerification) }
