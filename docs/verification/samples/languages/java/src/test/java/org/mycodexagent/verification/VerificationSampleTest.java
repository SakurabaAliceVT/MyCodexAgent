package org.mycodexagent.verification;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

final class VerificationSampleTest {
    @Test
    void addsTwoIntegers() {
        assertEquals(42, VerificationSample.add(20, 22));
    }
}
