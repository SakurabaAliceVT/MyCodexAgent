internal static class Program
{
    private static int Main()
    {
        if (Add(20, 22) != 42)
        {
            return 1;
        }

        Console.WriteLine("CSharp consumer assertion passed.");
        return 0;
    }

    private static int Add(int left, int right) => left + right;
}
