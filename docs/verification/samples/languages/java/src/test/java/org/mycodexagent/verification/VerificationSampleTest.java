package org.mycodexagent.verification;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;

import org.junit.jupiter.api.Test;

final class VerificationSampleTest {
    @Test
    void addsTwoIntegers() {
        assertNotNull(new VerificationSample());
        VerificationSample.main(new String[0]);
        assertEquals(42, VerificationSample.add(20, 22));
        assertEquals(22, VerificationSample.add(0, 22));
    }
}
