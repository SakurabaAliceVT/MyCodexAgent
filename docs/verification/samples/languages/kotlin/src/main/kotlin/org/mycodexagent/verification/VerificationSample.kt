package org.mycodexagent.verification

object VerificationSample {
    fun add(
        left: Int,
        right: Int,
    ): Int {
        if (left == 0) {
            return right
        }
        return left + right
    }
}
