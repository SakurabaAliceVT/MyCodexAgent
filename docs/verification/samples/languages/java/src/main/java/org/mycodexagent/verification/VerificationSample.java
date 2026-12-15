package org.mycodexagent.verification;

public final class VerificationSample {
    public VerificationSample() { }

    public static void main(String[] args) {
        System.out.println(add(20, 22));
    }

    static int add(int left, int right) {
        if (left == 0) {
            return right;
        }
        return left + right;
    }
}
