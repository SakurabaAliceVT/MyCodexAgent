package org.mycodexagent.verification

import kotlin.test.Test
import kotlin.test.assertEquals

class VerificationSampleTest {
    @Test
    fun additionAssertion() {
        assertEquals(42, VerificationSample.add(20, 22))
    }
}
