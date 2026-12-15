# Cleanup workspace: importing defines functions only. Scans never clean files.
# Existing PremiumCacheCleanup.ps1 supplies fixed-path/update-activity helpers.
function Initialize-TaC9CleanupFileAccess {
    if ('TaC9CleanupV1.FileAccess' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace TaC9CleanupV1 {
 public sealed class Entry { public string Identity; public string Path; public long Length; public long Created; public long Modified; public bool Directory; }
 public sealed class TempResult {
  public long DeletedFiles, DeletedDirectories, DeletedBytes, LockedFiles, AccessDeniedItems, ProtectedItems, LinkedItems, NonemptyDirectories, ChangedItems, FailedFiles;
  public List<string> Details = new List<string>();
  public void Note(string path,string reason) { if(Details.Count<10) Details.Add(path+" - "+reason); }
 }
 public static class FileAccess {
  // A validation refusal is a safe skip, distinct from a failed delete.
  sealed class ChangedItem : IOException { public ChangedItem(string message) : base(message) {} }
  [StructLayout(LayoutKind.Sequential)] struct Info { public uint Attributes; public System.Runtime.InteropServices.ComTypes.FILETIME Creation; public System.Runtime.InteropServices.ComTypes.FILETIME Access; public System.Runtime.InteropServices.ComTypes.FILETIME Write; public uint Volume; public uint SizeHigh; public uint SizeLow; public uint Links; public uint IndexHigh; public uint IndexLow; }
  [StructLayout(LayoutKind.Sequential)] struct Disposition { public int Delete; }
  [StructLayout(LayoutKind.Sequential)] struct DispositionEx { public uint Flags; }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern SafeFileHandle CreateFile(string name,uint access,uint share,IntPtr security,uint creation,uint flags,IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint length,uint flags);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetLongPathName(string path,StringBuilder expanded,uint length);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref Disposition data,uint length);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetFileInformationByHandle(SafeFileHandle handle,int kind,ref DispositionEx data,uint length);
  static long Time(System.Runtime.InteropServices.ComTypes.FILETIME t) { return ((long)(uint)t.dwHighDateTime << 32) | (uint)t.dwLowDateTime; }
  static Entry Read(SafeFileHandle handle,string path,bool canonical=false) {
   Info info; if (!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if ((info.Attributes & 0x400)!=0) throw new ChangedItem("Reparse points are excluded.");
   var final=new StringBuilder(512); uint n=GetFinalPathNameByHandle(handle,final,(uint)final.Capacity,0);
   if(n>=final.Capacity && n<=32768) { final.EnsureCapacity((int)n+1); n=GetFinalPathNameByHandle(handle,final,(uint)final.Capacity,0); }
   if(n==0 || n>=final.Capacity) throw new ChangedItem("The opened file path could not be verified.");
   string actual=final.ToString(); if(actual.StartsWith(@"\\?\")) actual=actual.Substring(4);
   string expected=(canonical?path:Path.GetFullPath(path)).TrimEnd('\\');
   if(!String.Equals(expected,actual,StringComparison.OrdinalIgnoreCase) && expected.IndexOf('~')>=0) {
    // Expand an 8.3 spelling such as ADMINI~1. This changes short names only;
    // a redirected parent still fails the exact final-name check below.
    var longName=new StringBuilder(32768);
    uint chars=GetLongPathName(@"\\?\"+expected,longName,(uint)longName.Capacity);
    if(chars!=0 && chars<longName.Capacity && longName.ToString().StartsWith(@"\\?\")) expected=longName.ToString(4,(int)chars-4);
   }
   if(!String.Equals(expected,actual,StringComparison.OrdinalIgnoreCase)) throw new ChangedItem("The file moved or its parent redirected.");
   return new Entry { Path=actual,Identity=info.Volume.ToString("X8")+":"+info.IndexHigh.ToString("X8")+info.IndexLow.ToString("X8"),Length=((long)info.SizeHigh<<32)|info.SizeLow,Created=Time(info.Creation),Modified=Time(info.Write),Directory=(info.Attributes&0x10)!=0 };
  }
  static SafeFileHandle Open(string path,bool remove) {
   // Delete handles deny write/delete sharing: validation and deletion operate on
   // the same immutable object. In-use files fail safely rather than being forced.
   var h=CreateFile(path,remove?0x10080u:0x80u,remove?1u:7u,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); } return h;
  }
  public static Entry Snapshot(string path) { using(var h=Open(path,false)) return Read(h,path); }
  public static Entry SnapshotHandle(SafeFileHandle handle,string path) { return Read(handle,path); }
  static void MarkForDeletion(SafeFileHandle handle) {
   var d=new Disposition { Delete=1 }; if(SetFileInformationByHandle(handle,4,ref d,4)) return;
   int error=Marshal.GetLastWin32Error(); if(error!=5) throw new Win32Exception(error);
   Info info; if(!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
   if((info.Attributes & 1)==0) throw new Win32Exception(error);
   // Retry only a read-only attribute failure, on the same verified DELETE
   // handle. FileDispositionInfoEx=21, DELETE|IGNORE_READONLY_ATTRIBUTE=0x11.
   // No POSIX semantics, attribute clearing or permission changes: in-use and
   // nonempty items still fail, and unsupported systems retain the file.
   var extended=new DispositionEx { Flags=0x11 };
   if(!SetFileInformationByHandle(handle,21,ref extended,4)) throw new Win32Exception(Marshal.GetLastWin32Error());
  }
  public static void DeleteVerified(string path,string identity,long created,long modified,long length,string expectedHash) {
   var h=CreateFile(path,0x80010080u,1u,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); }
   using(h) {
    var now=Read(h,path);
    if(now.Directory || now.Identity!=identity || now.Created!=created || now.Modified!=modified || now.Length!=length) throw new ChangedItem("The completed setup file changed since scanning.");
    using(var stream=new FileStream(h,System.IO.FileAccess.Read))
    using(var sha=System.Security.Cryptography.SHA256.Create()) {
     string hash=BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","");
     if(!String.Equals(hash,expectedHash,StringComparison.OrdinalIgnoreCase)) throw new ChangedItem("The completed setup checksum changed.");
     MarkForDeletion(h);
    }
   }
  }
  public static void Delete(string path,string identity,long created,long modified,long length,bool directory) {
   using(var h=Open(path,true)) {
    var now=Read(h,path);
    if(now.Identity!=identity || now.Created!=created || now.Directory!=directory || (!directory && (now.Modified!=modified || now.Length!=length))) throw new ChangedItem("The item changed since the scan; scan again.");
    // Both disposition forms refuse nonempty directories; never recursive.
    MarkForDeletion(h);
   }
  }

  [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
  struct FindData {
   public uint Attributes;
   public System.Runtime.InteropServices.ComTypes.FILETIME Creation,Access,Write;
   public uint SizeHigh,SizeLow,Reserved0,Reserved1;
   [MarshalAs(UnmanagedType.ByValTStr,SizeConst=260)] public string Name;
   [MarshalAs(UnmanagedType.ByValTStr,SizeConst=14)] public string Alternate;
  }
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr FindFirstFile(string path,out FindData data);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool FindNextFile(IntPtr find,out FindData data);
  [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr find);
  static IEnumerable<FindData> TempChildren(string folder) {
   FindData data;
   var find=FindFirstFile(@"\\?\"+folder+@"\*",out data);
   if(find==new IntPtr(-1)) {
    int error=Marshal.GetLastWin32Error();
    if(error==2) yield break;
    throw new Win32Exception(error);
   }
   try {
    do { if(data.Name!="." && data.Name!="..") yield return data; } while(FindNextFile(find,out data));
    int error=Marshal.GetLastWin32Error();
    if(error!=18) throw new Win32Exception(error);
   } finally { FindClose(find); }
  }
  static SafeFileHandle TempOpen(string path,uint access,uint share) {
   var h=CreateFile(@"\\?\"+path,access,share,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   if(h.IsInvalid) { int error=Marshal.GetLastWin32Error(); h.Dispose(); throw new Win32Exception(error); }
   return h;
  }
  static Entry TempRead(SafeFileHandle h,string path) {
   // path is already a verified absolute root plus leaf names from FindNextFile.
   // Avoid .NET Framework's MAX_PATH normalization for these native paths.
   return Read(h,path,true);
  }
  public static string IssueKind(Exception exception) {
   var cause=exception.GetBaseException();
   if(cause is ChangedItem) return "ChangedItems";
   if(cause is UnauthorizedAccessException || cause is System.Security.SecurityException) return "AccessDeniedItems";
   var native=cause as Win32Exception;
   int code=native!=null ? native.NativeErrorCode : ((cause.HResult >> 16) & 0xffff)==0x8007 ? cause.HResult & 0xffff : 0;
   switch(code) {
    case 2: case 3: case 303: return "Gone";
    case 32: case 33: case 1224: return "LockedFiles";
    case 5: case 19: case 65: case 1314: return "AccessDeniedItems";
    case 145: return "NonemptyDirectories";
    default: return "FailedFiles";
   }
  }
  static void TempFailure(TempResult result,string path,Exception exception) {
   switch(IssueKind(exception)) {
    case "Gone": return; // Already gone or pending deletion.
    case "LockedFiles": result.LockedFiles++; break;
    case "AccessDeniedItems": result.AccessDeniedItems++; break;
    case "NonemptyDirectories": result.NonemptyDirectories++; break;
    case "ChangedItems": result.ChangedItems++; break;
    default:
     // Preserve the first actionable error even with ten earlier skips.
     if(result.FailedFiles++==0 && result.Details.Count==10) result.Details.RemoveAt(9);
     result.Note(path,"Cleanup failed: "+exception.Message);
     return;
   }
   result.Note(path,exception.Message);
  }
  sealed class TempFolder : IDisposable {
   public string Path; public Entry Entry; public SafeFileHandle Pin; public IEnumerator<FindData> Children;
   public TempFolder(string path) {
    Path=path;
    // Hold each ancestor against rename during traversal. No DELETE right is
    // required to traverse a folder whose children can be removed.
    Pin=TempOpen(path,0x80,3);
    try {
     Entry=TempRead(Pin,path);
     if(!Entry.Directory) throw new ChangedItem("The expected temporary folder is no longer a directory.");
     Children=TempChildren(path).GetEnumerator();
    } catch { Pin.Dispose(); throw; }
   }
   public void Dispose() { try { Children.Dispose(); } finally { Pin.Dispose(); } }
  }
  // Operating-system sharing and ACLs decide whether an open file is deletable.
  // Verify and delete the same handle, without modifying ACLs, attributes or links.
  static void TempDelete(string path,Entry expectedFolder,TempResult result) {
   // Keep the name from being moved out of the verified tree between checks.
   using(var h=TempOpen(path,0x10080,3)) {
    Entry live=TempRead(h,path);
    if(expectedFolder==null ? live.Directory : !live.Directory || live.Identity!=expectedFolder.Identity || live.Created!=expectedFolder.Created)
     throw new ChangedItem("The temporary item was replaced during cleanup.");
    MarkForDeletion(h);
    if(live.Directory) result.DeletedDirectories++;
    else { result.DeletedFiles++; result.DeletedBytes+=live.Length; }
   }
  }
  static readonly System.Text.RegularExpressions.Regex tempWorkName=new System.Text.RegularExpressions.Regex(@"tac[-_ ]*9|protectedruntime|ps2exe",System.Text.RegularExpressions.RegexOptions.IgnoreCase);
  public static bool IsTempWorkName(string name) { return tempWorkName.IsMatch(name); }
  public static TempResult CleanTemp(string root,string identity,long created,string[] protectedPaths) {
   var result=new TempResult();
   var folders=new Stack<TempFolder>();
   try {
    var top=new TempFolder(root); folders.Push(top);
    if(top.Entry.Identity!=identity || top.Entry.Created!=created) throw new IOException("The Temp root changed since the preview. Scan again.");
    while(folders.Count!=0) {
     var folder=folders.Peek();
     bool next=false;
     try { next=folder.Children.MoveNext(); } catch(Exception error) { TempFailure(result,folder.Path,error); }
     if(!next) {
      folders.Pop().Dispose();
      if(folders.Count!=0) {
       try { TempDelete(folder.Path,folder.Entry,result); } catch(Exception error) { TempFailure(result,folder.Path,error); }
      }
      continue;
     }
     FindData child=folder.Children.Current;
     string path=folder.Path+@"\"+child.Name;
     bool protect=IsTempWorkName(child.Name);
     foreach(string reserved in protectedPaths) {
      if(path.Equals(reserved,StringComparison.OrdinalIgnoreCase) || path.StartsWith(reserved+@"\",StringComparison.OrdinalIgnoreCase)) { protect=true; break; }
     }
     if(protect) { result.ProtectedItems++; result.Note(path,"Protected Suite or running-process files."); continue; }
     if((child.Attributes&0x400)!=0) { result.LinkedItems++; result.Note(path,"Reparse point retained."); continue; }
     try {
      if((child.Attributes&0x10)!=0) folders.Push(new TempFolder(path));
      else TempDelete(path,null,result);
     } catch(Exception error) { TempFailure(result,path,error); }
    }
   } finally { while(folders.Count!=0) folders.Pop().Dispose(); }
   return result;
  }
 }
}
'@ -ErrorAction Stop | Out-Null
}

function Get-TaC9CleanupWorkspaceSid { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }

function Get-TaC9CleanupWorkspaceStore {
    param([string]$LogRoot)
    $root = Assert-TaC9CleanupPath -Path (Join-Path $LogRoot 'Workspace') -BasePath $LogRoot
    New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop | Out-Null
    # Scan paths are encrypted for this token. Every path is additionally checked
    # against a freshly discovered fixed category before it can be used.
    Add-Type -AssemblyName System.Security -ErrorAction Stop
    return $root
}

function New-TaC9CleanupWorkspaceTarget {
    param([string]$Base, [string]$Relative, [string]$Filter='*', [bool]$Flat=$false)
    return [pscustomobject]@{ Base=$Base; Path=(Join-Path $Base $Relative); Filter=$Filter; Flat=$Flat }
}

function Get-TaC9CleanupWorkspaceBrowserTargets {
    param([string]$Base, [string]$Relative, [switch]$Firefox)
    $root = Join-Path $Base $Relative
    try { $null = Assert-TaC9CleanupPath $root $Base } catch { return @() }
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return @() }
    $targets = [Collections.Generic.List[object]]::new()
    foreach ($profile in @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue)) {
        if (($profile.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if (-not $Firefox -and $profile.Name -notmatch '^(Default|Profile [0-9]+|Guest Profile)$') { continue }
        $leaves = if ($Firefox) { @('cache2') } else { @('Cache','Code Cache','GPUCache') }
        foreach ($leaf in $leaves) { $targets.Add((New-TaC9CleanupWorkspaceTarget $Base ($Relative + '\' + $profile.Name + '\' + $leaf))) }
    }
    return @($targets.ToArray())
}

function Get-TaC9CleanupWorkspaceCodTargets {
    # Discovery is bounded to launcher-declared/default libraries and exact game
    # suffixes. Never recursively search disks for a folder named shadercache.
    $roots = [Collections.Generic.List[object]]::new()
    $pf86 = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    if ($pf86) { $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=(Join-Path $pf86 'Call of Duty'); Marker='_retail_' }) }
    foreach ($registry in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')) {
        foreach ($entry in @(Get-ChildItem -LiteralPath $registry -ErrorAction SilentlyContinue)) {
            try {
                $value=Get-ItemProperty -LiteralPath $entry.PSPath -ErrorAction Stop
                if ($value.PSObject.Properties['DisplayName'] -and [string]$value.DisplayName -match '^Call of Duty' -and $value.PSObject.Properties['InstallLocation'] -and $value.InstallLocation) {
                    $location=([string]$value.InstallLocation).Trim().Trim('"').TrimEnd('\','/')
                    if ($location -match '^[A-Za-z]:\\') {
                        # Registry entries can name the game root or its retail/
                        # version/cache child; normalize at most three parents.
                        for ($level=0; $level -lt 4 -and $location; $level++) {
                            if ([IO.Path]::GetFileName($location) -ieq 'Call of Duty') { $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=$location; Marker='_retail_' }); break }
                            $location=Split-Path $location -Parent
                        }
                    }
                }
            } catch {}
        }
    }
    $steamRoots = [Collections.Generic.List[string]]::new()
    if ($pf86) { $steamRoots.Add((Join-Path $pf86 'Steam')) }
    foreach ($key in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')) {
        try {
            $value=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach ($name in @('SteamPath','InstallPath')) { if ($value.PSObject.Properties[$name] -and $value.$name) { $steamRoots.Add(([string]$value.$name).Replace('/','\')) } }
        } catch {}
    }
    foreach ($steam in @($steamRoots.ToArray())) {
      foreach ($libraryRelative in @('steamapps\libraryfolders.vdf','config\libraryfolders.vdf')) {
        $library=Join-Path $steam $libraryRelative
        if ((Test-Path -LiteralPath $library -PathType Leaf) -and (Get-Item -LiteralPath $library -ErrorAction SilentlyContinue).Length -le 1048576) {
            try {
                $content=[IO.File]::ReadAllText($library)
                foreach ($match in [regex]::Matches($content, '"(?:path|[0-9]+)"\s+"([^"\r\n]+)"')) {
                    $candidate=$match.Groups[1].Value.Replace('\\','\')
                    if ($candidate -match '^[A-Za-z]:\\') { $steamRoots.Add($candidate) }
                }
            } catch {}
        }
      }
    }
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [IO.DriveType]::Fixed) {
            $steamRoots.Add((Join-Path $drive.RootDirectory.FullName 'SteamLibrary'))
            $roots.Add([pscustomobject]@{ Launcher='xbox'; Root=(Join-Path $drive.RootDirectory.FullName 'XboxGames\Call of Duty'); Marker='Content' })
            foreach ($relative in @('Program Files (x86)\Call of Duty','Program Files\Call of Duty','Games\Call of Duty','Battle.net\Call of Duty','Call of Duty')) {
                $roots.Add([pscustomobject]@{ Launcher='battlenet'; Root=(Join-Path $drive.RootDirectory.FullName $relative); Marker='_retail_' })
            }
        }
    }
    foreach ($steam in @($steamRoots.ToArray() | Select-Object -Unique)) {
        $common=Join-Path $steam 'steamapps\common'
        $roots.Add([pscustomobject]@{ Launcher='steam'; Root=(Join-Path $common 'Call of Duty HQ'); Marker='' })
        foreach ($manifest in @(Get-ChildItem -LiteralPath (Join-Path $steam 'steamapps') -File -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | Select-Object -First 512)) {
          if ($manifest.Length -le 1048576) {
            try {
                $content=[IO.File]::ReadAllText($manifest.FullName)
                $match=[regex]::Match($content, '"installdir"\s+"([^"\\/\r\n]+)"')
                $name=[regex]::Match($content, '"name"\s+"([^"\r\n]+)"')
                if ($name.Success -and $name.Groups[1].Value -match '(?i)Call of Duty' -and $name.Groups[1].Value -notmatch '(?i)beta' -and $match.Success -and $match.Groups[1].Value -notmatch '(?i)beta|^\.{1,2}$' -and $match.Groups[1].Value.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -lt 0) {
                    $roots.Add([pscustomobject]@{ Launcher='steam'; Root=(Join-Path $common $match.Groups[1].Value); Marker='' })
                }
            } catch {}
          }
        }
    }
    $result=@{}
    foreach ($launcher in @('battlenet','steam','xbox')) {
        foreach ($game in @('cod25','cod26')) {
            $targets=[Collections.Generic.List[object]]::new()
            foreach ($candidate in @($roots.ToArray() | Where-Object Launcher -eq $launcher)) {
                if ($launcher -eq 'steam' -and $game -eq 'cod25' -and [IO.Path]::GetFileName($candidate.Root) -ine 'Call of Duty HQ') { continue }
                $relative=if ($candidate.Marker) { $candidate.Marker + '\' + $game + '\shadercache' } else { $game + '\shadercache' }
                $path=Join-Path $candidate.Root $relative
                if ($game -eq 'cod25' -and $launcher -eq 'battlenet' -and -not (Test-Path -LiteralPath $path -PathType Container)) {
                    # Legacy Battle.net BO7 layouts are considered only when the
                    # retail cache is absent and never under XboxGames.
                    foreach ($fallback in @('cod25\shadercache','Content\cod25\shadercache')) {
                        if ($candidate.Root -notmatch '(?i)\\XboxGames\\' -and (Test-Path -LiteralPath (Join-Path $candidate.Root $fallback) -PathType Container)) { $relative=$fallback; $path=Join-Path $candidate.Root $relative; break }
                    }
                }
                if (Test-Path -LiteralPath $path -PathType Container) {
                    try { $null=Assert-TaC9CleanupPath $path $candidate.Root; $targets.Add((New-TaC9CleanupWorkspaceTarget $candidate.Root $relative)) } catch {}
                }
            }
            $result[($game + '-' + $launcher)]=@($targets.ToArray() | Sort-Object Path -Unique)
        }
    }
    return $result
}

function Initialize-TaC9CleanupRecycleBinNative {
    if ('TaC9CleanupRecycleBinV1.Shell' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace TaC9CleanupRecycleBinV1 {
 public sealed class State { public int HResult; public long ItemCount; public long Bytes; }
 public static class Shell {
  // shellapi.h uses one-byte packing on x86 and normal alignment on x64.
  [StructLayout(LayoutKind.Sequential,Pack=1)] public struct QueryInfo32 { public uint Size; public long Bytes; public long Items; }
  [StructLayout(LayoutKind.Sequential)] public struct QueryInfo64 { public uint Size; public long Bytes; public long Items; }
  [DllImport("shell32.dll",EntryPoint="SHQueryRecycleBinW",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int Query32(string root,ref QueryInfo32 info);
  [DllImport("shell32.dll",EntryPoint="SHQueryRecycleBinW",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int Query64(string root,ref QueryInfo64 info);
  [DllImport("shell32.dll",CharSet=CharSet.Unicode,ExactSpelling=true,PreserveSig=true)] static extern int SHEmptyRecycleBinW(IntPtr parent,string root,uint flags);
  public static State QueryAll() {
   if(IntPtr.Size==8) { var info=new QueryInfo64 { Size=(uint)Marshal.SizeOf(typeof(QueryInfo64)) }; int hr=Query64(null,ref info); return new State { HResult=hr,ItemCount=info.Items,Bytes=info.Bytes }; }
   else { var info=new QueryInfo32 { Size=(uint)Marshal.SizeOf(typeof(QueryInfo32)) }; int hr=Query32(null,ref info); return new State { HResult=hr,ItemCount=info.Items,Bytes=info.Bytes }; }
  }
  // The Suite has already confirmed whole-bin scope. Let Windows own deletion;
  // never recurse into raw $Recycle.Bin paths or change permissions/attributes.
  public static int EmptyAll() { return SHEmptyRecycleBinW(IntPtr.Zero,null,7); }
 }
}
'@ -ErrorAction Stop | Out-Null
}

function Get-TaC9CleanupWorkspaceRecycleBinState {
    if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
    Initialize-TaC9CleanupRecycleBinNative
    return [TaC9CleanupRecycleBinV1.Shell]::QueryAll()
}

function Invoke-TaC9CleanupWorkspaceEmptyRecycleBin {
    if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
    Initialize-TaC9CleanupRecycleBinNative
    return [pscustomobject]@{ HResult=[TaC9CleanupRecycleBinV1.Shell]::EmptyAll() }
}

function Assert-TaC9CleanupWorkspaceRecycleBinState {
    param($State)
    foreach ($name in @('HResult','ItemCount','Bytes')) { if ($null -eq $State -or -not $State.PSObject.Properties[$name] -or $null -eq $State.$name) { throw 'Windows did not return a complete Recycle Bin state.' } }
    if ([int]$State.HResult -ne 0) { throw ('Windows could not query the Recycle Bin (HRESULT 0x{0:X8}).' -f [int]$State.HResult) }
    if ([long]$State.ItemCount -lt 0 -or [long]$State.Bytes -lt 0) { throw 'Windows returned an invalid Recycle Bin count or size.' }
}

function Invoke-TaC9CleanupWorkspaceWholeRecycleBin {
    param($Saved)
    $result=New-TaC9CleanupResult
    $result | Add-Member -NotePropertyMembers @{ RecycleBinScope='current-user-all-drives'; BeforeItemCount=$null; RemainingItemCount=$null; RemainingBytes=$null; EmptyHResult=$null; VerificationHResult=$null; BytesMeasured=$false }
    try {
        if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
        if ($null -eq $Saved -or -not $Saved.PSObject.Properties['recycleBinScope'] -or $Saved.recycleBinScope -cne 'current-user-all-drives') { throw 'Scan again and confirm the entire current-user Recycle Bin before emptying it.' }
        $before=Get-TaC9CleanupWorkspaceRecycleBinState
        Assert-TaC9CleanupWorkspaceRecycleBinState $before
        $result.BeforeItemCount=[long]$before.ItemCount
    } catch { $result.Status='FAIL'; $result.Message=$_.Exception.Message; return $result }
    $emptyError=''
    try {
        $empty=Invoke-TaC9CleanupWorkspaceEmptyRecycleBin
        if ($null -eq $empty -or -not $empty.PSObject.Properties['HResult'] -or $null -eq $empty.HResult) { throw 'Windows did not return the Empty Recycle Bin result.' }
        $result.EmptyHResult=[int]$empty.HResult
        if ($result.EmptyHResult -ne 0) { $emptyError='Windows could not complete Empty Recycle Bin (HRESULT 0x{0:X8}).' -f $result.EmptyHResult }
    } catch { $emptyError=$_.Exception.Message }
    try {
        $after=Get-TaC9CleanupWorkspaceRecycleBinState
        if ($null -ne $after -and $after.PSObject.Properties['HResult'] -and $null -ne $after.HResult) { $result.VerificationHResult=[int]$after.HResult }
        Assert-TaC9CleanupWorkspaceRecycleBinState $after
        $result.RemainingItemCount=[long]$after.ItemCount; $result.RemainingBytes=[long]$after.Bytes
    } catch {
        $result.Status=if ($emptyError) { 'FAIL' } else { 'WARN' }
        $result.Message=($emptyError+' Windows could not verify the remaining Recycle Bin contents. '+$_.Exception.Message).Trim()
        return $result
    }
    if ($emptyError) { $result.Status='FAIL'; $result.Message=$emptyError+' Windows reports '+$result.RemainingItemCount+' item(s) remaining.' }
    elseif ($result.RemainingItemCount -gt 0) { $result.Status='WARN'; $result.Message='Windows completed the empty operation but reports '+$result.RemainingItemCount+' item(s) still in the Recycle Bin. Review the remaining items.' }
    elseif ($result.RemainingBytes -gt 0) { $result.Status='WARN'; $result.Message='Windows reports no remaining items but still reports '+$result.RemainingBytes+' bytes in the Recycle Bin. An empty state could not be confirmed.' }
    else { $result.Status='OK'; $result.Message="Windows reports the current user's Recycle Bin is empty on all drives. Items added since scanning were included. Exact deleted-file counts and freed bytes are not reported by Windows." }
    return $result
}

function Get-TaC9CleanupWorkspaceRecycleTargets {
    if (Test-TaC9CleanupSystemAccount) { return @() }
    $sid=Get-TaC9CleanupWorkspaceSid
    $targets=[Collections.Generic.List[object]]::new()
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [IO.DriveType]::Fixed) {
            $base=Join-Path $drive.RootDirectory.FullName '$Recycle.Bin'
            $target=Join-Path $base $sid
            if (Test-Path -LiteralPath $target -PathType Container) { $targets.Add((New-TaC9CleanupWorkspaceTarget $base $sid)) }
        }
    }
    return @($targets.ToArray())
}

function Get-TaC9CleanupWorkspaceCatalog {
    $known=Get-TaC9CleanupKnownFolders
    $items=[Collections.Generic.List[object]]::new()
    function AddCategory([string]$Id,[string]$Label,[string]$Group,[string]$Description,[bool]$Default,[object[]]$Targets,[int]$Age=0,[string[]]$Processes=@(),[string]$Mode='Files',[string]$Confirm='',[string]$Unavailable='') {
        $items.Add([pscustomobject]@{ Id=$Id; Label=$Label; Group=$Group; Description=$Description; Default=$Default; Targets=@($Targets); Age=$Age; Processes=@($Processes); Mode=$Mode; Confirm=$Confirm; Unavailable=$Unavailable })
    }
    AddCategory 'user-temp' 'User temporary files' 'recommended' 'Clean the current contents of your Temp folder, including files created or changed after the preview. Remove empty folders and keep protected work and files Windows has locked.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Temp'))
    AddCategory 'windows-temp' 'Windows temporary files' 'recommended' 'Clean the current contents of Windows Temp, including files created or changed after the preview. Remove empty folders and keep protected work and files Windows has locked.' $true @((New-TaC9CleanupWorkspaceTarget $known.Windows 'Temp'))
    AddCategory 'delivery-optimization' 'Delivery Optimization cache' 'recommended' 'Use the supported Windows cache API when Delivery Optimization is not downloading and Windows is not installing updates. Pinned content is retained; exact deleted bytes are not reported.' $true @() 0 @() 'DeliveryOptimization'
    AddCategory 'tac9-setup' 'TaC9 setup and recovery files' 'recommended' 'Remove verified leftovers from a completed Suite update. The installed Suite, saved rollback copy and recovery files are preserved.' $true @() 0 @() 'Setup'
    foreach ($browser in @(@('brave','Brave','BraveSoftware\Brave-Browser\User Data','brave'),@('chrome','Chrome','Google\Chrome\User Data','chrome'),@('edge','Edge','Microsoft\Edge\User Data','msedge'))) {
        AddCategory ($browser[0]+'-cache') ($browser[1]+' browser cache') 'browsers' 'Cached pages and code from detected profiles, with no age cutoff. Running browsers are allowed; files in use are skipped. Cookies, passwords, history and downloads are preserved.' $true @(Get-TaC9CleanupWorkspaceBrowserTargets $known.LocalAppData $browser[2]) 0 @($browser[3])
    }
    AddCategory 'firefox-cache' 'Firefox browser cache' 'browsers' 'Disk cache from detected profiles, with no age cutoff. Firefox may stay open; files in use are skipped. Cookies, passwords, history and downloads are preserved.' $true @(Get-TaC9CleanupWorkspaceBrowserTargets $known.LocalAppData 'Mozilla\Firefox\Profiles' -Firefox) 0 @('firefox')
    AddCategory 'nvidia-shaders' 'NVIDIA shader caches' 'shaders' 'Manual reset for graphics troubleshooting. Shaders rebuild and games may stutter or load longer initially. Closing games allows a fuller reset; in-use files are skipped.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA\DXCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA\GLCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'NVIDIA Corporation\NV_Cache'),(New-TaC9CleanupWorkspaceTarget $known.ProgramData 'NVIDIA Corporation\NV_Cache')) 0 @('cod','cod22-cod','cod23-cod','cod24-cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    AddCategory 'directx-shaders' 'Windows DirectX shader cache' 'shaders' 'Manual shader reset. Games rebuild these files; locked files are retained.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'D3DSCache')) 0 @('cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    AddCategory 'amd-shaders' 'AMD shader caches' 'shaders' 'Manual reset for AMD graphics troubleshooting. Games rebuild these files; locked files are retained.' $false @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\DxCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\DxcCache'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'AMD\GLCache')) 0 @('cod','cod25','cod26','VALORANT-Win64-Shipping') 'Files' 'shader'
    $cod=Get-TaC9CleanupWorkspaceCodTargets
    foreach ($game in @('cod25','cod26')) {
        foreach ($launcher in @('battlenet','steam','xbox')) {
            $name=if ($game -eq 'cod25') { 'Black Ops 7' } else { 'MW4' }
            $store=if ($launcher -eq 'battlenet') { 'Battle.net' } elseif ($launcher -eq 'steam') { 'Steam' } else { 'Xbox' }
            AddCategory ($game+'-'+$launcher) ($name+' shaders - '+$store) 'shaders' 'Only the verified game shadercache folder. Configs and saves are preserved. Closing the game and launcher allows a fuller reset; in-use files are skipped. Shaders compile again.' $false @($cod[$game+'-'+$launcher]) 0 @('cod','cod25','cod26','cod22-cod','cod23-cod','cod24-cod','Battle.net','Agent','steam','XboxPcApp','GamingServicesUI') 'Files' 'shader'
        }
    }
    AddCategory 'thumbnails' 'Thumbnail cache' 'recommended' 'Windows rebuilds thumbnail previews. Explorer stays open; locked databases are skipped.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Microsoft\Windows\Explorer' 'thumbcache_*.db' $true))
    AddCategory 'archived-error-reports' 'Archived Windows error reports' 'review' 'Archived reports with no age cutoff. Queued and pending reports are preserved; files in use are skipped.' $false @((New-TaC9CleanupWorkspaceTarget $known.ProgramData 'Microsoft\Windows\WER\ReportArchive'),(New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'Microsoft\Windows\WER\ReportArchive')) 0 @('WerFault','WerFaultSecure','wermgr')
    AddCategory 'crash-dumps' 'Crash dumps' 'recommended' 'Crash dumps with no age cutoff. Files in use are skipped. Uncheck this category if the dumps are needed for an unresolved support case.' $true @((New-TaC9CleanupWorkspaceTarget $known.LocalAppData 'CrashDumps' '*.dmp' $true),(New-TaC9CleanupWorkspaceTarget $known.Windows 'Minidump' '*.dmp' $true)) 0 @('WerFault','WerFaultSecure','wermgr')
    AddCategory 'recycle-bin' 'Recycle Bin' 'recommended' "Run last and use Windows to empty the current user's entire Recycle Bin on all drives, including items added since scanning. Permanent deletion requires confirmation." $true @() 0 @() 'RecycleBinNative' 'recycle'
    AddCategory 'component-cleanup' 'Windows component cleanup (DISM)' 'deep' 'DISM StartComponentCleanup removes superseded Windows components. This is cleanup, not RestoreHealth repair. Runs only when servicing is idle; ResetBase is never used.' $false @() 0 @() 'ComponentCleanup' 'deep'
    return @($items.ToArray())
}

function Get-TaC9CleanupWorkspaceServicingProcessNames {
    # Service hosts and unrelated application installers are not proof of active
    # Windows servicing. This list is deliberately narrower than legacy cleanup.
    return @(Get-Process -Name @('DISM','DismHost','SetupHost','SetupPrep') -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
}

function Get-TaC9CleanupWorkspaceWuaInstallation {
    $installer=$null
    try {
        $installer=New-Object -ComObject Microsoft.Update.Installer -ErrorAction Stop
        return [pscustomobject]@{ Confirmed=$true; Busy=[bool]$installer.IsBusy; Reason='' }
    } catch {
        return [pscustomobject]@{ Confirmed=$false; Busy=$false; Reason=('Windows installation activity could not be confirmed: '+$_.Exception.Message) }
    } finally {
        if ($null -ne $installer -and [Runtime.InteropServices.Marshal]::IsComObject($installer)) { $null=[Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) }
    }
}

function Get-TaC9CleanupWorkspaceServicingActivity {
    # No BITS inspection: queued, paused or transferred jobs do not make the
    # machine busy, and ordinary file cleanup never depends on this probe.
    try {
        $processes=@(Get-TaC9CleanupWorkspaceServicingProcessNames)
        if ($processes.Count) { return [pscustomobject]@{ Confirmed=$true; Busy=$true; State='busy'; Reason=('Windows servicing is running ('+($processes -join ', ')+'). Try this category after it finishes.') } }
        $installation=Get-TaC9CleanupWorkspaceWuaInstallation
        if (-not $installation.Confirmed) { return [pscustomobject]@{ Confirmed=$false; Busy=$false; State='unsupported'; Reason=$installation.Reason } }
        if ($installation.Busy) { return [pscustomobject]@{ Confirmed=$true; Busy=$true; State='busy'; Reason='Windows Update confirms an installation in progress. Try this category after it finishes.' } }
        return [pscustomobject]@{ Confirmed=$true; Busy=$false; State='ready'; Reason='No active Windows installation or servicing tool was detected.' }
    } catch { return [pscustomobject]@{ Confirmed=$false; Busy=$false; State='unsupported'; Reason=('Windows servicing activity could not be confirmed: '+$_.Exception.Message) } }
}

function Get-TaC9CleanupWorkspaceDeliveryActivity {
    param($ServicingActivity=$null)
    if (-not (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) -or -not (Get-Command Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue)) {
        return [pscustomobject]@{ Available=$false; State='unsupported'; Reason='The supported Windows Delivery Optimization API is unavailable.' }
    }
    if ($null -eq $ServicingActivity) { $ServicingActivity=Get-TaC9CleanupWorkspaceServicingActivity }
    if ($ServicingActivity.Confirmed -and $ServicingActivity.Busy) { return [pscustomobject]@{ Available=$false; State='busy'; Reason=$ServicingActivity.Reason } }
    try {
        $jobs=@(Get-DeliveryOptimizationStatus -ErrorAction Stop)
        foreach ($job in $jobs) {
            if (-not $job.PSObject.Properties['Status'] -or [string]::IsNullOrWhiteSpace([string]$job.Status)) {
                return [pscustomobject]@{ Available=$false; State='unsupported'; Reason='Delivery Optimization download activity could not be confirmed. Its cache was retained.' }
            }
            if ([string]$job.Status -in @('Downloading','Connecting')) { return [pscustomobject]@{ Available=$false; State='busy'; Reason='Delivery Optimization is downloading or connecting. Try this category after the download finishes.' } }
        }
        return [pscustomobject]@{ Available=$true; State='ready'; Reason='Delivery Optimization has no active download or connection. Pinned content will be retained.' }
    } catch { return [pscustomobject]@{ Available=$false; State='unsupported'; Reason=('Delivery Optimization activity could not be read: '+$_.Exception.Message) } }
}

function Invoke-TaC9CleanupWorkspaceDeliveryOptimization {
    $activity=Get-TaC9CleanupWorkspaceDeliveryActivity
    if (-not $activity.Available) { return (New-TaC9CleanupResult 'SKIP' $activity.Reason) }
    try {
        # The supported API excludes pinned files by default. Never stop DoSvc,
        # clear transfer jobs, supply IncludePinnedFiles, or delete raw cache paths.
        Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null
        return (New-TaC9CleanupResult 'OK' 'Delivery Optimization cache cleanup completed through Windows; pinned files were retained. Windows does not report deleted bytes.')
    } catch { return (New-TaC9CleanupResult 'FAIL' ('Delivery Optimization cleanup failed: '+$_.Exception.Message)) }
}

function Test-TaC9CleanupWorkspaceProtected {
    param([string]$Path,[string]$LogRoot,[switch]$RecycledItem,[string]$TargetRoot)
    $protected=@($LogRoot,$PSScriptRoot,(Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'TaC9'))
    if (Test-TaC9CleanupProtectedPath $Path $protected -PreserveTaC9:(-not $RecycledItem)) { return $true }
    # Only callers that validated a Recycle Bin category and $R/$I structure
    # may bypass naming heuristics. Already-recycled setup/backup/session names
    # are not live recovery work; the exact running/log paths above still win.
    if ($RecycledItem) { return $false }
    # Account, drive and library names outside this category's approved target
    # cannot mark its contents as a running installer or a rollback package.
    if ($TargetRoot) {
        $root=[IO.Path]::GetFullPath($TargetRoot).TrimEnd('\')
        if (!$Path.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase)) { return $true }
        $Path=$Path.Substring($root.Length)
    }
    # Temporary directories bearing an installer/session/recovery marker are not
    # a routine-cleanup target, even when their files are old.
    return ($Path -match '(?i)[\\/](?:tac[-_ ]*9[^\\/]*|protectedruntime[^\\/]*|ps2exe[^\\/]*|[^\\/]*(?:rollback|recovery|backup|installer|setup)[^\\/]*)(?:[\\/]|$)')
}

function Get-TaC9CleanupTempProtectedPaths {
    param([string]$Root,[string]$LogRoot)
    $paths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $source=if ($PSScriptRoot -ieq $Root) { $PSCommandPath } else { $PSScriptRoot }
    foreach ($path in @($LogRoot,$source,(Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'TaC9'))) {
        if ($path) { $null=$paths.Add([IO.Path]::GetFullPath($path).TrimEnd('\')) }
    }
    # An installer running from a subfolder may still need its unlocked data
    # files. A single EXE launched directly from Temp protects only that EXE.
    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            $image=$process.Path
            if ($image -and $image.StartsWith($Root+'\',[StringComparison]::OrdinalIgnoreCase)) {
                $parent=[IO.Path]::GetDirectoryName($image)
                $null=$paths.Add($(if ($parent -ieq $Root) { $image } else { $parent }))
            }
        } catch { continue }
    }
    return $paths
}

function Get-TaC9CleanupTempRoot {
    param($Category)
    Initialize-TaC9CleanupFileAccess
    $targets=@($Category.Targets)
    if ($Category.Mode -ne 'Files' -or $Category.Id -notin @('user-temp','windows-temp') -or $targets.Count -ne 1 -or
        $targets[0].Flat -or $targets[0].Filter -ne '*' -or $Category.Age -ne 0 -or
        [IO.Path]::GetFileName($targets[0].Path) -ine 'Temp') { throw 'Unexpected Temp cleanup scope.' }
    $path=Assert-TaC9CleanupPath $targets[0].Path $targets[0].Base
    $state=[TaC9CleanupV1.FileAccess]::Snapshot($path)
    if (-not $state.Directory) { throw 'The selected Temp root is not a directory.' }
    return [pscustomobject]@{ Path=$state.Path; Identity=$state.Identity; Created=$state.Created }
}

function Test-TaC9CleanupWorkspacePathMissing {
    param([string]$Path)
    try { $null=Get-Item -LiteralPath $Path -Force -ErrorAction Stop; return $false }
    catch {
        # A lookup error is not evidence of absence. Keep the paired Recycle Bin
        # metadata unless the filesystem provider explicitly reports not found.
        if ($_.Exception -is [Management.Automation.ItemNotFoundException] -and $_.CategoryInfo.Category -eq [Management.Automation.ErrorCategory]::ObjectNotFound) { return $true }
        throw
    }
}

function Get-TaC9CleanupWorkspaceEntries {
    param($Category,[string]$LogRoot,[int]$Limit=20000,[datetime]$Deadline=[datetime]::MaxValue,[long]$MaxCharacters=12000000)
    Initialize-TaC9CleanupFileAccess
    $files=[Collections.Generic.List[object]]::new(); $dirs=[Collections.Generic.List[object]]::new()
    $notes=[Collections.Generic.List[string]]::new(); $skipped=0; $total=[long]0; $characters=[long]0; $limited=$false
    $cutoff=[datetime]::UtcNow.AddHours(-[int]$Category.Age).ToFileTimeUtc()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $recycleMetadata=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
    $removeEmptyTempFolders=($Category.Mode -eq 'Files' -and $Category.Id -in @('user-temp','windows-temp'))
    foreach ($target in @($Category.Targets)) {
        if ($limited) { break }
        try { $root=Assert-TaC9CleanupPath $target.Path $target.Base } catch { $notes.Add($_.Exception.Message); continue }
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        if ($removeEmptyTempFolders) { $protectedTemp=@(Get-TaC9CleanupTempProtectedPaths $root $LogRoot) }
        $pending=[Collections.Generic.Stack[string]]::new(); $pending.Push($root)
        while ($pending.Count -and -not $limited) {
            if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
            $folder=$pending.Pop()
            $children=$null
            try { $null=Assert-TaC9CleanupPath $folder $target.Base; $children=([IO.DirectoryInfo]::new($folder)).EnumerateFileSystemInfos().GetEnumerator() }
            catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('A folder could not be inspected: '+$_.Exception.Message) }; continue }
            try { while ($true) {
                if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
                try { if (-not $children.MoveNext()) { break }; $child=$children.Current }
                catch { $skipped++; break }
                try {
                    $path=Assert-TaC9CleanupPath $child.FullName $root
                    if ($Category.Mode -eq 'RecycleBin') {
                        $relative=$path.Substring($root.Length+1)
                        if ($relative -notmatch '^\$[RI][^\\]+(?:\\.*)?$' -or ($relative.StartsWith('$I') -and $relative.Contains('\'))) { continue }
                        $first=($relative -split '\\')[0]
                        if (-not (Test-Path -LiteralPath (Join-Path $root ('$I'+$first.Substring(2))) -PathType Leaf)) { $skipped++; continue }
                        # NTFS commonly enumerates all $I records before $R data.
                        # Let payloads use the bounded batch first, otherwise a
                        # metadata-only partial batch can repeat forever.
                        if ($first.StartsWith('$I') -and -not (Test-TaC9CleanupWorkspacePathMissing (Join-Path $root ('$R'+$first.Substring(2))))) { continue }
                    }
                    if ($removeEmptyTempFolders) {
                        if ([TaC9CleanupV1.FileAccess]::IsTempWorkName($child.Name) -or (Test-TaC9CleanupProtectedPath $path $protectedTemp)) { $skipped++; continue }
                    } elseif (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem:($Category.Mode -eq 'RecycleBin') -TargetRoot $root) { $skipped++; continue }
                    $isDirectory=($child -is [IO.DirectoryInfo])
                    if ($isDirectory -and $target.Flat) { continue }
                    if (-not $isDirectory -and $child.Name -notlike $target.Filter) { continue }
                    if ($seen.Contains($path)) { continue }
                    $state=[TaC9CleanupV1.FileAccess]::Snapshot($path)
                    if (-not $isDirectory -and $Category.Age -gt 0 -and ($state.Created -gt $cutoff -or $state.Modified -gt $cutoff)) { $skipped++; continue }
                    $entryCharacters=[long]($path.Length+$root.Length+$target.Base.Length+250)
                    # Bound every retained path, including queued directories
                    # which are traversed but too recent to remove. A separate
                    # visited-folder cap can stop before eligible files even
                    # when the scan still has time and memory available.
                    if ((-not $isDirectory -and $files.Count -ge $Limit) -or $entryCharacters -gt ($MaxCharacters-$characters)) { $limited=$true; break }
                    $null=$seen.Add($path); $characters+=$entryCharacters
                    $entry=[pscustomobject]@{ Path=$path; Root=$root; Base=$target.Base; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$state.Directory }
                    if ($Category.Mode -eq 'RecycleBin' -and $first.StartsWith('$R')) {
                        $metadataPath=Join-Path $root ('$I'+$first.Substring(2))
                        if (-not $recycleMetadata.ContainsKey($metadataPath)) { $recycleMetadata.Add($metadataPath,[pscustomobject]@{ Path=$metadataPath; Root=$root; Base=$target.Base }) }
                    }
                    if ($isDirectory) {
                        # Temp folders are checked for nonrecursive removal
                        # after captured files. Any future age rule must also
                        # restrict directories, without stopping traversal.
                        if (-not $removeEmptyTempFolders -or $Category.Age -eq 0 -or ($state.Created -le $cutoff -and $state.Modified -le $cutoff)) {
                            $dirs.Add($entry)
                        }
                        $pending.Push($path); continue
                    }
                    $files.Add($entry); $total+=$state.Length
                } catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('An inaccessible, linked or changing item was retained.') } }
            } } finally { if ($children -is [IDisposable]) { $children.Dispose() } }
        }
    }
    # Paired metadata uses only capacity left after payload discovery. When a
    # batch fills up, $I stays untouched; after its payload is removed it becomes
    # an orphan record that the next scan can capture normally. This also allows
    # an empty captured $R directory and its metadata to be finalized together.
    foreach ($metadata in $recycleMetadata.Values) {
        if ([datetime]::UtcNow -ge $Deadline) { $limited=$true; break }
        try {
            $path=Assert-TaC9CleanupPath $metadata.Path $metadata.Root
            $null=Assert-TaC9CleanupPath $metadata.Root $metadata.Base
            if ($seen.Contains($path) -or (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem)) { continue }
            $state=[TaC9CleanupV1.FileAccess]::Snapshot($path)
            if ($state.Directory) { continue }
            $entryCharacters=[long]($path.Length+$metadata.Root.Length+$metadata.Base.Length+250)
            if ($files.Count -ge $Limit -or $entryCharacters -gt ($MaxCharacters-$characters)) { $limited=$true; break }
            $null=$seen.Add($path)
            $files.Add([pscustomobject]@{ Path=$path; Root=$metadata.Root; Base=$metadata.Base; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$false })
            $characters+=$entryCharacters
            $total+=$state.Length
        } catch { $skipped++; if ($notes.Count -lt 10) { $notes.Add('Recycle Bin metadata was retained because it could not be safely captured.') } }
    }
    if ($limited) {
        if ($removeEmptyTempFolders) { $notes.Add('Partial Temp preview. Cleanup checks the current contents of the selected folder.') }
        elseif ($files.Count -gt 0) { $notes.Add(('Partial scan: only these {0} scanned files can be cleaned. Scan again afterward for remaining files.' -f $files.Count)) }
        else { $notes.Add('The scan limit was reached before any eligible files were captured. No cleanup is authorized for this category; scan again.') }
    }
    return [pscustomobject]@{ Files=@($files.ToArray()); Directories=@($dirs.ToArray()); Bytes=$total; Skipped=$skipped; Notes=@($notes.ToArray()); Limited=$limited; Characters=$characters }
}

function Write-TaC9CleanupWorkspaceManifest {
    param([string]$Path,$Value)
    $plain=[Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 14 -Compress))
    if ($plain.Length -gt 67108864) { throw 'The cleanup scan exceeds the protected storage limit. Review large folders manually.' }
    $bytes=[Security.Cryptography.ProtectedData]::Protect($plain,[Text.Encoding]::UTF8.GetBytes('TaC9.Cleanup.Scan.v1'),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
}

function Read-TaC9CleanupWorkspaceManifest {
    param([string]$LogRoot,[string]$ScanId,[switch]$Consume)
    if ($ScanId -notmatch '^[a-f0-9]{32}$') { throw 'Scan first: the cleanup scan identifier is invalid.' }
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $path=Assert-TaC9CleanupPath (Join-Path $store ($ScanId+'.scan')) $store
    $stream=$null
    try {
        $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
        if ($stream.Length -gt 134217728) { throw 'The saved cleanup scan is too large. Scan again.' }
        $bytes=New-Object byte[] ([int]$stream.Length)
        $offset=0; while ($offset -lt $bytes.Length) { $n=$stream.Read($bytes,$offset,$bytes.Length-$offset); if ($n -le 0) { throw 'The cleanup scan is incomplete.' }; $offset+=$n }
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,[Text.Encoding]::UTF8.GetBytes('TaC9.Cleanup.Scan.v1'),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $manifest=[Text.Encoding]::UTF8.GetString($plain) | ConvertFrom-Json
        if ($manifest.schema -ne 1 -or $manifest.scanId -cne $ScanId -or $manifest.sid -cne (Get-TaC9CleanupWorkspaceSid)) { throw 'The saved cleanup scan does not match this session.' }
        if ([datetime]::Parse($manifest.expiresUtc).ToUniversalTime() -lt [datetime]::UtcNow) { throw 'This cleanup scan expired. Scan again before cleaning.' }
    } finally { if ($stream) { $stream.Dispose() } }
    if ($Consume) {
        # Atomic rename reserves this scan once. Two workers cannot both consume it.
        $used=Join-Path $store ($ScanId+'.used')
        [IO.File]::Move($path,$used)
        Remove-Item -LiteralPath $used -Force -ErrorAction Stop
    }
    return $manifest
}

function Get-TaC9CleanupSetupHash {
    param([IO.Stream]$Stream)
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $null=$Stream.Seek(0,[IO.SeekOrigin]::Begin); return [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-','') }
    finally { $sha.Dispose(); $null=$Stream.Seek(0,[IO.SeekOrigin]::Begin) }
}

function Close-TaC9CleanupSetupContext {
    param($Context)
    if ($null -eq $Context) { return }
    for ($index=$Context.Handles.Count-1; $index -ge 0; $index--) { try { $Context.Handles[$index].Dispose() } catch {} }
}

function Open-TaC9CleanupSetupProofFile {
    param([string]$Path,[string]$Base,$Handles)
    $path=Assert-TaC9CleanupPath $Path $Base
    $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $Handles.Add($stream)
    # Validate the actual open handle, not a second path lookup after opening.
    $state=[TaC9CleanupV1.FileAccess]::SnapshotHandle($stream.SafeFileHandle,$path)
    if ($state.Directory) { throw 'A completed-update proof must be a regular file.' }
    return $stream
}

function Open-TaC9CleanupSetupContext {
    $context=[pscustomobject]@{ State='empty'; Reason='No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.'; ReceiptHash=''; Candidates=@(); Handles=[Collections.Generic.List[IDisposable]]::new() }
    $keep=$false
    try {
        Initialize-TaC9CleanupFileAccess
        $known=Get-TaC9CleanupKnownFolders
        $receiptPath=Join-Path $known.LocalAppData 'TaC9\Logs\LastUpdateInstall.json'
        if (-not (Test-Path -LiteralPath $receiptPath -PathType Leaf)) { return $context }
        $receiptStream=Open-TaC9CleanupSetupProofFile $receiptPath $known.LocalAppData $context.Handles
        if ($receiptStream.Length -le 0 -or $receiptStream.Length -gt 1048576) { return $context }
        $raw=New-Object byte[] ([int]$receiptStream.Length)
        $offset=0; while ($offset -lt $raw.Length) { $count=$receiptStream.Read($raw,$offset,$raw.Length-$offset); if ($count -le 0) { throw 'Incomplete update receipt.' }; $offset+=$count }
        $receipt=[Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
        if ($receipt.schema -ne 1 -or $receipt.id -notmatch '^[a-f0-9]{32}$' -or $receipt.outcome -cne 'installed' -or $receipt.relaunchStarted -isnot [bool] -or -not $receipt.relaunchStarted -or -not $receipt.finishedUtc) { return $context }
        if (-not $receipt.PSObject.Properties['completedFileDisposal']) { return $context }
        $finished=[datetime]::Parse($receipt.finishedUtc).ToUniversalTime()
        if ($finished -gt [datetime]::UtcNow.AddMinutes(5) -or $finished -lt [datetime]::Parse($receipt.startedUtc).ToUniversalTime()) { return $context }
        $proof=$receipt.completedFileDisposal
        if ($proof.schema -ne 1 -or $proof.installedTargetHash -notmatch '^[a-fA-F0-9]{64}$' -or $proof.originalHash -notmatch '^[a-fA-F0-9]{64}$' -or $proof.packageHash -ine $proof.installedTargetHash -or $proof.previousSiblingHash -ine $proof.originalHash -or $proof.retainedRollbackHash -ine $proof.originalHash) { return $context }
        $target=[IO.Path]::GetFullPath([string]$receipt.target)
        $targetFolder=Split-Path $target -Parent
        $target=Assert-TaC9CleanupPath $target $targetFolder
        if ([IO.Path]::GetExtension($target) -ine '.exe' -or $receipt.target -ine $target) { return $context }
        $package=[IO.Path]::GetFullPath([string]$proof.packagePath)
        $staging=Split-Path $package -Parent
        $allowedStaging=@((Join-Path $known.ProgramData 'TaC9\V2\Update\Staging'),(Join-Path $known.ProgramData 'TaC9\V3\Update\Staging'))
        if ($staging -notin $allowedStaging -or [IO.Path]::GetFileName($package) -notmatch '^TaC9-(\d+\.\d+\.\d+(?:\.\d+)?)-[1-9]\d*-[a-fA-F0-9]{32}\.exe$') { return $context }
        $packageVersion=$Matches[1]
        if ([version]$packageVersion -ne [version]$receipt.targetVersion) { return $context }
        $package=Assert-TaC9CleanupPath $package $staging
        $old=$target+'.tac9-'+$receipt.id+'.old'
        if ($proof.previousSiblingPath -ine $old) { return $context }
        $old=Assert-TaC9CleanupPath $old $targetFolder
        # Upgrades can stage through V2 while the current helper retains recovery
        # under V3. Both exact rollback locations are independently allowlisted;
        # never infer a recovery path from a package directory or accept a wider
        # rollback folder supplied by the receipt.
        $rollback=[IO.Path]::GetFullPath([string]$proof.retainedRollbackPath)
        $allowedRollbacks=@((Join-Path $known.ProgramData 'TaC9\V2\Update\Rollback\TaC9-previous.exe'),(Join-Path $known.ProgramData 'TaC9\V3\Update\Rollback\TaC9-previous.exe'))
        if ($rollback -notin $allowedRollbacks -or $proof.retainedRollbackPath -ine $rollback -or $receipt.recoveryPath -ine $rollback) { return $context }
        $rollback=Assert-TaC9CleanupPath $rollback $known.ProgramData
        $lockPath=Assert-TaC9CleanupPath ($target+'.tac9-update.lock') $targetFolder
        if (-not (Test-Path -LiteralPath $lockPath -PathType Leaf)) { return $context }
        try { $lock=[IO.File]::Open($lockPath,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
        catch { $context.State='busy'; $context.Reason='The Suite updater is using its files, or its lock cannot be acquired. Completed-update leftovers were retained.'; return $context }
        $context.Handles.Add($lock)
        $null=[TaC9CleanupV1.FileAccess]::SnapshotHandle($lock.SafeFileHandle,$lockPath)
        $targetStream=Open-TaC9CleanupSetupProofFile $target $targetFolder $context.Handles
        if ((Get-TaC9CleanupSetupHash $targetStream) -ine $proof.installedTargetHash) { return $context }
        $candidates=[Collections.Generic.List[object]]::new()
        if (Test-Path -LiteralPath $package -PathType Leaf) { $candidates.Add([pscustomobject]@{ Path=$package; Root=$staging; Hash=[string]$proof.packageHash; Role='package' }) }
        # Only the sibling .old file depends on the retained rollback proof. The
        # rollback itself is never returned as a candidate or deleted.
        if ((Test-Path -LiteralPath $old -PathType Leaf) -and (Test-Path -LiteralPath $rollback -PathType Leaf)) {
            $rollbackStream=Open-TaC9CleanupSetupProofFile $rollback $known.ProgramData $context.Handles
            if ((Get-TaC9CleanupSetupHash $rollbackStream) -ieq $proof.originalHash) { $candidates.Add([pscustomobject]@{ Path=$old; Root=$targetFolder; Hash=[string]$proof.originalHash; Role='previous-sibling' }) }
        }
        $context.ReceiptHash=Get-TaC9CleanupSetupHash $receiptStream
        $context.Candidates=@($candidates.ToArray())
        if ($context.Candidates.Count -gt 0) { $context.State='ready'; $context.Reason='' }
        $keep=$true
        return $context
    } catch { return $context }
    finally { if (-not $keep) { Close-TaC9CleanupSetupContext $context } }
}

function Get-TaC9CleanupSetupEntries {
    $context=Open-TaC9CleanupSetupContext
    $files=[Collections.Generic.List[object]]::new(); $total=[long]0; $skipped=0
    try {
        foreach ($candidate in $context.Candidates) {
            $stream=$null
            try {
                $path=Assert-TaC9CleanupPath $candidate.Path $candidate.Root
                $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
                $state=[TaC9CleanupV1.FileAccess]::SnapshotHandle($stream.SafeFileHandle,$path)
                if ($state.Directory -or (Get-TaC9CleanupSetupHash $stream) -ine $candidate.Hash) { $skipped++; continue }
                $files.Add([pscustomobject]@{ Path=$path; Root=$candidate.Root; Base=$candidate.Root; Identity=$state.Identity; Length=$state.Length; Created=$state.Created; Modified=$state.Modified; Directory=$false; Hash=$candidate.Hash; Role=$candidate.Role })
                $total+=$state.Length
            } catch { $skipped++ }
            finally { if ($stream) { $stream.Dispose() } }
        }
        $stateName=if ($files.Count -gt 0) { 'ready' } elseif ($context.State -eq 'busy') { 'busy' } else { 'empty' }
        $reason=if ($files.Count -gt 0) { '' } elseif ($stateName -eq 'busy') { $context.Reason } else { 'No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.' }
        return [pscustomobject]@{ Files=@($files.ToArray()); Directories=@(); Bytes=$total; Skipped=$skipped; Notes=@(); Limited=$false; Characters=0; State=$stateName; Reason=$reason; ReceiptHash=$context.ReceiptHash }
    } finally { Close-TaC9CleanupSetupContext $context }
}

function Add-TaC9CleanupFileIssue {
    param($Result,[Exception]$Exception,[string]$Context,[bool]$DeleteAttempted,[int]$DetailLimit=10)
    # Unwrap PowerShell's method exception. Windows error codes work in every UI language.
    $counter=[TaC9CleanupV1.FileAccess]::IssueKind($Exception)
    if ($counter -eq 'Gone') { $counter='ChangedItems' }
    if (!$DeleteAttempted -and $counter -eq 'FailedFiles') { $counter='ProtectedItems' }
    if (!$Result.PSObject.Properties[$counter]) { $Result | Add-Member -NotePropertyName $counter -NotePropertyValue ([long]0) }
    $Result.$counter++
    if ($counter -ne 'FailedFiles') { $Result.SkippedFiles++ }
    else { $Context='Cleanup failed' }
    $reason=$Exception.GetBaseException()
    if ($reason -is [ComponentModel.Win32Exception]) { $Context+=' (Windows error '+$reason.NativeErrorCode+')' }
    $detail=$Context+': '+$reason.Message
    if ($Result.Details.Count -lt $DetailLimit) { $Result.Details+=$detail }
    elseif ($counter -eq 'FailedFiles' -and $Result.FailedFiles -eq 1) { $Result.Details[$DetailLimit-1]=$detail }
}

function Complete-TaC9CleanupFileReport {
    param($Result)
    $Result.Status=if ($Result.FailedFiles -gt 0) { 'FAIL' } elseif ($Result.SkippedFiles -gt 0) { 'WARN' } elseif ($Result.DeletedFiles -gt 0 -or $Result.DeletedDirectories -gt 0) { 'OK' } else { 'SKIP' }
    $labels=[ordered]@{ LockedFiles='locked'; AccessDeniedItems='access denied'; ProtectedItems='protected'; ChangedItems='changed or gone'; NonemptyDirectories='nonempty folders'; ScanSkipped='skipped during scan'; FailedFiles='failed' }
    $counts=@(foreach ($key in $labels.Keys) {
        if ($Result.PSObject.Properties[$key] -and $Result.$key -gt 0) { '{0} {1}' -f $Result.$key,$labels[$key] }
    })
    if ($counts.Count) { $Result.Message+=' '+($counts -join ', ')+'.' }
}

function Invoke-TaC9CleanupSetupFiles {
    param($Saved)
    $result=New-TaC9CleanupResult
    $context=Open-TaC9CleanupSetupContext
    try {
        if ($context.State -ne 'ready' -or -not $Saved.PSObject.Properties['setupReceiptHash'] -or $context.ReceiptHash -cne $Saved.setupReceiptHash) { return (New-TaC9CleanupResult 'SKIP' 'The completed-update receipt or recovery proof changed, or the updater is active. Setup files were retained; scan again.') }
        foreach ($entry in @($Saved.files)) {
            if (@($context.Candidates | Where-Object { $_.Path -ieq $entry.Path -and $_.Role -ceq $entry.Role -and $_.Hash -ieq $entry.Hash }).Count -ne 1) { return (New-TaC9CleanupResult 'SKIP' 'A completed-update file or its recovery proof changed. Setup files were retained; scan again.') }
        }
        if ($Saved.PSObject.Properties['skipped']) { $result.SkippedFiles=[long]$Saved.skipped }
        $result | Add-Member -NotePropertyName ScanSkipped -NotePropertyValue $result.SkippedFiles
        foreach ($entry in @($Saved.files)) {
            $attempted=$false
            try {
                $candidate=@($context.Candidates | Where-Object { $_.Path -ieq $entry.Path -and $_.Role -ceq $entry.Role -and $_.Hash -ieq $entry.Hash })
                if ($candidate.Count -ne 1) { throw 'The exact completed-update candidate is no longer verified.' }
                $path=Assert-TaC9CleanupPath $candidate[0].Path $candidate[0].Root
                # This is the sole narrow TaC9-protection exception: exact proof-
                # backed package/.old paths, never a directory or arbitrary file.
                $attempted=$true
                [TaC9CleanupV1.FileAccess]::DeleteVerified($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$candidate[0].Hash)
                $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
            } catch { Add-TaC9CleanupFileIssue $result $_.Exception 'A setup file was retained' $attempted 5 }
        }
        $result.Message='{0} verified completed-update leftovers removed, {1} bytes measured. Installed Suite and recovery files were preserved.' -f $result.DeletedFiles,$result.DeletedBytes
        Complete-TaC9CleanupFileReport $result
        return $result
    } finally { Close-TaC9CleanupSetupContext $context }
}

function Get-TaC9CleanupWorkspaceScan {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress)
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-f0-9]{32}\.(scan|used)$' -and $_.LastWriteTimeUtc -lt [datetime]::UtcNow.AddMinutes(-30) })) {
        try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
    }
    $id=[guid]::NewGuid().ToString('N'); $created=[datetime]::UtcNow
    $public=[Collections.Generic.List[object]]::new(); $private=[Collections.Generic.List[object]]::new()
    $catalog=@(Get-TaC9CleanupWorkspaceCatalog); $index=0; $budget=20000; $charBudget=[long]12000000; $total=[long]0; $fileCount=[long]0; $directoryCount=[long]0
    $activity=Get-TaC9CleanupWorkspaceServicingActivity; $deadline=[datetime]::UtcNow.AddSeconds(90)
    foreach ($category in $catalog) {
        $index++
        if ($OnProgress) { & $OnProgress ([int](90*$index/$catalog.Count)) ('Scanning '+$category.Label) 'RUN' $index $catalog.Count | Out-Null }
        $available=$true; $reason=''; $estimate=$true; $availability='ready'
        if ($category.Unavailable) { $available=$false; $availability='protected'; $reason=$category.Unavailable }
        elseif ($category.Mode -eq 'ComponentCleanup' -and ($activity.Busy -or -not $activity.Confirmed)) { $available=$false; $availability=$activity.State; $reason=$activity.Reason }
        elseif ($category.Mode -eq 'DeliveryOptimization') {
            $delivery=Get-TaC9CleanupWorkspaceDeliveryActivity -ServicingActivity $activity
            $available=$delivery.Available; $availability=$delivery.State
            if (-not $available) { $reason=$delivery.Reason }
        }
        if ($category.Mode -in @('DeliveryOptimization','ComponentCleanup')) { $estimate=$false }
        $scan=[pscustomobject]@{ Files=@(); Directories=@(); Bytes=[long]0; Skipped=0; Notes=@(); Limited=$false }
        $actionableDirectories=0; $setupReceiptHash=''; $itemCount=$null; $recycleBinScope=''; $tempScope=''; $tempRoot=$null
        if ($available -and $category.Mode -eq 'Files' -and $category.Id -in @('user-temp','windows-temp')) {
            try {
                $tempRoot=Get-TaC9CleanupTempRoot $category
                if (Test-TaC9CleanupProtectedPath $tempRoot.Path @(Get-TaC9CleanupTempProtectedPaths $tempRoot.Path $LogRoot)) { throw 'The Temp location overlaps protected running work.' }
                $tempScope='current-contents'
            } catch { $available=$false; $availability='unavailable'; $reason='The Temp folder could not be verified: '+$_.Exception.Message }
        }
        if ($category.Mode -eq 'RecycleBinNative') {
            $recycleBinScope='current-user-all-drives'
            try {
                if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
                $state=Get-TaC9CleanupWorkspaceRecycleBinState
                Assert-TaC9CleanupWorkspaceRecycleBinState $state
                $itemCount=[long]$state.ItemCount; $scan.Bytes=[long]$state.Bytes
                $available=($itemCount -gt 0 -or $scan.Bytes -gt 0); $availability=if ($available) { 'ready' } else { 'empty' }
                $reason=if ($available) { 'Windows preview of the entire current-user Recycle Bin. Cleanup also includes items added after this scan.' } else { 'Windows reports the Recycle Bin is empty.' }
            } catch { $available=$false; $availability='unsupported'; $estimate=$false; $reason=$_.Exception.Message }
        }
        if ($category.Mode -eq 'Setup') {
            $scan=Get-TaC9CleanupSetupEntries
            $setupReceiptHash=$scan.ReceiptHash
            $available=($scan.Files.Count -gt 0); $availability=$scan.State; $reason=$scan.Reason
            $budget-=$scan.Files.Count
        }
        if ($available -and $category.Mode -in @('Files','RecycleBin')) {
            if ($budget -gt 0 -and $charBudget -gt 0 -and [datetime]::UtcNow -lt $deadline) { $scan=Get-TaC9CleanupWorkspaceEntries $category $LogRoot $budget $deadline $charBudget; $budget-=$scan.Files.Count; $charBudget-=$scan.Characters }
            else { $available=$false; $availability='limited'; $scan.Limited=$true; $estimate=$false; $reason='Scan limit reached. Clean scanned items and scan again.' }
            if ($category.Mode -eq 'RecycleBin' -or $category.Id -in @('user-temp','windows-temp')) { $actionableDirectories=$scan.Directories.Count }
            if ($scan.Limited) {
                $available=($scan.Files.Count -gt 0 -or $actionableDirectories -gt 0); $availability='limited'; $estimate=$available
                $reason=if ($actionableDirectories -gt 0) { 'Partial scan: only these {0} scanned files and {1} folders can be cleaned. Folders are removed only when empty. Scan again afterward for remaining items.' -f $scan.Files.Count,$actionableDirectories } elseif ($available) { 'Partial scan: only these {0} scanned files can be cleaned. Scan again afterward for remaining files.' -f $scan.Files.Count } else { 'The scan limit was reached before any eligible files were captured. No cleanup is authorized for this category; scan again.' }
            }
            if ($scan.Files.Count -eq 0 -and $actionableDirectories -eq 0) {
                $available=$false
                if (-not $reason) {
                    $availability='empty'
                    $reason=if ($category.Age -gt 0) { 'Nothing eligible to clean. Recent, protected, linked and inaccessible items are retained.' } else { 'Nothing eligible to clean. Protected, linked and inaccessible items are retained; this category has no age limit.' }
                }
            }
            if ($tempScope -and ($scan.Limited -or $scan.Skipped -gt 0)) {
                $available=$true; $estimate=$false
                $availability=if ($scan.Limited) { 'limited' } else { 'ready' }
                $reason=if ($scan.Limited) { 'Partial preview. Cleanup checks the entire selected Temp folder.' } else { 'Cleanup checks which items Windows will allow it to remove.' }
            }
        }
        $paths=@($category.Targets | ForEach-Object { $_.Path } | Select-Object -Unique)
        $public.Add([pscustomobject]@{ id=$category.Id; label=$category.Label; group=$category.Group; description=$category.Description; recommended=[bool]$category.Default; selectedByDefault=($category.Default -and $available); available=$available; availabilityState=$availability; reason=$reason; fileCount=[long]$scan.Files.Count; directoryCount=[long]$actionableDirectories; itemCount=$itemCount; itemCountKnown=($null -ne $itemCount -and -not ($itemCount -eq 0 -and $scan.Bytes -gt 0)); recycleBinScope=$recycleBinScope; tempScope=$tempScope; bytes=[long]$scan.Bytes; paths=$paths; estimateKnown=$estimate; confirmKind=$category.Confirm; skippedFiles=$scan.Skipped; notes=@($scan.Notes); limited=$scan.Limited })
        $private.Add([pscustomobject]@{ id=$category.Id; available=$available; paths=$paths; files=@($scan.Files); directories=@($scan.Directories); skipped=$scan.Skipped; limited=$scan.Limited; setupReceiptHash=$setupReceiptHash; recycleBinScope=$recycleBinScope; tempScope=$tempScope; tempRoot=$tempRoot })
        $total+=$scan.Bytes; $fileCount+=$scan.Files.Count; $directoryCount+=$actionableDirectories
    }
    $manifest=[pscustomobject]@{ schema=1; scanId=$id; sid=(Get-TaC9CleanupWorkspaceSid); createdUtc=$created.ToString('o'); expiresUtc=$created.AddMinutes(30).ToString('o'); categories=@($private.ToArray()) }
    Write-TaC9CleanupWorkspaceManifest (Join-Path $store ($id+'.scan')) $manifest
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter '*.scan' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[a-f0-9]{32}\.scan$' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 4)) {
        try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
    }
    return [pscustomobject]@{ scanId=$id; createdUtc=$manifest.createdUtc; expiresUtc=$manifest.expiresUtc; categories=@($public.ToArray()); totalBytes=$total; totalFiles=$fileCount; totalDirectories=$directoryCount; message='Scan finished. Selected Temp folders are checked again during cleanup, including items created or changed after this preview. Other file categories clean the captured items. The Recycle Bin runs last and includes items added since the preview.' }
}

function Test-TaC9CleanupWorkspaceEntry {
    param($Entry,$Category,[string]$LogRoot)
    $target=@($Category.Targets | Where-Object { $_.Path -ieq $Entry.Root -and $_.Base -ieq $Entry.Base })
    if ($target.Count -ne 1) { throw 'The category location changed since the scan. Scan again.' }
    $path=Assert-TaC9CleanupPath $Entry.Path $target[0].Path
    $null=Assert-TaC9CleanupPath $target[0].Path $target[0].Base
    if ($Category.Mode -eq 'RecycleBin') {
        $relative=$path.Substring($Entry.Root.Length+1)
        if ($relative -notmatch '^\$[RI][^\\]+(?:\\.*)?$' -or ($relative.StartsWith('$I') -and $relative.Contains('\'))) { throw 'This is not a captured Recycle Bin item.' }
    }
    if (Test-TaC9CleanupWorkspaceProtected $path $LogRoot -RecycledItem:($Category.Mode -eq 'RecycleBin') -TargetRoot $target[0].Path) { throw 'This file is protected.' }
    if (-not $Entry.Directory -and [IO.Path]::GetFileName($path) -notlike $target[0].Filter) { throw 'This file no longer matches the cleanup category.' }
    if ($target[0].Flat -and (Split-Path $path -Parent) -ine $target[0].Path) { throw 'Nested files are excluded from this category.' }
    if ($Category.Age -gt 0 -and (-not $Entry.Directory -or $Category.Id -in @('user-temp','windows-temp'))) {
        $cutoff=[datetime]::UtcNow.AddHours(-[int]$Category.Age).ToFileTimeUtc()
        if ([long]$Entry.Created -gt $cutoff -or [long]$Entry.Modified -gt $cutoff) { throw 'This item is too recent for cleanup.' }
    }
    return $path
}

function Invoke-TaC9CleanupWorkspaceTemp {
    param($Saved,$Category,[string]$LogRoot)
    $root=Get-TaC9CleanupTempRoot $Category
    if (-not $Saved.PSObject.Properties['tempRoot'] -or $null -eq $Saved.tempRoot -or $Saved.tempRoot.Path -ine $root.Path -or
        $Saved.tempRoot.Identity -cne $root.Identity -or [long]$Saved.tempRoot.Created -ne $root.Created -or
        @($Saved.paths).Count -ne 1 -or $Saved.paths[0] -ine $Category.Targets[0].Path) { throw 'The selected Temp location changed since the preview. Scan again.' }
    $protected=@(Get-TaC9CleanupTempProtectedPaths $root.Path $LogRoot)
    if (Test-TaC9CleanupProtectedPath $root.Path $protected) { throw 'The selected Temp location overlaps protected running work.' }
    $clean=[TaC9CleanupV1.FileAccess]::CleanTemp($root.Path,$root.Identity,$root.Created,[string[]]$protected)
    return (ConvertTo-TaC9CleanupTempReport $clean)
}

function ConvertTo-TaC9CleanupTempReport {
    param($Clean)
    $result=New-TaC9CleanupResult
    foreach ($name in @('DeletedFiles','DeletedDirectories','DeletedBytes','LockedFiles','FailedFiles')) { $result.$name=$clean.$name }
    foreach ($name in @('AccessDeniedItems','ProtectedItems','LinkedItems','NonemptyDirectories','ChangedItems')) { $result | Add-Member -NotePropertyName $name -NotePropertyValue $clean.$name }
    $result.SkippedFiles=$clean.LockedFiles+$clean.AccessDeniedItems+$clean.ProtectedItems+$clean.LinkedItems+$clean.NonemptyDirectories+$clean.ChangedItems
    $result.Details=@($clean.Details.ToArray())
    $result.Status=if ($result.FailedFiles -gt 0) { 'FAIL' } elseif ($result.SkippedFiles -gt 0) { 'WARN' } else { 'OK' }
    $result.Message='{0} files and {1} empty folders accepted for deletion ({2} bytes measured). Windows finishes deleting shared files when their last open handle closes.' -f $clean.DeletedFiles,$clean.DeletedDirectories,$clean.DeletedBytes
    if ($result.SkippedFiles -gt 0) {
        $result.Message+=' Retained {0} locked, {1} access denied, {2} protected, {3} links, {4} nonempty folders, {5} changed.' -f $clean.LockedFiles,$clean.AccessDeniedItems,$clean.ProtectedItems,$clean.LinkedItems,$clean.NonemptyDirectories,$clean.ChangedItems
    }
    if ($result.FailedFiles -gt 0) { $result.Message+=' '+$result.FailedFiles+' failed. Review the cleanup report.' }
    return $result
}

function Invoke-TaC9CleanupWorkspaceFiles {
    param($Saved,$Category,[string]$LogRoot)
    if ($Saved.PSObject.Properties['tempScope'] -and $Saved.tempScope) {
        if ($Saved.tempScope -cne 'current-contents') { throw 'Unrecognized Temp cleanup scope. Scan again.' }
        return (Invoke-TaC9CleanupWorkspaceTemp $Saved $Category $LogRoot)
    }
    Initialize-TaC9CleanupFileAccess
    $result=New-TaC9CleanupResult; $result.SkippedFiles=[long]$Saved.skipped
    $result | Add-Member -NotePropertyName ScanSkipped -NotePropertyValue $result.SkippedFiles
    $metadata=[Collections.Generic.List[object]]::new()
    foreach ($entry in @($Saved.files)) {
        if ($Category.Mode -eq 'RecycleBin' -and (Split-Path $entry.Path -Parent) -ieq $entry.Root -and [IO.Path]::GetFileName($entry.Path).StartsWith('$I')) { $metadata.Add($entry); continue }
        $attempted=$false
        try {
            $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
            $attempted=$true
            [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$false)
            $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
        } catch { Add-TaC9CleanupFileIssue $result $_.Exception 'Retained a file' $attempted }
    }
    # Browser/shader cache directories stay in place. Captured temp directories and
    # Recycle Bin payload directories may be removed only when empty. The root
    # is never captured; new or uncaptured children prevent directory deletion.
    if ($Category.Mode -eq 'RecycleBin' -or ($Category.Mode -eq 'Files' -and $Category.Id -in @('user-temp','windows-temp'))) {
        foreach ($entry in @($Saved.directories | Sort-Object { $_.Path.Length } -Descending)) {
            $attempted=$false
            try {
                $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
                $attempted=$true
                [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$true)
                $result.DeletedDirectories++
            } catch { Add-TaC9CleanupFileIssue $result $_.Exception 'Retained a nonempty, changed, inaccessible or locked folder' $attempted }
        }
    }
    if ($Category.Mode -eq 'RecycleBin') {
        foreach ($entry in $metadata) {
            $attempted=$false
            try {
                $payload=Join-Path $entry.Root ('$R'+[IO.Path]::GetFileName($entry.Path).Substring(2))
                $null=Assert-TaC9CleanupPath $payload $entry.Root
                if (-not (Test-TaC9CleanupWorkspacePathMissing $payload)) {
                    $result.SkippedFiles++
                    if (!$result.PSObject.Properties['ProtectedItems']) { $result | Add-Member -NotePropertyName ProtectedItems -NotePropertyValue ([long]0) }
                    $result.ProtectedItems++
                    if ($result.Details.Count -lt 10) { $result.Details+='Retained Recycle Bin metadata because its corresponding content remains.' }
                    continue
                }
                $path=Test-TaC9CleanupWorkspaceEntry $entry $Category $LogRoot
                $attempted=$true
                [TaC9CleanupV1.FileAccess]::Delete($path,$entry.Identity,[long]$entry.Created,[long]$entry.Modified,[long]$entry.Length,$false)
                $result.DeletedFiles++; $result.DeletedBytes+=[long]$entry.Length
            } catch { Add-TaC9CleanupFileIssue $result $_.Exception 'Retained Recycle Bin metadata because content absence or metadata deletion could not be verified' $attempted }
        }
    }
    $result.Message='{0} files and {1} empty folders removed, {2} bytes measured.' -f $result.DeletedFiles,$result.DeletedDirectories,$result.DeletedBytes
    Complete-TaC9CleanupFileReport $result
    if ($Saved.PSObject.Properties['limited'] -and [bool]$Saved.limited) {
        if ($result.Status -ne 'FAIL') { $result.Status='WARN' }
        $result.Message+=' This was a partial scan; only the captured items were considered. Scan again for remaining items.'
    }
    return $result
}

function Invoke-TaC9CleanupWorkspaceComponents {
    param([string]$LogRoot,[scriptblock]$OnHeartbeat)
    $activity=Get-TaC9CleanupWorkspaceServicingActivity
    if ($activity.Busy -or -not $activity.Confirmed) { return (New-TaC9CleanupResult 'SKIP' $activity.Reason) }
    $known=Get-TaC9CleanupKnownFolders
    $exe=Assert-TaC9CleanupPath (Join-Path $known.System 'dism.exe') $known.System
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $log=Assert-TaC9CleanupPath (Join-Path $store ('component-cleanup-'+[guid]::NewGuid().ToString('N')+'.log')) $store
    $placeholder=[IO.File]::Open($log,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None); $placeholder.Dispose()
    $arguments='/Online /Cleanup-Image /StartComponentCleanup /NoRestart /LogPath:"'+$log+'"'
    $process=Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru -ErrorAction Stop
    try {
        while (-not $process.WaitForExit(5000)) { if ($OnHeartbeat) { & $OnHeartbeat 'Windows component cleanup is still running. Servicing is allowed to finish safely.' | Out-Null } }
        if ($process.ExitCode -in @(0,3010)) {
            try { $null=Assert-TaC9CleanupPath $log $store; Remove-Item -LiteralPath $log -Force -ErrorAction Stop } catch {}
            return (New-TaC9CleanupResult 'OK' ('Windows component cleanup completed'+$(if ($process.ExitCode -eq 3010) { '; restart Windows when convenient.' } else { '.' })+' Windows does not report per-file recovered bytes.'))
        }
        return (New-TaC9CleanupResult 'FAIL' ('Windows component cleanup exited with code '+$process.ExitCode+'. See '+$log))
    } finally {
        $process.Dispose()
        foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter 'component-cleanup-*.log' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^component-cleanup-[a-f0-9]{32}\.log$' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 10)) {
            try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {}
        }
    }
}

function Invoke-TaC9CleanupWorkspaceCore {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string[]]$SelectedIds,[bool]$ConfirmRecycleBin=$false,[bool]$ConfirmShaderReset=$false,[bool]$ConfirmDeepCleanup=$false,[Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress,[object[]]$DeferredCategories=@())
    $manifest=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId
    $catalog=@(Get-TaC9CleanupWorkspaceCatalog)
    $ids=@($SelectedIds | Select-Object -Unique)
    if ($ids.Count -eq 0 -or $ids.Count -ne $SelectedIds.Count) { throw 'Select one or more distinct cleanup categories.' }
    foreach ($id in $ids) {
        $category=@($catalog | Where-Object Id -CEQ $id); $saved=@($manifest.categories | Where-Object id -CEQ $id)
        if ($category.Count -ne 1 -or $saved.Count -ne 1 -or -not $saved[0].available) { throw ('Category is unavailable or was not part of this scan: '+$id) }
        if (($category[0].Confirm -eq 'recycle' -and -not $ConfirmRecycleBin) -or ($category[0].Confirm -eq 'shader' -and -not $ConfirmShaderReset) -or ($category[0].Confirm -eq 'deep' -and -not $ConfirmDeepCleanup)) { throw ('Confirm the selected '+$category[0].Label+' cleanup first.') }
        if ($category[0].Mode -eq 'RecycleBinNative') {
            if (Test-TaC9CleanupSystemAccount) { throw 'Recycle Bin cleanup requires an interactive user account.' }
            if (-not $saved[0].PSObject.Properties['recycleBinScope'] -or $saved[0].recycleBinScope -cne 'current-user-all-drives') { throw 'This scan did not authorize emptying the entire current-user Recycle Bin. Scan again and confirm the whole-bin cleanup.' }
        }
    }
    # Run the whole-bin action after every other selected category, regardless
    # of caller order, while preserving the order of all other actions.
    $ids=@($ids | Where-Object { $_ -cne 'recycle-bin' })+@($ids | Where-Object { $_ -ceq 'recycle-bin' })
    $null=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId -Consume
    $results=[Collections.Generic.List[object]]::new(); $step=0
    foreach ($id in $ids) {
        $category=@($catalog | Where-Object Id -CEQ $id)[0]; $saved=@($manifest.categories | Where-Object id -CEQ $id)[0]; $step++
        $percent=[int](100*($step-1)/$ids.Count)
        if ($OnProgress) { & $OnProgress $percent ('Cleaning '+$category.Label) 'RUN' $step $ids.Count | Out-Null }
        try {
                switch ($category.Mode) {
                    'Files' { $result=Invoke-TaC9CleanupWorkspaceFiles $saved $category $LogRoot }
                    'RecycleBin' { $result=Invoke-TaC9CleanupWorkspaceFiles $saved $category $LogRoot }
                    'RecycleBinNative' { $result=Invoke-TaC9CleanupWorkspaceWholeRecycleBin $saved }
                    'Setup' { $result=Invoke-TaC9CleanupSetupFiles $saved }
                    'DeliveryOptimization' { $result=Invoke-TaC9CleanupWorkspaceDeliveryOptimization }
                    'ComponentCleanup' {
                        $heartbeat={ param($message) if ($OnProgress) { & $OnProgress $percent $message 'RUN' $step $ids.Count | Out-Null } }.GetNewClosure()
                        $result=Invoke-TaC9CleanupWorkspaceComponents $LogRoot $heartbeat
                    }
                    default { throw 'Unsupported cleanup category.' }
                }
        } catch {
            # An item can become inaccessible between scanning and opening the
            # category. Preserve this as a skip only for ordinary file locks or ACLs.
            if ($category.Mode -in @('Files','Setup') -and ('TaC9CleanupV1.FileAccess' -as [type]) -and
                [TaC9CleanupV1.FileAccess]::IssueKind($_.Exception) -in @('LockedFiles','AccessDeniedItems')) {
                $result=New-TaC9CleanupResult 'WARN' 'Windows retained this location.'
                Add-TaC9CleanupFileIssue $result $_.Exception 'Cannot access this location' $false
                Complete-TaC9CleanupFileReport $result
            } else { $result=New-TaC9CleanupResult 'FAIL' $_.Exception.Message }
        }
        if ($result.Status -eq 'FAIL' -and $result.FailedFiles -eq 0) { $result.FailedFiles=1 }
        $row=[pscustomobject]@{ Id=$id; Label=$category.Label; Status=$result.Status; Message=$result.Message; DeletedFiles=$result.DeletedFiles; DeletedDirectories=$result.DeletedDirectories; DeletedBytes=$result.DeletedBytes; SkippedFiles=$result.SkippedFiles; FailedFiles=$result.FailedFiles; BytesMeasured=($category.Mode -in @('Files','RecycleBin','Setup')); Details=@($result.Details) }
        foreach ($name in @('RecycleBinScope','BeforeItemCount','RemainingItemCount','RemainingBytes','EmptyHResult','VerificationHResult','LockedFiles','AccessDeniedItems','ProtectedItems','LinkedItems','NonemptyDirectories','ChangedItems','ScanSkipped')) { if ($result.PSObject.Properties[$name]) { $row | Add-Member -NotePropertyName $name -NotePropertyValue $result.$name } }
        $results.Add($row)
        if ($OnProgress) { & $OnProgress ([int](100*$step/$ids.Count)) ($category.Label+': '+$row.Message) $row.Status $step $ids.Count | Out-Null }
    }
    $failed=@($results.ToArray() | Where-Object Status -eq 'FAIL').Count -gt 0
    $notes=$DeferredCategories.Count -gt 0 -or @($results.ToArray() | Where-Object Status -in @('WARN','SKIP')).Count -gt 0
    $totals=@{ DeletedFiles=[long]0; DeletedDirectories=[long]0; DeletedBytes=[long]0; SkippedFiles=[long]0; FailedFiles=[long]0; LockedFiles=[long]0; AccessDeniedItems=[long]0; ProtectedItems=[long]0; LinkedItems=[long]0; NonemptyDirectories=[long]0; ChangedItems=[long]0; ScanSkipped=[long]0 }
    foreach ($row in $results) { foreach ($key in @($totals.Keys)) { if ($row.PSObject.Properties[$key]) { $totals[$key]+=[long]$row.$key } } }
    $message=if ($failed) { 'Cleanup failed for '+(@($results | Where-Object Status -eq 'FAIL' | ForEach-Object { $_.Label }) -join ', ')+'. Review the category results.' } elseif ($notes) { 'Cleanup finished with notes. Review the category results for skipped items or partial scans.' } else { 'Selected cleanup completed.' }
    if ($DeferredCategories.Count) { $message+=' Recommended categories skipped during the scan: '+($DeferredCategories.Label -join ', ')+'.' }
    $store=Get-TaC9CleanupWorkspaceStore $LogRoot
    $report=Join-Path $store ('cleanup-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+$ScanId+'.json')
    $resultObject=[pscustomobject]@{ Success=(-not $failed); Warning=$notes; Message=$message; ExitCode=$(if ($failed) { 1 } else { 0 }); Results=@($results.ToArray()); DeletedFiles=$totals.DeletedFiles; DeletedDirectories=$totals.DeletedDirectories; DeletedBytes=$totals.DeletedBytes; SkippedFiles=$totals.SkippedFiles; FailedFiles=$totals.FailedFiles; ReportPath=$report; CompletedUtc=[datetime]::UtcNow.ToString('o') }
    foreach ($key in $totals.Keys) { if (!$resultObject.PSObject.Properties[$key]) { $resultObject | Add-Member -NotePropertyName $key -NotePropertyValue $totals[$key] } }
    if ($DeferredCategories.Count) {
        $resultObject | Add-Member -NotePropertyName DeferredCategories -NotePropertyValue $DeferredCategories
        foreach ($entry in $DeferredCategories) { $resultObject.SkippedFiles+=[long]$entry.SkippedFiles; $resultObject.ScanSkipped+=[long]$entry.SkippedFiles }
    }
    $null=Assert-TaC9CleanupPath $report $store
    $reportBytes=[Text.Encoding]::UTF8.GetBytes(($resultObject | ConvertTo-Json -Depth 8))
    $reportStream=[IO.File]::Open($report,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $reportStream.Write($reportBytes,0,$reportBytes.Length) } finally { $reportStream.Dispose() }
    # Reports contain bounded summaries, not the full per-file scan. Retain the
    # twenty newest reports; failed native servicing has its own Windows log.
    foreach ($old in @(Get-ChildItem -LiteralPath $store -File -Filter 'cleanup-*.json' | Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 20)) {
        if ($old.Name -match '^cleanup-\d{8}-\d{6}-[a-f0-9]{32}\.json$') { try { $null=Assert-TaC9CleanupPath $old.FullName $store; Remove-Item -LiteralPath $old.FullName -Force -ErrorAction Stop } catch {} }
    }
    return $resultObject
}

function Invoke-TaC9CleanupWorkspace {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string[]]$SelectedIds,[bool]$ConfirmRecycleBin=$false,[bool]$ConfirmShaderReset=$false,[bool]$ConfirmDeepCleanup=$false,[Parameter(Mandatory=$true)][string]$LogRoot,[scriptblock]$OnProgress,[object[]]$DeferredCategories=@())
    $mutex=$null; $held=$false
    try {
        # The gate is machine-wide because DISM/Delivery Optimization affect the
        # machine even when two signed-in users have independent scan manifests.
        $mutex=[Threading.Mutex]::new($false,'Global\TaC9.Cleanup.Workspace.v1')
        try { $held=$mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if (-not $held) { throw 'Another cleanup is still running. Let it finish before cleaning another selection.' }
        return (Invoke-TaC9CleanupWorkspaceCore @PSBoundParameters)
    } finally {
        if ($mutex) { if ($held) { try { $mutex.ReleaseMutex() } catch {} }; $mutex.Dispose() }
    }
}

function Invoke-TaC9PersonalRecommendedCleanup {
    param([string]$LogRoot,[scriptblock]$OnProgress,[bool]$XboxCompatible=$false)
    $scan=Get-TaC9CleanupWorkspaceScan -LogRoot $LogRoot
    if ($scan.scanId -notmatch '^[a-f0-9]{32}$' -or -not @($scan.categories).Count) { throw 'The recommended cleanup scan did not return a verified inventory.' }
    # Mixed-owner caches, Temp and the Recycle Bin can hold Xbox downloads or files.
    # A Windows whole-cache clear cannot exempt an individual game or its files.
    $categories=@($scan.categories)
    if ($XboxCompatible) {
        $categories=@($categories | Where-Object id -in @('brave-cache','chrome-cache','edge-cache','firefox-cache','tac9-setup'))
    }
    $selected=@($categories | Where-Object {
        $_.available -is [bool] -and $_.available -and $_.selectedByDefault -is [bool] -and $_.selectedByDefault -and
        (-not $_.confirmKind -or ($_.id -ceq 'recycle-bin' -and $_.confirmKind -ceq 'recycle'))
    } | ForEach-Object { [string]$_.id })
    # An unavailable category falls out of the UI selection. Distinguish zero
    # eligible files from a partial/blocked scan, including with no work to run.
    $deferred=@(foreach ($row in $categories) {
        if (!$row.recommended -or $row.available) { continue }
        if ($row.availabilityState -in @('limited','busy','unsupported','unavailable') -or [long]$row.skippedFiles -gt 0 -or @($row.notes | Where-Object { $_ }).Count -gt 0) {
            [pscustomobject]@{ Id=$row.id; Label=$row.label; Reason=$row.reason; SkippedFiles=[long]$row.skippedFiles }
        }
    })
    if (-not $selected.Count) {
        $message=if ($XboxCompatible) { 'Recommended Cleanup: no eligible browser cache or Suite setup files. Shared caches and the Recycle Bin were preserved for Xbox.' } else { 'Recommended Cleanup: no eligible recommended items in this scan.' }
        if ($deferred.Count) { $message+=' Recommended categories skipped during the scan: '+($deferred.Label -join ', ')+'.' }
        $skipped=($deferred | Measure-Object -Property SkippedFiles -Sum).Sum
        return [pscustomobject]@{ Success=$true; ExitCode=0; Warning=($deferred.Count -gt 0); Message=$message; DeletedBytes=[long]0; DeletedFiles=[long]0; SkippedFiles=[long]$skipped; DeferredCategories=$deferred; Results=@() }
    }
    # The native engine validates and atomically consumes this scan; it empties
    # the current user's entire Recycle Bin last, including newly recycled items.
    $result=Invoke-TaC9CleanupWorkspace -ScanId $scan.scanId -SelectedIds $selected -ConfirmRecycleBin ($selected -ccontains 'recycle-bin') -LogRoot $LogRoot -OnProgress $OnProgress -DeferredCategories $deferred
    $result.Message=('Recommended Cleanup: {0:N0} bytes removed where measured. {1}' -f $result.DeletedBytes,$result.Message)
    if ($XboxCompatible) { $result.Message+=' Shared caches and the Recycle Bin were preserved for Xbox.' }
    return $result
}

function Open-TaC9CleanupWorkspaceFolder {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$ScanId,[Parameter(Mandatory=$true)][string]$CategoryId,[Parameter(Mandatory=$true)][string]$LogRoot)
    $manifest=Read-TaC9CleanupWorkspaceManifest $LogRoot $ScanId
    $saved=@($manifest.categories | Where-Object id -CEQ $CategoryId)
    $category=@(Get-TaC9CleanupWorkspaceCatalog | Where-Object Id -CEQ $CategoryId)
    if ($saved.Count -ne 1 -or $category.Count -ne 1) { throw 'Scan this category before opening its folder.' }
    $paths=[Collections.Generic.List[string]]::new()
    foreach ($target in $category[0].Targets) {
        if ($target.Path -in @($saved[0].paths) -and (Test-Path -LiteralPath $target.Path -PathType Container)) {
            $path=Assert-TaC9CleanupPath $target.Path $target.Base
            if ($path.Contains('"')) { throw 'The folder name is not supported.' }
            $paths.Add($path)
        }
    }
    if ($paths.Count -eq 0) { throw 'This category has no available filesystem folder to open.' }
    # Opening a folder is a direct user action. One visible Explorer window avoids
    # flooding the desktop for browsers with many profiles; all paths stay in UI.
    $known=Get-TaC9CleanupKnownFolders
    $explorer=Assert-TaC9CleanupPath (Join-Path $known.Windows 'explorer.exe') $known.Windows
    Start-Process -FilePath $explorer -ArgumentList ('"'+$paths[0]+'"') -ErrorAction Stop | Out-Null
    return [pscustomobject]@{ Success=$true; Message=('Opened '+$paths[0]); paths=@($paths.ToArray()) }
}
