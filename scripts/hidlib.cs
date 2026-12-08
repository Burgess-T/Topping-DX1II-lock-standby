
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public class HidDev {
  const int DIGCF_PRESENT = 0x02, DIGCF_DEVICEINTERFACE = 0x10;
  const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
  const uint FILE_SHARE_READ = 1, FILE_SHARE_WRITE = 2;
  const uint OPEN_EXISTING = 3, FILE_FLAG_OVERLAPPED = 0x40000000;
  const int ERROR_IO_PENDING = 997;

  [StructLayout(LayoutKind.Sequential)]
  struct SP_DEVICE_INTERFACE_DATA { public uint cbSize; public Guid InterfaceClassGuid; public uint Flags; public IntPtr Reserved; }

  [StructLayout(LayoutKind.Sequential)]
  public struct HIDD_ATTRIBUTES { public uint Size; public ushort VendorID; public ushort ProductID; public ushort VersionNumber; }

  [StructLayout(LayoutKind.Sequential)]
  public struct HIDP_CAPS {
    public ushort Usage; public ushort UsagePage;
    public ushort InputReportByteLength; public ushort OutputReportByteLength; public ushort FeatureReportByteLength;
    [MarshalAs(UnmanagedType.ByValArray, SizeConst = 17)] public ushort[] Reserved;
    public ushort NumberLinkCollectionNodes;
    public ushort NumberInputButtonCaps; public ushort NumberInputValueCaps; public ushort NumberInputDataIndices;
    public ushort NumberOutputButtonCaps; public ushort NumberOutputValueCaps; public ushort NumberOutputDataIndices;
    public ushort NumberFeatureButtonCaps; public ushort NumberFeatureValueCaps; public ushort NumberFeatureDataIndices;
  }

  [StructLayout(LayoutKind.Sequential)]
  struct OVERLAPPED { public IntPtr Internal; public IntPtr InternalHigh; public uint Offset; public uint OffsetHigh; public IntPtr hEvent; }

  [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid g);
  [DllImport("hid.dll")] static extern bool HidD_GetAttributes(IntPtr h, ref HIDD_ATTRIBUTES a);
  [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(IntPtr h, out IntPtr p);
  [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr p);
  [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, ref HIDP_CAPS c);
  [DllImport("hid.dll")] static extern bool HidD_SetOutputReport(IntPtr h, byte[] buf, uint len);
  [DllImport("hid.dll")] static extern bool HidD_GetFeature(IntPtr h, byte[] buf, uint len);

  [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr e, IntPtr h, uint f);
  [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr h, IntPtr info, ref Guid g, uint i, ref SP_DEVICE_INTERFACE_DATA d);
  [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr h, ref SP_DEVICE_INTERFACE_DATA d, IntPtr detail, uint size, out uint needed, IntPtr info);
  [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr h);

  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr tmpl);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadFile(IntPtr h, byte[] buf, uint len, out uint read, ref OVERLAPPED ov);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetOverlappedResult(IntPtr h, ref OVERLAPPED ov, out uint transferred, bool wait);
  [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateEvent(IntPtr sec, bool manual, bool init, IntPtr name);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool ResetEvent(IntPtr h);
  [DllImport("kernel32.dll", SetLastError = true)] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool CancelIo(IntPtr h);

  public static List<string> FindPaths() {
    var list = new List<string>();
    Guid g; HidD_GetHidGuid(out g);
    IntPtr hs = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (hs == new IntPtr(-1)) return list;
    for (uint i = 0; ; i++) {
      var did = new SP_DEVICE_INTERFACE_DATA();
      did.cbSize = (uint)Marshal.SizeOf(typeof(SP_DEVICE_INTERFACE_DATA));
      if (!SetupDiEnumDeviceInterfaces(hs, IntPtr.Zero, ref g, i, ref did)) break;
      uint need = 0;
      SetupDiGetDeviceInterfaceDetail(hs, ref did, IntPtr.Zero, 0, out need, IntPtr.Zero);
      if (need == 0) continue;
      IntPtr buf = Marshal.AllocHGlobal((int)need);
      try {
        Marshal.WriteInt32(buf, 0, IntPtr.Size == 8 ? 8 : 6);
        if (SetupDiGetDeviceInterfaceDetail(hs, ref did, buf, need, out need, IntPtr.Zero)) {
          string path = Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 4));
          if (!string.IsNullOrEmpty(path)) list.Add(path);
        }
      } finally { Marshal.FreeHGlobal(buf); }
    }
    SetupDiDestroyDeviceInfoList(hs);
    return list;
  }

  public static IntPtr Open(string path, bool overlapped) {
    uint flags = overlapped ? FILE_FLAG_OVERLAPPED : 0;
    return CreateFile(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, flags, IntPtr.Zero);
  }
  public static void Close(IntPtr h) { if (h != IntPtr.Zero && h.ToInt64() != -1) CloseHandle(h); }
  public static bool IsValid(IntPtr h) { return h != IntPtr.Zero && h.ToInt64() != -1; }

  public static string Info(IntPtr h) {
    var a = new HIDD_ATTRIBUTES(); a.Size = (uint)Marshal.SizeOf(typeof(HIDD_ATTRIBUTES));
    string s = "";
    if (HidD_GetAttributes(h, ref a)) s += "VID=" + a.VendorID.ToString("X4") + " PID=" + a.ProductID.ToString("X4") + " REV=" + a.VersionNumber.ToString("X4");
    IntPtr pp;
    if (HidD_GetPreparsedData(h, out pp)) {
      var c = new HIDP_CAPS(); c.Reserved = new ushort[17];
      if (((uint)HidP_GetCaps(pp, ref c)) == 0x00110000) s += " UP=" + c.UsagePage.ToString("X4") + " U=" + c.Usage.ToString("X4") + " IN=" + c.InputReportByteLength + " OUT=" + c.OutputReportByteLength + " FEAT=" + c.FeatureReportByteLength;
      HidD_FreePreparsedData(pp);
    }
    return s;
  }

  public static bool Send(IntPtr h, byte[] payload) {
    return HidD_SetOutputReport(h, payload, (uint)payload.Length);
  }

  public static List<string> Listen(IntPtr h, int ms, int reportLen) {
    var res = new List<string>();
    IntPtr ev = CreateEvent(IntPtr.Zero, true, false, IntPtr.Zero);
    var sw = System.Diagnostics.Stopwatch.StartNew();
    byte[] buf = new byte[reportLen];
    while (sw.ElapsedMilliseconds < ms) {
      ResetEvent(ev);
      var ov = new OVERLAPPED(); ov.hEvent = ev;
      uint read = 0;
      bool ok = ReadFile(h, buf, (uint)buf.Length, out read, ref ov);
      if (!ok) {
        int err = Marshal.GetLastWin32Error();
        if (err != ERROR_IO_PENDING) { res.Add("READERR " + err); break; }
        uint left = (uint)Math.Max(0, ms - sw.ElapsedMilliseconds);
        uint w = WaitForSingleObject(ev, left);
        if (w != 0) { CancelIo(h); break; }
        if (!GetOverlappedResult(h, ref ov, out read, false)) { res.Add("OVERR " + Marshal.GetLastWin32Error()); break; }
      }
      if (read > 0) {
        var sb = new StringBuilder();
        for (int i = 0; i < read; i++) sb.Append(buf[i].ToString("X2")).Append(' ');
        res.Add(sb.ToString().Trim());
      }
    }
    CloseHandle(ev);
    return res;
  }
