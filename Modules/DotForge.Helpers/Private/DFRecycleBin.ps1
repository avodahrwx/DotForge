#Requires -Version 7.2

function Resolve-DFDeletionTarget {
    <#
    .SYNOPSIS
        Turns a path the user typed into the files and folders to delete, refusing the dangerous ones.
    .DESCRIPTION
        The one place rmrf and trash decide what a path means. The exact name is
        tried first, then the wildcard. A drive root, the home folder, the current
        folder and any folder containing one of them are refused, and so is
        anything outside the file system. Reads only.
    .PARAMETER Path
        The path or wildcard as typed.
    .OUTPUTS
        One object per match, with Target (canonical path) and Problem (why it must
        not be deleted, or $null). Nothing when nothing matches.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $separator = [IO.Path]::DirectorySeparatorChar
    $protectedPaths = @($HOME, (Get-Location -PSProvider FileSystem).ProviderPath) |
        ForEach-Object { (ConvertTo-DFPath $_).TrimEnd($separator) + $separator }

    $items = @(Get-Item -LiteralPath $Path -Force -ErrorAction Ignore)
    if (-not $items) { $items = @(Get-Item -Path $Path -Force -ErrorAction Ignore) }

    foreach ($item in $items) {
        if ($item -isnot [IO.FileSystemInfo]) {
            [pscustomobject]@{ Target = $Path; Problem = "Not a file system path, so not deleted: $Path" }
            continue
        }
        $target = ConvertTo-DFPath $item.FullName
        $prefix = $target.TrimEnd($separator) + $separator
        $holdsProtected = $protectedPaths.Where({
            $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
        $problem = if ($target -eq [IO.Path]::GetPathRoot($target) -or $holdsProtected) {
            "Refusing to delete '$target': it is, or contains, a drive root, your home folder or the current folder."
        }
        [pscustomobject]@{ Target = $target; Problem = $problem }
    }
}

function Send-DFItemToRecycleBin {
    <#
    .SYNOPSIS
        Moves one file or folder to the Windows Recycle Bin, or leaves it where it is.
    .DESCRIPTION
        Uses the shell's IFileOperation and shows no dialogs. Windows deletes an
        item for good when it can't be recycled, so a progress sink checks the flag
        Windows passes before each delete and stops the operation when it says so.
        Tests mock this function: none may use the real Recycle Bin.
    .PARAMETER Path
        The canonical path of the item.
    .OUTPUTS
        System.String: 'Recycled', 'NoRecycleBin' (nothing deleted), or 'Failed 0x...'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not ('DotForge.RecycleBin' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace DotForge {
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IShellItem { }

    [ComImport, Guid("04b0f1a7-9490-44bc-96e1-4296a31252e2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IFileOperationProgressSink {
        [PreserveSig] int StartOperations();
        [PreserveSig] int FinishOperations(int hr);
        [PreserveSig] int PreRenameItem(uint f, IntPtr i, IntPtr n);
        [PreserveSig] int PostRenameItem(uint f, IntPtr i, IntPtr n, int hr, IntPtr c);
        [PreserveSig] int PreMoveItem(uint f, IntPtr i, IntPtr d, IntPtr n);
        [PreserveSig] int PostMoveItem(uint f, IntPtr i, IntPtr d, IntPtr n, int hr, IntPtr c);
        [PreserveSig] int PreCopyItem(uint f, IntPtr i, IntPtr d, IntPtr n);
        [PreserveSig] int PostCopyItem(uint f, IntPtr i, IntPtr d, IntPtr n, int hr, IntPtr c);
        [PreserveSig] int PreDeleteItem(uint f, IntPtr i);
        [PreserveSig] int PostDeleteItem(uint f, IntPtr i, int hr, IntPtr c);
        [PreserveSig] int PreNewItem(uint f, IntPtr d, IntPtr n);
        [PreserveSig] int PostNewItem(uint f, IntPtr d, IntPtr n, IntPtr t, uint a, int hr, IntPtr c);
        [PreserveSig] int UpdateProgress(uint t, uint s);
        [PreserveSig] int ResetTimer();
        [PreserveSig] int PauseTimer();
        [PreserveSig] int ResumeTimer();
    }

    [ComImport, Guid("947aab5f-0a5c-4c13-b4d6-4bf7836fc9f8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IFileOperation {
        uint Advise(IFileOperationProgressSink sink);
        void Unadvise(uint cookie);
        void SetOperationFlags(uint flags);
        void SetProgressMessage(IntPtr m);
        void SetProgressDialog(IntPtr d);
        void SetProperties(IntPtr p);
        void SetOwnerWindow(IntPtr w);
        void ApplyPropertiesToItem(IntPtr i);
        void ApplyPropertiesToItems(IntPtr i);
        void RenameItem(IntPtr i, IntPtr n, IntPtr s);
        void RenameItems(IntPtr i, IntPtr n);
        void MoveItem(IntPtr i, IntPtr d, IntPtr n, IntPtr s);
        void MoveItems(IntPtr i, IntPtr d);
        void CopyItem(IntPtr i, IntPtr d, IntPtr n, IntPtr s);
        void CopyItems(IntPtr i, IntPtr d);
        void DeleteItem(IShellItem item, IntPtr sink);
        void DeleteItems(IntPtr items);
        void NewItem(IntPtr d, uint a, IntPtr n, IntPtr t, IntPtr s);
        [PreserveSig] int PerformOperations();
        [PreserveSig] int GetAnyOperationsAborted(out int aborted);
    }

    [ComVisible(true)]
    internal sealed class RecycleOnlySink : IFileOperationProgressSink {
        const uint RecycleIfPossible = 0x80;
        const int Abort = unchecked((int)0x80004004);
        internal bool Refused, Recycled; internal int DeleteResult;
        public int StartOperations() { return 0; }
        public int FinishOperations(int hr) { return 0; }
        public int PreRenameItem(uint f, IntPtr i, IntPtr n) { return 0; }
        public int PostRenameItem(uint f, IntPtr i, IntPtr n, int hr, IntPtr c) { return 0; }
        public int PreMoveItem(uint f, IntPtr i, IntPtr d, IntPtr n) { return 0; }
        public int PostMoveItem(uint f, IntPtr i, IntPtr d, IntPtr n, int hr, IntPtr c) { return 0; }
        public int PreCopyItem(uint f, IntPtr i, IntPtr d, IntPtr n) { return 0; }
        public int PostCopyItem(uint f, IntPtr i, IntPtr d, IntPtr n, int hr, IntPtr c) { return 0; }
        public int PreDeleteItem(uint f, IntPtr i) {
            if ((f & RecycleIfPossible) != 0) return 0;
            Refused = true;
            return Abort;
        }
        public int PostDeleteItem(uint f, IntPtr i, int hr, IntPtr created) {
            DeleteResult = hr;
            if (created != IntPtr.Zero) Recycled = true;
            return 0;
        }
        public int PreNewItem(uint f, IntPtr d, IntPtr n) { return 0; }
        public int PostNewItem(uint f, IntPtr d, IntPtr n, IntPtr t, uint a, int hr, IntPtr c) { return 0; }
        public int UpdateProgress(uint t, uint s) { return 0; }
        public int ResetTimer() { return 0; }
        public int PauseTimer() { return 0; }
        public int ResumeTimer() { return 0; }
    }

    public static class RecycleBin {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
        static extern void SHCreateItemFromParsingName(string path, IntPtr bind, [In] ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IShellItem item);

        // Returns "Recycled", "NoRecycleBin", or "Failed 0x...".
        public static string Send(string path) {
            string result = null; Exception error = null;
            var thread = new Thread(() => {
                try { result = SendCore(path); } catch (Exception e) { error = e; }
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start(); thread.Join();
            if (error != null) throw new InvalidOperationException(error.Message, error);
            return result;
        }

        static string SendCore(string path) {
            var iid = typeof(IShellItem).GUID;
            IShellItem item;
            SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out item);
            var op = (IFileOperation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("3ad05575-8857-4850-9277-11b85bdb8e09")));
            try {
                // SILENT | NOCONFIRMATION | ALLOWUNDO | NOERRORUI | NO_CONNECTED_ELEMENTS | RECYCLEONDELETE | EARLYFAILURE
                op.SetOperationFlags(0x4 | 0x10 | 0x40 | 0x400 | 0x2000 | 0x80000 | 0x100000);
                var sink = new RecycleOnlySink();
                uint cookie = op.Advise(sink);
                op.DeleteItem(item, IntPtr.Zero);
                int hr = op.PerformOperations();
                int aborted; op.GetAnyOperationsAborted(out aborted);
                op.Unadvise(cookie);
                if (sink.Refused) return "NoRecycleBin";
                if (hr < 0) return "Failed 0x" + hr.ToString("X8");
                if (sink.DeleteResult < 0) return "Failed 0x" + sink.DeleteResult.ToString("X8");
                if (aborted != 0 || !sink.Recycled) return "Failed 0x80004004";
                return "Recycled";
            } finally { Marshal.FinalReleaseComObject(op); Marshal.FinalReleaseComObject(item); }
        }
    }
}
'@
    }
    [DotForge.RecycleBin]::Send($Path)
}
