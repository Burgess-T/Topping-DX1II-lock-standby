using System;
using System.Runtime.InteropServices;

public static class WtsState
{
    [DllImport("wtsapi32.dll", SetLastError = true)]
    static extern bool WTSQuerySessionInformationW(IntPtr hServer, int sessionId, int infoClass, out IntPtr ppBuffer, out int pBytesReturned);

    [DllImport("wtsapi32.dll")]
    static extern void WTSFreeMemory(IntPtr pMemory);

    const int WTSSessionInfoEx = 25;

    /// <summary>
    /// Raw SessionFlags of the current session (WTSINFOEX_LEVEL1_W.SessionFlags).
    /// WTS_SESSIONSTATE_LOCK = 0, WTS_SESSIONSTATE_UNLOCK = 1.
    /// Returns null when the query fails.
    /// </summary>
    public static int? RawFlags()
    {
        IntPtr buf; int bytes;
        if (!WTSQuerySessionInformationW(IntPtr.Zero, -1, WTSSessionInfoEx, out buf, out bytes) || buf == IntPtr.Zero)
            return null;
        try
        {
            if (bytes < 20) return null;
            if (Marshal.ReadInt32(buf, 0) != 1) return null; // only level 1 supported
            // x64: Level(0), pad(4), SessionId(8), SessionState(12), SessionFlags(16)
            // x86: Level(0), SessionId(4), SessionState(8), SessionFlags(12)
            return IntPtr.Size == 8 ? Marshal.ReadInt32(buf, 16) : Marshal.ReadInt32(buf, 12);
        }
        finally { WTSFreeMemory(buf); }
    }

    /// <summary>True when the session is locked (SessionFlags == WTS_SESSIONSTATE_LOCK == 0).</summary>
    public static bool? IsLocked()
    {
        int? f = RawFlags();
        if (f == null) return null;
        return f.Value == 0;
    }
}