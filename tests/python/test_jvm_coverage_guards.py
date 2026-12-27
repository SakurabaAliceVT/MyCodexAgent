"""Regression checks for JVM coverage gates and Kotlin Maven quality wiring."""
import unittest
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NS = {"m": "http://maven.apache.org/POM/4.0.0"}


def plugin(pom, artifact):
    return next(
        item for item in pom.findall("./m:build/m:plugins/m:plugin", NS)
        if item.findtext("m:artifactId", namespaces=NS) == artifact
    )


class JvmCoverageGuardsTest(unittest.TestCase):
    def testMavenRequiresFreshExecutionData(self):
        for language in ("java", "kotlin"):
            with self.subTest(language=language):
                pom = ET.parse(ROOT / "templates/languages" / language / "pom.xml")
                guard = plugin(pom, "maven-antrun-plugin")
                dependency = guard.find("./m:dependencies/m:dependency", NS)
                self.assertEqual(dependency.findtext("m:artifactId", namespaces=NS), "plexus-utils")
                self.assertEqual(dependency.findtext("m:version", namespaces=NS), "@plexusUtilsVersion@")
                executions = guard.findall("./m:executions/m:execution", NS)
                self.assertEqual(
                    [item.findtext("m:phase", namespaces=NS) for item in executions],
                    ["initialize", "verify"],
                )
                self.assertIsNotNone(executions[0].find("./m:configuration/m:target/m:delete", NS))
                target = executions[1].find("./m:configuration/m:target", NS)
                self.assertIsNotNone(target.find("./m:condition/m:and/m:length", NS))
                self.assertIsNotNone(target.find("./m:resourcecount/m:fileset", NS))
                self.assertEqual(len(target.findall("m:fail", NS)), 2)
                jacoco = plugin(pom, "jacoco-maven-plugin")
                limits = jacoco.findall(".//m:limit", NS)
                self.assertTrue(any(
                    item.findtext("m:value", namespaces=NS) == "COVEREDCOUNT"
                    and item.findtext("m:minimum", namespaces=NS) == "1"
                    for item in limits
                ))
                self.assertEqual(
                    {item.findtext("m:counter", namespaces=NS) for item in limits
                     if item.findtext("m:value", namespaces=NS) == "COVEREDRATIO"},
                    {"LINE", "BRANCH", "METHOD", "INSTRUCTION"},
                )

    def testGradleRequiresFreshExecutionData(self):
        for language in ("java", "kotlin"):
            with self.subTest(language=language):
                script = (ROOT / "templates/languages" / language / "build.gradle.kts").read_text()
                self.assertIn("dependsOn(discardPreviousJacocoData)", script)
                self.assertIn("outputs.upToDateWhen { false }", script)
                self.assertIn("dependsOn(discardPreviousJacocoData, tasks.test)", script)
                self.assertEqual(script.count("dependsOn(verifyJacocoExecutionData)"), 2)
                self.assertIn("executionFile.isFile && executionFile.length() > 0", script)
                self.assertIn('value = "COVEREDCOUNT"', script)
                self.assertIn("check(!classFiles.isEmpty)", script)

    def testKotlinMavenRunsStaticAnalysisAndCompilesKotlin(self):
        pom = ET.parse(ROOT / "templates/languages/kotlin/pom.xml")
        kotlin = plugin(pom, "kotlin-maven-plugin")
        self.assertEqual(kotlin.findtext("m:extensions", namespaces=NS), "true")
        self.assertEqual(pom.findtext("./m:build/m:sourceDirectory", namespaces=NS), "src/main/kotlin")
        self.assertEqual(pom.findtext("./m:build/m:testSourceDirectory", namespaces=NS), "src/test/kotlin")
        detekt = plugin(pom, "detekt-maven-plugin")
        self.assertEqual(detekt.findtext("m:version", namespaces=NS), "@detektMavenPluginVersion@")
        self.assertEqual(detekt.findtext("./m:dependencies/m:dependency/m:version", namespaces=NS),
                         "@plexusUtilsVersion@")
        gradle = (ROOT / "templates/languages/kotlin/build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn('id("io.gitlab.arturbosch.detekt") version "@detektVersion@"', gradle)
        profiles = pom.findall("./m:profiles/m:profile", NS)
        self.assertEqual(
            {item.findtext("./m:activation/m:file/m:exists", namespaces=NS) for item in profiles},
            {"${basedir}/src/main/java", "${basedir}/src/test/java"},
        )
        for profile in profiles:
            expected = profile.findtext("./m:activation/m:file/m:exists", namespaces=NS).replace("${basedir}/", "")
            helper = profile.find("./m:build/m:plugins/m:plugin", NS)
            self.assertEqual(helper.findtext("m:artifactId", namespaces=NS), "build-helper-maven-plugin")
            self.assertEqual(helper.findtext(".//m:source", namespaces=NS), expected)
            self.assertEqual(helper.findtext("./m:dependencies/m:dependency/m:version", namespaces=NS),
                             "@plexusUtils4Version@")
        for artifact in ("detekt-maven-plugin", "ktlint-maven-plugin"):
            lint = plugin(pom, artifact)
            self.assertEqual(lint.findtext(".//m:phase", namespaces=NS), "verify")
            self.assertEqual(lint.findtext(".//m:goal", namespaces=NS), "check")
        ktlint = plugin(pom, "ktlint-maven-plugin")
        dependencies = {item.findtext("m:artifactId", namespaces=NS): item
                        for item in ktlint.findall("./m:dependencies/m:dependency", NS)}
        self.assertEqual(dependencies["plexus-utils"].findtext("m:version", namespaces=NS), "@plexusUtilsVersion@")
        self.assertEqual(dependencies["commons-io"].findtext("m:version", namespaces=NS), "@commonsIoVersion@")
        self.assertEqual(dependencies["commons-lang3"].findtext("m:version", namespaces=NS), "@commonsLang3Version@")
        reporting = dependencies["maven-reporting-impl"]
        self.assertEqual(reporting.findtext("m:version", namespaces=NS), "@mavenReportingVersion@")
        self.assertEqual(reporting.findtext(".//m:exclusion/m:artifactId", namespaces=NS), "doxia-site-renderer")

    def testMavenTemplateVariablesAreDeclaredAndHaveSmokeValues(self):
        catalog = json.loads((ROOT / "templates/variables.json").read_text(encoding="utf-8"))
        names = [entry["name"] for entry in catalog["variables"]]
        self.assertEqual(len(names), len(set(names)))
        import sys
        sys.path.insert(0, str(ROOT / "scripts"))
        try:
            from compiled_template_smoke import VALUES
            for language in ("java", "kotlin"):
                text = (ROOT / "templates/languages" / language / "pom.xml").read_text(encoding="utf-8")
                variables = set(re.findall(r"@([A-Za-z][A-Za-z0-9]*)@", text))
                with self.subTest(language=language):
                    self.assertFalse(variables - set(names))
                    self.assertFalse(variables - set(VALUES))
        finally:
            sys.path.pop(0)

    def testJvmSamplesMatchTemplates(self):
        for language in ("java", "kotlin"):
            for name in ("pom.xml", "build.gradle.kts"):
                with self.subTest(language=language, name=name):
                    template = ROOT / "templates/languages" / language / name
                    sample = ROOT / "docs/verification/samples/languages" / language / name
                    self.assertEqual(template.read_text(encoding="utf-8"), sample.read_text(encoding="utf-8"))
