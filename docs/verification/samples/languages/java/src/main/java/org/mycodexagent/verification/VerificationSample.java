package org.mycodexagent.verification;

public final class VerificationSample {
    private VerificationSample() { }

    public static void main(String[] args) {
        System.out.println(add(20, 22));
    }

    static int add(int left, int right) {
        return left + right;
    }
}