// ---------- send + listen ----------
  static volatile bool _stop;
  static List<string> _res;
  public static int LastWriteError = 0;

  public static List<string> SendAndListen(IntPtr wh, IntPtr rh, List<byte[]> payloads, int gapMs, int totalMs, int reportLen) {
    _res = new List<string>(); _stop = false;
    var th = new System.Threading.Thread(() => ReadLoop(rh, reportLen));
    th.IsBackground = true; th.Start();
    foreach (var p in payloads) {
      if (_stop) break;
      System.Threading.Thread.Sleep(gapMs);
      bool ok = HidD_SetOutputReport(wh, p, (uint)p.Length);
      lock (_res) _res.Add("SENT len=" + p.Length + " " + (ok ? "ok" : "FAIL err=" + Marshal.GetLastWin32Error()));
    }
    System.Threading.Thread.Sleep(totalMs);
    _stop = true;
    CancelIo(rh);
    th.Join(1500);
    List<string> r; lock (_res) r = new List<string>(_res);
    return r;
  }

  static void ReadLoop(IntPtr h, int reportLen) {
    IntPtr ev = CreateEvent(IntPtr.Zero, true, false, IntPtr.Zero);
    byte[] buf = new byte[reportLen];
    while (!_stop) {
      ResetEvent(ev);
      var ov = new OVERLAPPED(); ov.hEvent = ev;
      uint read = 0;
      bool ok = ReadFile(h, buf, (uint)buf.Length, out read, ref ov);
      if (!ok) {
        int err = Marshal.GetLastWin32Error();
        if (err != ERROR_IO_PENDING) { lock (_res) _res.Add("READERR " + err); break; }
        uint w = WaitForSingleObject(ev, 500);
        if (w != 0) continue;
        if (!GetOverlappedResult(h, ref ov, out read, false)) { lock (_res) _res.Add("OVERR " + Marshal.GetLastWin32Error()); continue; }
      }
      if (read > 0) {
        var sb = new StringBuilder();
        for (int i = 0; i < read; i++) sb.Append(buf[i].ToString("X2")).Append(' ');
        lock (_res) _res.Add("RECV " + sb.ToString().Trim());
      }
    }
    CloseHandle(ev);
  }
// ---------- synchronous write via WriteFile ----------
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool WriteFile(IntPtr h, byte[] buf, uint len, out uint written, IntPtr ov);

  public static string WriteSync(IntPtr h, byte[] payload) {
    uint written = 0;
    bool ok = WriteFile(h, payload, (uint)payload.Length, out written, IntPtr.Zero);
    if (ok) return "ok written=" + written;
    return "FAIL err=" + Marshal.GetLastWin32Error();
  }
}
