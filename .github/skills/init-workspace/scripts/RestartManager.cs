using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace WorkspaceSetup
{
    public static class RestartManager
    {
        private const int MoreData = 234;

        [StructLayout(LayoutKind.Sequential)]
        public struct ProcessIdentity
        {
            public int Id;
            public uint StartTimeLow;
            public uint StartTimeHigh;

            public long StartFileTime
            {
                get { return ((long)StartTimeHigh << 32) | StartTimeLow; }
            }
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct ProcessInfo
        {
            public ProcessIdentity Process;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
            public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
            public string ServiceName;
            public int ApplicationType;
            public uint Status;
            public uint SessionId;
            [MarshalAs(UnmanagedType.Bool)]
            public bool Restartable;
        }

        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern int RmStartSession(out uint session, int flags, StringBuilder sessionKey);

        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern int RmRegisterResources(uint session, uint fileCount,
            [In, MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.LPWStr)] string[] files,
            uint appCount, IntPtr apps, uint serviceCount, IntPtr services);

        [DllImport("rstrtmgr.dll", ExactSpelling = true)]
        private static extern int RmGetList(uint session, out uint needed, ref uint count,
            [In, Out] ProcessInfo[] processes, out uint rebootReasons);

        [DllImport("rstrtmgr.dll", ExactSpelling = true)]
        private static extern int RmEndSession(uint session);

        public static ProcessIdentity[] GetFileProcesses(string file)
        {
            uint session;
            Check(RmStartSession(out session, 0, new StringBuilder(33)));
            try
            {
                Check(RmRegisterResources(session, 1, new[] { file }, 0, IntPtr.Zero, 0, IntPtr.Zero));
                uint needed, reasons, count = 0;
                int result = RmGetList(session, out needed, ref count, null, out reasons);
                if (result != MoreData)
                {
                    Check(result);
                    return new ProcessIdentity[0];
                }

                count = needed;
                var processes = new ProcessInfo[count];
                Check(RmGetList(session, out needed, ref count, processes, out reasons));

                var identities = new List<ProcessIdentity>();
                for (int i = 0; i < count; i++)
                {
                    const int Service = 3;
                    const int Critical = 1000;
                    if (processes[i].ApplicationType != Service && processes[i].ApplicationType != Critical)
                        identities.Add(processes[i].Process);
                }
                return identities.ToArray();
            }
            finally
            {
                RmEndSession(session);
            }
        }

        private static void Check(int result)
        {
            if (result != 0)
                throw new Win32Exception(result);
        }
    }
}
