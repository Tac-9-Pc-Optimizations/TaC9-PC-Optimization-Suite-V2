using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32;

namespace TaC9.Gpu
{
    // One installation's display choices live in memory only. They are not a
    // recovery checkpoint or a capture of unrelated NVIDIA settings.
    public static class InstallDisplayModes
    {
        public sealed class Mode
        {
            public uint Width, Height, Bits, Orientation, DisplayFlags, Frequency;
            public int PositionX,PositionY;
            public byte[] NativeBytes;
        }
        public sealed class Target
        {
            public string MonitorPath, EdidHash;
            public byte[] Edid;
            public uint DisplayId, PreferredWidth, PreferredHeight, SignalWidth, SignalHeight;
            public uint RefreshNumerator, RefreshDenominator, HTotal, VTotal;
            public ulong PixelRate;
        }
        public sealed class Source
        {
            public string DeviceName;
            public bool Primary;
            public bool IsNvidia=true;
            public Mode Mode;
            public Target[] Targets;
        }
        public sealed class SavedSource
        {
            public Source Source;
            public bool Protected;
            public bool IsCustom;
            public byte[] CustomTiming;
            // This snapshot belongs to one install. Never repeat a custom save in
            // its second verification pass if registration was not confirmed.
            internal bool CustomCommitAttempted, CustomCommitSucceeded, PositionRecoveryFailed;
        }
        public sealed class Snapshot
        {
            public SavedSource[] Sources = new SavedSource[0];
            public string[] Warnings = new string[0];
        }
        public sealed class SourceOutcome
        {
            public string DeviceName;
            public Target[] Targets;
            public int Width, Height;
            public uint RefreshNumerator, RefreshDenominator;
            public double Hz;
            public bool Restored;
            public bool IsCustom;
            public bool CustomDefinitionVerified, ModeListed;
        }
        public sealed class Outcome
        {
            public string[] Warnings = new string[0], Applied = new string[0], ProtectedSources = new string[0], CustomSources = new string[0];
            public SourceOutcome[] Sources = new SourceOutcome[0];
        }
        public interface IBackend : IDisposable
        {
            Source[] ReadSources();
            byte[][] EnumerateCustomModes(uint displayId);
            bool IsModeListed(string sourceName, Mode mode);
            void WaitForModeChange();
            int TestMode(string sourceName, Mode mode);
            int SetMode(string sourceName, Mode mode);
            int TryCustomMode(uint displayId, byte[] custom);
            int SaveCustomMode(uint displayId);
            int RevertCustomMode(uint displayId);
            int RestorePositions(string[] sourceNames,int[] x,int[] y);
        }
        public static Func<IBackend> BackendFactory = delegate { return new NativeBackend(); };

        static double Rate(Target target)
        {
            return target != null && target.RefreshDenominator != 0
                ? (double)target.RefreshNumerator / target.RefreshDenominator : 0;
        }
        static bool ValidSource(Source source)
        {
            return source != null && !String.IsNullOrEmpty(source.DeviceName) && source.Mode != null
                && source.Mode.Width > 0 && source.Mode.Height > 0 && source.Mode.Width <= 32768
                && source.Mode.Height <= 32768 && source.Mode.Orientation <= 3
                && source.Targets != null && source.Targets.Length > 0;
        }
        static Mode Copy(Mode value)
        {
            return new Mode { Width=value.Width, Height=value.Height, Bits=value.Bits, Orientation=value.Orientation,
                PositionX=value.PositionX,PositionY=value.PositionY,
                DisplayFlags=value.DisplayFlags, Frequency=value.Frequency,
                NativeBytes=value.NativeBytes == null ? null : (byte[])value.NativeBytes.Clone() };
        }
        static Target Copy(Target value)
        {
            return new Target { MonitorPath=value.MonitorPath, EdidHash=value.EdidHash, Edid=value.Edid==null?null:(byte[])value.Edid.Clone(), DisplayId=value.DisplayId,
                PreferredWidth=value.PreferredWidth, PreferredHeight=value.PreferredHeight,
                SignalWidth=value.SignalWidth, SignalHeight=value.SignalHeight,
                RefreshNumerator=value.RefreshNumerator, RefreshDenominator=value.RefreshDenominator,
                HTotal=value.HTotal, VTotal=value.VTotal, PixelRate=value.PixelRate };
        }
        static Source Copy(Source value)
        {
            Target[] targets = new Target[value.Targets.Length];
            for (int i=0;i<targets.Length;i++) targets[i]=Copy(value.Targets[i]);
            return new Source { DeviceName=value.DeviceName, Primary=value.Primary, IsNvidia=value.IsNvidia, Mode=Copy(value.Mode), Targets=targets };
        }
        static bool IsNative(Source source)
        {
            foreach (Target target in source.Targets)
            {
                uint width=target.PreferredWidth, height=target.PreferredHeight;
                if (source.Mode.Orientation == 1 || source.Mode.Orientation == 3) { uint swap=width; width=height; height=swap; }
                if (width == 0 || height == 0 || width != source.Mode.Width || height != source.Mode.Height) return false;
            }
            return true;
        }
        static bool HasKnownCustomSize(Source source)
        {
            foreach(Target target in source.Targets)
            {
                uint width=target.PreferredWidth,height=target.PreferredHeight;
                if(source.Mode.Orientation==1 || source.Mode.Orientation==3){uint swap=width;width=height;height=swap;}
                if(width!=0 && height!=0 && (width!=source.Mode.Width || height!=source.Mode.Height)) return true;
            }
            return false;
        }
        static bool MatchesCustom(byte[] bytes, Source source)
        {
            if (bytes == null || bytes.Length != 144 || BitConverter.ToUInt32(bytes,0) != 0x00010090) return false;
            if (BitConverter.ToUInt32(bytes,4) != source.Mode.Width || BitConverter.ToUInt32(bytes,8) != source.Mode.Height) return false;
            uint depth=BitConverter.ToUInt32(bytes,12);
            if (depth != 0 && depth != source.Mode.Bits) return false;
            Target target=source.Targets[0];
            uint width=BitConverter.ToUInt16(bytes,44), height=BitConverter.ToUInt16(bytes,56);
            uint htotal=BitConverter.ToUInt16(bytes,52), vtotal=BitConverter.ToUInt16(bytes,64);
            if (width == 0 || height == 0 || htotal < width || vtotal < height) return false;
            if (target.SignalWidth != 0 && target.SignalWidth != width) return false;
            if (target.SignalHeight != 0 && target.SignalHeight != height) return false;
            if (target.HTotal != 0 && target.HTotal != htotal) return false;
            if (target.VTotal != 0 && target.VTotal != vtotal) return false;
            ulong pixel=(ulong)BitConverter.ToUInt32(bytes,72)*10000UL;
            if (target.PixelRate != 0 && (pixel == 0 || Math.Abs((double)target.PixelRate-pixel) > 10000)) return false;
            double expected=Rate(target);
            if (expected <= 0) return false; // An integer DEVMODE Hz cannot identify a fractional custom timing.
            double actual=BitConverter.ToUInt32(bytes,84)/1000.0;
            if (actual <= 0) actual=BitConverter.ToUInt16(bytes,80);
            return Math.Abs(expected-actual) <= 0.002;
        }
        public static Snapshot Capture()
        {
            List<SavedSource> saved=new List<SavedSource>();
            List<string> warnings=new List<string>();
            try
            {
                using (IBackend backend=BackendFactory())
                {
                    Source[] sources=backend.ReadSources() ?? new Source[0];
                    foreach (Source source in sources)
                    {
                        if(source!=null && !source.IsNvidia)continue;
                        if (!ValidSource(source)) { warnings.Add("A display mode could not be read before cleanup."); continue; }
                        try
                        {
                            foreach (Target target in source.Targets)
                                if (target == null || (String.IsNullOrEmpty(target.MonitorPath) && String.IsNullOrEmpty(target.EdidHash)))
                                    throw new InvalidOperationException("The physical monitor identity was unavailable.");
                            SavedSource item=new SavedSource { Source=Copy(source), Protected=!IsNative(source),IsCustom=HasKnownCustomSize(source) };
                            List<byte[]> customMatches=new List<byte[]>();
                            bool customRead=true;
                            try
                            {
                                foreach(Target target in source.Targets)
                                {
                                    if(target.DisplayId==0){customRead=false;continue;}
                                    Source oneTarget=new Source {DeviceName=source.DeviceName,Mode=source.Mode,Targets=new Target[]{target}};
                                    foreach(byte[] custom in backend.EnumerateCustomModes(target.DisplayId) ?? new byte[0][])
                                        if(MatchesCustom(custom,oneTarget)) customMatches.Add((byte[])custom.Clone());
                                }
                            }
                            catch (Exception ex) { customRead=false; warnings.Add(source.DeviceName+": custom timing lookup was unavailable: "+ex.Message); }
                            if (!customRead) item.Protected=true;
                            if (customMatches.Count > 0) {item.Protected=true;item.IsCustom=true;}
                            if (customMatches.Count == 1 && source.Targets.Length == 1) item.CustomTiming=customMatches[0];
                            else if (customMatches.Count > 1) warnings.Add(source.DeviceName+": several custom timings matched; none will be recreated by guessing.");
                            else if (customMatches.Count == 1) warnings.Add(source.DeviceName+": its cloned custom timing will only be restored if the new driver already lists it.");
                            saved.Add(item);
                        }
                        catch (Exception ex) { warnings.Add(source.DeviceName+": display choice could not be recorded: "+ex.Message); }
                    }
                    if (sources.Length == 0) warnings.Add("No connected NVIDIA display choices were available before cleanup.");
                }
            }
            catch (Exception ex) { warnings.Add("Display choices could not be read before cleanup: "+ex.Message); }
            return new Snapshot { Sources=saved.ToArray(), Warnings=warnings.ToArray() };
        }

        sealed class Match { public Source Source; public Target Target; }
        static List<Match> FindTargets(Source[] sources, string identity, bool byPath)
        {
            List<Match> matches=new List<Match>();
            if (String.IsNullOrEmpty(identity)) return matches;
            foreach (Source source in sources)
                if (ValidSource(source) && source.IsNvidia) foreach (Target target in source.Targets)
                    if (target != null && String.Equals(identity,byPath?target.MonitorPath:target.EdidHash,StringComparison.OrdinalIgnoreCase))
                        matches.Add(new Match { Source=source,Target=target });
            return matches;
        }
        static Source FindSource(SavedSource saved, Source[] sources, Snapshot snapshot, List<string> warnings, HashSet<string> protect)
        {
            Source match=null;
            HashSet<Target> used=new HashSet<Target>();
            foreach (Target target in saved.Source.Targets)
            {
                List<Match> candidates=FindTargets(sources,target.MonitorPath,true);
                if(candidates.Count == 1 && !String.IsNullOrEmpty(target.EdidHash) && !String.IsNullOrEmpty(candidates[0].Target.EdidHash)
                    && !String.Equals(target.EdidHash,candidates[0].Target.EdidHash,StringComparison.OrdinalIgnoreCase))
                {
                    if(saved.Protected) protect.Add(candidates[0].Source.DeviceName);
                    warnings.Add(saved.Source.DeviceName+": the monitor on its old display path changed; its timing was not applied to a replacement monitor.");
                    return null;
                }
                if (candidates.Count == 0 && !String.IsNullOrEmpty(target.EdidHash))
                {
                    int originals=0;
                    foreach (SavedSource old in snapshot.Sources) if (old != null && ValidSource(old.Source))
                        foreach (Target other in old.Source.Targets)
                            if (other != null && String.Equals(other.EdidHash,target.EdidHash,StringComparison.OrdinalIgnoreCase)) originals++;
                    if (originals == 1) candidates=FindTargets(sources,target.EdidHash,false);
                }
                foreach (Match candidate in candidates) if (saved.Protected) protect.Add(candidate.Source.DeviceName);
                if (candidates.Count != 1 || !used.Add(candidates[0].Target))
                {
                    warnings.Add(saved.Source.DeviceName+": its original monitor is missing or ambiguous; no guessed display was changed.");
                    return null;
                }
                if (match != null && match != candidates[0].Source)
                {
                    warnings.Add(saved.Source.DeviceName+": its clone grouping changed; the new layout was kept."); return null;
                }
                match=candidates[0].Source;
            }
            if (match == null || match.Targets.Length != saved.Source.Targets.Length)
            {
                warnings.Add(saved.Source.DeviceName+": its clone grouping changed; the new layout was kept."); return null;
            }
            return match;
        }
        static bool SameMode(Source expected, Source actual)
        {
            if (!ValidSource(actual) || expected.Mode.Width != actual.Mode.Width || expected.Mode.Height != actual.Mode.Height
                || expected.Mode.Orientation != actual.Mode.Orientation || expected.Mode.Bits != actual.Mode.Bits
                || (expected.Mode.DisplayFlags&2)!=(actual.Mode.DisplayFlags&2) || expected.Targets.Length != actual.Targets.Length) return false;
            bool haveRates=false;
            foreach (Target wanted in expected.Targets)
            {
                Target current=null;
                foreach (Target target in actual.Targets)
                    if (!String.IsNullOrEmpty(wanted.MonitorPath) && String.Equals(wanted.MonitorPath,target.MonitorPath,StringComparison.OrdinalIgnoreCase)) current=target;
                if(current==null && !String.IsNullOrEmpty(wanted.EdidHash))
                {
                    int matches=0;
                    foreach(Target target in actual.Targets)
                        if(String.Equals(wanted.EdidHash,target.EdidHash,StringComparison.OrdinalIgnoreCase)){current=target;matches++;}
                    if(matches!=1)current=null;
                }
                if (current == null && expected.Targets.Length == 1) current=actual.Targets[0];
                double rate=Rate(wanted);
                if (rate > 0)
                {
                    haveRates=true;
                    if (current == null || Rate(current) <= 0 || Math.Abs(rate-Rate(current)) > 0.002) return false;
                }
            }
            return haveRates || expected.Mode.Frequency == actual.Mode.Frequency;
        }
        static Source ReadMatched(IBackend backend, SavedSource saved, Snapshot snapshot, List<string> warnings, HashSet<string> protect)
        {
            return FindSource(saved,backend.ReadSources() ?? new Source[0],snapshot,warnings,protect);
        }
        static SourceOutcome Report(Source source, bool restored)
        {
            Target target=source.Targets[0];
            return new SourceOutcome { DeviceName=source.DeviceName,Targets=Copy(source).Targets,Width=(int)source.Mode.Width,Height=(int)source.Mode.Height,
                RefreshNumerator=target.RefreshNumerator,RefreshDenominator=target.RefreshDenominator,
                Hz=Rate(target)>0?Rate(target):source.Mode.Frequency,Restored=restored };
        }
        static int LayoutIdentityCount(Source[] sources,string identity,bool byEdid)
        {
            int count=0;
            foreach(Source source in sources)
                if(ValidSource(source))foreach(Target target in source.Targets)
                    if(target!=null && String.Equals(byEdid?target.EdidHash:target.MonitorPath,identity,StringComparison.OrdinalIgnoreCase))count++;
            return count;
        }
        static bool MatchLayout(Source[] before,Source[] after,Source restoring,uint restoredOrientation,
            bool allowPositionDrift,out string reason,out Dictionary<Source,Source> matches)
        {
            matches=new Dictionary<Source,Source>();
            reason="active display count changed";
            if(before==null || after==null || before.Length!=after.Length)return false;
            HashSet<Source> matchedSources=new HashSet<Source>();
            HashSet<Target> matchedTargets=new HashSet<Target>();
            foreach(Source old in before)
            {
                reason="an original display identity is unavailable";
                if(!ValidSource(old))return false;
                Source match=null;
                foreach(Target target in old.Targets)
                {
                    if(target==null)return false;
                    bool byEdid=false;
                    string identity=target.MonitorPath;
                    if(!String.IsNullOrEmpty(identity))
                    {
                        reason="a monitor path is ambiguous";
                        if(LayoutIdentityCount(before,identity,false)!=1)return false;
                    }
                    if(String.IsNullOrEmpty(identity) || LayoutIdentityCount(after,identity,false)==0)
                    {
                        identity=target.EdidHash;byEdid=true;
                        reason="a monitor identity is missing or ambiguous";
                        if(String.IsNullOrEmpty(identity) || LayoutIdentityCount(before,identity,true)!=1
                            || LayoutIdentityCount(after,identity,true)!=1)return false;
                    }
                    int found=0;
                    Source targetSource=null;Target targetMatch=null;
                    foreach(Source source in after)
                        if(ValidSource(source))foreach(Target current in source.Targets)
                            if(current!=null && String.Equals(byEdid?current.EdidHash:current.MonitorPath,identity,StringComparison.OrdinalIgnoreCase))
                            {found++;targetSource=source;targetMatch=current;}
                    reason="a monitor identity is missing or ambiguous";
                    if(found!=1 || !matchedTargets.Add(targetMatch))return false;
                    // An unchanged connection path must not hide a replacement screen,
                    // including screens driven by another graphics adapter.
                    reason="a monitor EDID changed or became unavailable";
                    if(!String.Equals(target.EdidHash ?? "",targetMatch.EdidHash ?? "",StringComparison.OrdinalIgnoreCase))return false;
                    reason="the cloned display grouping changed";
                    if(match!=null && match!=targetSource)return false;
                    match=targetSource;
                }
                reason="the cloned display grouping changed";
                if(match==null || !matchedSources.Add(match) || match.Targets.Length!=old.Targets.Length)return false;
                reason=old.DeviceName+": desktop position changed";
                if(!allowPositionDrift && (match.Mode.PositionX!=old.Mode.PositionX || match.Mode.PositionY!=old.Mode.PositionY))return false;
                reason=old.DeviceName+": primary display changed";
                if(match.Primary!=old.Primary)return false;
                reason=old.DeviceName+": orientation changed";
                if(match.Mode.Orientation!=(old==restoring?restoredOrientation:old.Mode.Orientation))return false;
                reason=old.DeviceName+": graphics adapter identity changed";
                if(match.IsNvidia!=old.IsNvidia)return false;
                reason=old.DeviceName+": another display's resolution or exact refresh changed";
                if(old!=restoring && !SameMode(old,match))return false;
                matches.Add(old,match);
            }
            reason=null;
            return true;
        }
        static bool SameLayout(Source[] before,Source[] after,Source restoring,uint restoredOrientation,bool allowPositionDrift,out string reason)
        {
            Dictionary<Source,Source> matches;
            return MatchLayout(before,after,restoring,restoredOrientation,allowPositionDrift,out reason,out matches);
        }
        static string LayoutText(Source[] sources)
        {
            if(sources==null)return "unavailable";
            List<string> values=new List<string>();
            for(int i=0;i<sources.Length && i<6;i++)
            {
                Source source=sources[i];
                if(!ValidSource(source)){values.Add("incomplete display");continue;}
                List<string> ids=new List<string>();
                foreach(Target target in source.Targets)
                {
                    string id=target==null?"missing":target.EdidHash;
                    if(String.IsNullOrEmpty(id))id=target.MonitorPath ?? "missing";
                    if(id.Length>24)id=id.Substring(0,24);
                    ids.Add(id);
                }
                values.Add(source.DeviceName+"@"+source.Mode.PositionX+","+source.Mode.PositionY
                    +" primary="+source.Primary+" rotation="+source.Mode.Orientation+" ["+String.Join(",",ids.ToArray())+"]");
            }
            if(sources.Length>6)values.Add("+"+(sources.Length-6)+" displays");
            return String.Join("; ",values.ToArray());
        }
        static bool ZeroSourcePartition(byte[] timing)
        {
            return BitConverter.ToSingle(timing,20)==0 && BitConverter.ToSingle(timing,24)==0
                && BitConverter.ToSingle(timing,28)==0 && BitConverter.ToSingle(timing,32)==0;
        }
        static bool FullSourcePartition(byte[] timing)
        {
            return BitConverter.ToSingle(timing,20)==0 && BitConverter.ToSingle(timing,24)==0
                && BitConverter.ToSingle(timing,28)==1 && BitConverter.ToSingle(timing,32)==1;
        }
        static bool SameCustomDefinition(byte[] first,byte[] second)
        {
            if(first==null || second==null || first.Length!=144 || second.Length!=144) return false;
            // Presentation names and timing-standard labels may change with the driver;
            // the source dimensions, scaling ratios, and actual timing must not.
            // EnumCustomDisplay can return an all-zero default viewport. TryCustomDisplay
            // requires the full (0,0,1,1) viewport on multiple monitors. Only those two
            // representations are equivalent; arbitrary partitions remain significant.
            bool defaultPartition=(ZeroSourcePartition(first)||FullSourcePartition(first))
                && (ZeroSourcePartition(second)||FullSourcePartition(second));
            for(int i=4;i<76;i++)
                if(!(defaultPartition && i>=20 && i<36) && first[i]!=second[i])return false;
            return BitConverter.ToUInt32(first,84)==BitConverter.ToUInt32(second,84);
        }
        sealed class Verification
        {
            public Source Source;
            public bool Active, Listed;
            public int Definitions;
            public bool Complete(SavedSource saved)
            {
                return Active && Listed && (saved.CustomTiming==null || Definitions==1)
                    && (!saved.CustomCommitAttempted || saved.CustomCommitSucceeded) && !saved.PositionRecoveryFailed;
            }
        }
        static Verification Verify(IBackend backend,SavedSource saved,Source source)
        {
            Verification result=new Verification {Source=source};
            if(!ValidSource(source))return result;
            result.Active=SameMode(saved.Source,source);
            result.Listed=backend.IsModeListed(source.DeviceName,Copy(saved.Source.Mode));
            if(saved.CustomTiming!=null && source.Targets.Length==1 && source.Targets[0].DisplayId!=0)
                foreach(byte[] existing in backend.EnumerateCustomModes(source.Targets[0].DisplayId) ?? new byte[0][])
                    if(SameCustomDefinition(existing,saved.CustomTiming))result.Definitions++;
            return result;
        }
        static Verification ReadSettled(IBackend backend,SavedSource saved,Snapshot snapshot,
            List<string> warnings,HashSet<string> protect,Source[] layoutBefore,bool requireRegistration,bool allowPositionDrift=false)
        {
            Verification result=new Verification();
            List<string> lastWarnings=new List<string>();
            Source[] lastSources=null;
            bool layoutAccepted=layoutBefore==null;
            string layoutReason=null;
            Source restoring=layoutBefore==null?null:FindSource(saved,layoutBefore,snapshot,new List<string>(),protect);
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                Source[] sources;
                try {sources=backend.ReadSources() ?? new Source[0];}
                catch(Exception ex)
                {
                    result=new Verification();lastSources=null;layoutAccepted=false;
                    layoutReason="display query failed: "+ex.Message;
                    continue;
                }
                lastSources=sources;
                lastWarnings=new List<string>();
                Source source=FindSource(saved,sources,snapshot,lastWarnings,protect);
                layoutAccepted=layoutBefore==null || SameLayout(layoutBefore,sources,restoring,saved.Source.Mode.Orientation,allowPositionDrift,out layoutReason);
                // Modesets can briefly mix old and newly numbered source/path records.
                // Never accept timing from one sample and layout from a different sample.
                if(!layoutAccepted){result=new Verification();continue;}
                result=requireRegistration?Verify(backend,saved,source):new Verification {Source=source,Active=source!=null && SameMode(saved.Source,source)};
                if(requireRegistration?result.Complete(saved):result.Active)break;
            }
            if(!layoutAccepted)
                throw new InvalidOperationException("The custom timing trial changed the desktop arrangement or its identity did not settle after 8 checks ("+layoutReason+"). Before: "+LayoutText(layoutBefore)+". After: "+LayoutText(lastSources)+".");
            warnings.AddRange(lastWarnings);
            return result;
        }
        static void RecoverPositions(IBackend backend,SavedSource saved,Snapshot snapshot,Source[] before,
            List<string> applied,HashSet<string> protect,bool requireCapturedMode)
        {
            Source restoring=FindSource(saved,before,snapshot,new List<string>(),protect);
            Source[] current=null;
            Dictionary<Source,Source> matches=null;
            string reason="display identities unavailable";
            bool compatible=false;
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                try
                {
                    current=backend.ReadSources() ?? new Source[0];
                    Source target=FindSource(saved,current,snapshot,new List<string>(),protect);
                    if(restoring==null || target==null)continue;
                    uint orientation=target.Mode.Orientation;
                    if(orientation!=restoring.Mode.Orientation && orientation!=saved.Source.Mode.Orientation)
                    {reason="the target orientation changed unexpectedly";continue;}
                    if(requireCapturedMode && !SameMode(saved.Source,target))
                    {reason="the original custom timing is no longer active";continue;}
                    if(MatchLayout(before,current,restoring,orientation,true,out reason,out matches))
                    {compatible=true;break;}
                }
                catch(Exception ex){reason="display query failed: "+ex.Message;}
            }
            if(!compatible)throw new InvalidOperationException("Display position recovery was skipped: "+reason+". Before: "+LayoutText(before)+". After: "+LayoutText(current)+".");
            List<string> names=new List<string>();List<int> xs=new List<int>(),ys=new List<int>();
            List<Source> expected=new List<Source>();
            bool changed=false;
            foreach(Source old in before)
            {
                Source mapped=matches[old];Source target=Copy(mapped);
                changed|=mapped.Mode.PositionX!=old.Mode.PositionX || mapped.Mode.PositionY!=old.Mode.PositionY;
                target.Mode.PositionX=old.Mode.PositionX;target.Mode.PositionY=old.Mode.PositionY;
                expected.Add(target);names.Add(mapped.DeviceName);xs.Add(old.Mode.PositionX);ys.Add(old.Mode.PositionY);
            }
            if(!changed)return;
            int status=backend.RestorePositions(names.ToArray(),xs.ToArray(),ys.ToArray());
            applied.Add("Windows display position restore="+status+".");
            if(status!=0)throw new InvalidOperationException("Windows could not restore the monitor positions ("+status+").");
            Source[] wanted=expected.ToArray();
            for(int attempt=0;attempt<8;attempt++)
            {
                if(attempt!=0)backend.WaitForModeChange();
                try
                {
                    current=backend.ReadSources() ?? new Source[0];
                    // Position repair must not change any current mode, including the
                    // fractional target refresh and monitors driven by other adapters.
                    if(SameLayout(wanted,current,null,0,false,out reason))
                    {applied.Add("Original monitor positions restored; active display modes are unchanged.");return;}
                }
                catch(Exception ex){reason="display query failed: "+ex.Message;}
            }
            throw new InvalidOperationException("Monitor position recovery could not be verified: "+reason+". Before: "+LayoutText(wanted)+". After: "+LayoutText(current)+".");
        }
        static SourceOutcome ReportVerified(SavedSource saved,Verification verification,bool allowed)
        {
            SourceOutcome result=Report(verification.Source,allowed && verification.Complete(saved));
            result.IsCustom=saved.IsCustom;
            result.CustomDefinitionVerified=saved.CustomTiming!=null && verification.Definitions==1;
            result.ModeListed=verification.Listed;
            return result;
        }
        public static Outcome Restore(Snapshot snapshot, bool dryRun) { return Restore(snapshot,dryRun,false); }
        public static Outcome Restore(Snapshot snapshot, bool dryRun, bool customOnly)
        {
            List<string> warnings=new List<string>(),applied=new List<string>();
            HashSet<string> protect=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            HashSet<string> customSources=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            HashSet<SavedSource> verified=new HashSet<SavedSource>();
            List<SourceOutcome> reports=new List<SourceOutcome>();
            if (snapshot == null || snapshot.Sources == null) return new Outcome();
            try
            {
                using (IBackend backend=BackendFactory())
                {
                    foreach (SavedSource saved in snapshot.Sources)
                    {
                        if (saved == null || !ValidSource(saved.Source)) continue;
                        Source current=null;
                        try
                        {
                            current=FindSource(saved,backend.ReadSources() ?? new Source[0],snapshot,warnings,protect);
                            if (current == null) continue;
                            if (saved.Protected) protect.Add(current.DeviceName);
                            if (saved.IsCustom) customSources.Add(current.DeviceName);
                            if (customOnly && !saved.Protected) continue;
                            if(saved.PositionRecoveryFailed)
                            {
                                warnings.Add(current.DeviceName+": monitor position recovery failed earlier in this install; the restore remains incomplete.");
                                continue;
                            }
                            Verification state=Verify(backend,saved,current);
                            if(state.Complete(saved))
                            {
                                verified.Add(saved);
                                applied.Add(current.DeviceName+(saved.CustomTiming==null
                                    ?": original resolution and refresh are active."
                                    :": original custom timing is saved, listed by Windows, and active."));
                                continue;
                            }
                            if(dryRun)
                            {
                                applied.Add(current.DeviceName+": would restore and verify its original resolution and refresh.");
                                continue;
                            }
                            if(state.Definitions>1)
                            {
                                warnings.Add(current.DeviceName+": several identical custom definitions are registered; no additional definition was saved.");
                                continue;
                            }
                            int test=-1,set=-1;
                            // A cached active mode does not prove its custom definition survived
                            // DDU. Skip unnecessary GDI writes, but still repair registration below.
                            if(!state.Active)
                            {
                                test=backend.TestMode(current.DeviceName,Copy(saved.Source.Mode));
                                if(test==0)set=backend.SetMode(current.DeviceName,Copy(saved.Source.Mode));
                                if(set==1)
                                {
                                    warnings.Add(current.DeviceName+": Windows saved the original mode; restart Windows to activate it.");
                                    continue;
                                }
                                Source after=ReadSettled(backend,saved,snapshot,warnings,protect,null,false).Source;
                                state=Verify(backend,saved,after);
                                if(state.Complete(saved))
                                {
                                    verified.Add(saved);
                                    applied.Add(after.DeviceName+": original resolution and refresh restored; saved custom timing and mode availability checked.");
                                    continue;
                                }
                            }
                            bool restored=false;
                            // Replay only the exact captured NVIDIA timing, including its scaling
                            // and physical clock. Never synthesize it from width and integer Hz.
                            if(saved.CustomTiming!=null && state.Source!=null && state.Source.Targets.Length==1
                                && state.Source.Targets[0].DisplayId!=0)
                            {
                                if(saved.CustomCommitAttempted)
                                {
                                    warnings.Add(current.DeviceName+": custom timing registration was already attempted during this install; it was not saved again.");
                                    continue;
                                }
                                Source[] layoutBefore=backend.ReadSources() ?? new Source[0];
                                Source stable=FindSource(saved,layoutBefore,snapshot,warnings,protect);
                                if(stable==null || stable.Targets.Length!=1 || stable.Targets[0].DisplayId==0)
                                {
                                    warnings.Add(current.DeviceName+": its display identity changed before custom timing restoration; the new layout was kept.");
                                    continue;
                                }
                                uint id=stable.Targets[0].DisplayId;
                                Verification beforeTrial=Verify(backend,saved,stable);
                                if(beforeTrial.Complete(saved))
                                {
                                    verified.Add(saved);
                                    applied.Add(stable.DeviceName+": original custom timing is saved, listed by Windows, and active.");
                                    continue;
                                }
                                if(beforeTrial.Definitions>1)
                                {
                                    warnings.Add(current.DeviceName+": several identical custom definitions are registered; no additional definition was saved.");
                                    continue;
                                }
                                byte[] timing=(byte[])saved.CustomTiming.Clone();
                                if(ZeroSourcePartition(timing))
                                {
                                    Array.Copy(BitConverter.GetBytes(1.0f),0,timing,28,4);
                                    Array.Copy(BitConverter.GetBytes(1.0f),0,timing,32,4);
                                    applied.Add(stable.DeviceName+": NVIDIA's default custom viewport was expanded to the full display for its timing trial.");
                                }
                                uint flags=BitConverter.ToUInt32(timing,140)&~1U; // Include the OS mode update.
                                Array.Copy(BitConverter.GetBytes(flags),0,timing,140,4);
                                bool trialActive=false;
                                try
                                {
                                    int tried=backend.TryCustomMode(id,timing);
                                    applied.Add(stable.DeviceName+": NVIDIA custom timing TRY="+tried+" (display "+id+").");
                                    trialActive=tried==0;
                                    if(trialActive)
                                    {
                                        Verification trial=ReadSettled(backend,saved,snapshot,warnings,protect,layoutBefore,false,true);
                                        if(trial.Active && trial.Source.Targets.Length==1 && trial.Source.Targets[0].DisplayId==id)
                                        {
                                            // Save is required after Try even when activating an existing
                                            // definition. Verify the count afterward instead of assuming
                                            // NVIDIA deduplicates it, and never repeat this commit in-run.
                                            saved.CustomCommitAttempted=true;
                                            int persisted=backend.SaveCustomMode(id);
                                            applied.Add(trial.Source.DeviceName+": NVIDIA custom timing SAVE="+persisted+" (display "+id+").");
                                            if(persisted==0)
                                            {
                                                trialActive=false;
                                                saved.CustomCommitSucceeded=true;
                                                try
                                                {
                                                    try {RecoverPositions(backend,saved,snapshot,layoutBefore,applied,protect,true);}
                                                    catch {saved.PositionRecoveryFailed=true;throw;}
                                                    state=ReadSettled(backend,saved,snapshot,warnings,protect,layoutBefore,true);
                                                }
                                                catch {saved.CustomCommitSucceeded=false;throw;}
                                                restored=state.Complete(saved);
                                                if(!restored)
                                                    warnings.Add(current.DeviceName+": NVIDIA returned success while saving, but the original custom timing is not fully registered and active (matching definitions="+state.Definitions+", Windows mode listed="+state.Listed+").");
                                            }
                                            else warnings.Add(current.DeviceName+": NVIDIA could not save the original custom timing ("+persisted+").");
                                        }
                                        else warnings.Add(current.DeviceName+": NVIDIA did not activate the original custom timing; the trial was reverted.");
                                    }
                                    else warnings.Add(current.DeviceName+": NVIDIA rejected the original custom timing ("+tried+").");
                                }
                                finally
                                {
                                    if(trialActive)
                                    {
                                        try
                                        {
                                            int reverted=backend.RevertCustomMode(id);
                                            applied.Add(stable.DeviceName+": NVIDIA custom timing REVERT="+reverted+".");
                                            if(reverted!=0)warnings.Add(current.DeviceName+": NVIDIA could not revert its custom-timing trial ("+reverted+").");
                                        }
                                        catch(Exception ex){warnings.Add(current.DeviceName+": NVIDIA custom timing revert failed: "+ex.Message);}
                                    }
                                    // Try can move other screens even on failure, and NVIDIA
                                    // Revert has returned an error on otherwise valid layouts.
                                    // Restore only positions after rechecking every identity/mode.
                                    try {if(!saved.PositionRecoveryFailed)RecoverPositions(backend,saved,snapshot,layoutBefore,applied,protect,false);}
                                    catch(Exception ex)
                                    {
                                        saved.PositionRecoveryFailed=true;saved.CustomCommitSucceeded=false;restored=false;
                                        warnings.Add(current.DeviceName+": "+ex.Message);
                                    }
                                }
                            }
                            if(restored)
                            {
                                verified.Add(saved);
                                applied.Add(state.Source.DeviceName+": original custom timing restored, saved once, listed by Windows, and read back.");
                            }
                            else warnings.Add(current.DeviceName+": the original resolution/refresh could not be fully restored; no replacement custom timing was guessed (Windows TEST="+test+", SET="+set+").");
                        }
                        catch(Exception ex)
                        {
                            if(current!=null && saved.Protected)protect.Add(current.DeviceName);
                            else if(saved.Protected)protect.Add("*");
                            warnings.Add(saved.Source.DeviceName+": original display mode restoration could not finish: "+ex.Message);
                        }
                    }
                    // Final readback must retain both persistence and mode-list evidence.
                    // A cached active source must never overwrite a failed registration result.
                    Source[] actual=backend.ReadSources() ?? new Source[0];
                    foreach(Source source in actual)
                    {
                        if(!ValidSource(source) || !source.IsNvidia)continue;
                        SourceOutcome final=Report(source,false);
                        foreach(SavedSource saved in snapshot.Sources)
                        {
                            if(saved==null || !ValidSource(saved.Source))continue;
                            Source mapped=FindSource(saved,actual,snapshot,new List<string>(),protect);
                            if(mapped!=source)continue;
                            if(saved.IsCustom)customSources.Add(source.DeviceName);
                            final.IsCustom=saved.IsCustom;
                            try
                            {
                                final=ReportVerified(saved,Verify(backend,saved,source),verified.Contains(saved));
                                if(verified.Contains(saved) && !final.Restored)
                                    warnings.Add(source.DeviceName+": final resolution, refresh, or custom-mode registration changed after restoration.");
                            }
                            catch(Exception ex)
                            {
                                final.Restored=false;
                                warnings.Add(source.DeviceName+": final mode registration could not be verified: "+ex.Message);
                            }
                        }
                        reports.Add(final);
                    }
                }
            }
            catch(Exception ex)
            {
                foreach(SavedSource saved in snapshot.Sources)if(saved!=null && saved.Protected){protect.Add("*");break;}
                warnings.Add("Original display choices could not be checked: "+ex.Message);
            }
            string[] protectedNames=new string[protect.Count];protect.CopyTo(protectedNames);
            string[] customNames=new string[customSources.Count];customSources.CopyTo(customNames);
            return new Outcome {Warnings=warnings.ToArray(),Applied=applied.ToArray(),ProtectedSources=protectedNames,CustomSources=customNames,Sources=reports.ToArray()};
        }
        internal static byte[] PositionModeBytes(Mode current,int x,int y)
        {
            byte[] bytes=(byte[])current.NativeBytes.Clone();
            Array.Copy(BitConverter.GetBytes((ushort)220),0,bytes,68,2);
            Array.Copy(BitConverter.GetBytes((ushort)0),0,bytes,70,2);
            Array.Copy(BitConverter.GetBytes(0x20),0,bytes,72,4); // DM_POSITION only.
            Array.Copy(BitConverter.GetBytes(x),0,bytes,76,4);Array.Copy(BitConverter.GetBytes(y),0,bytes,80,4);
            return bytes;
        }
        internal static int RestorePositionBatch(string[] names,int[] xs,int[] ys,Func<string,Mode> readCurrent,
            Func<string,Mode,int,int,uint,int> stagePosition,Func<int> apply)
        {
            if(names==null || xs==null || ys==null || names.Length==0 || names.Length>128
                || names.Length!=xs.Length || names.Length!=ys.Length)return -5;
            HashSet<string> unique=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Mode[] modes=new Mode[names.Length];
            // Resolve every current DEVMODE before staging any registry change.
            for(int i=0;i<names.Length;i++)
            {
                if(String.IsNullOrEmpty(names[i]) || !unique.Add(names[i]))return -5;
                modes[i]=readCurrent(names[i]);
                if(modes[i]==null || modes[i].NativeBytes==null || modes[i].NativeBytes.Length!=220)return -100;
            }
            int staged=0;bool discarded=false;
            Action discard=delegate
            {
                if(discarded)return;
                discarded=true;
                bool failed=false;
                for(int i=0;i<staged;i++)
                {
                    try {if(stagePosition(names[i],modes[i],modes[i].PositionX,modes[i].PositionY,0x10000001)!=0)failed=true;}
                    catch {failed=true;}
                }
                // Remove a partial staged layout before another modeset can apply it.
                if(failed)throw new InvalidOperationException("Windows could not discard an incomplete staged position change.");
            };
            try
            {
                for(int i=0;i<names.Length;i++)
                {
                    staged=i+1;
                    int status=stagePosition(names[i],modes[i],xs[i],ys[i],0x10000001);
                    if(status!=0){discard();return status;}
                }
                int applied=apply();
                if(applied!=0){discard();if(apply()!=0)throw new InvalidOperationException("Windows could not recover from a failed position commit.");}
                return applied;
            }
            catch {discard();throw;}
        }
        // The native adapter holds no delegates or NVIDIA handles across DDU.
        // Every Capture/Restore creates it, balances Initialize/Unload, and releases its module.
        sealed class NativeBackend : IBackend
        {
            IntPtr module;
            NvInitialize initialize,unload;
            NvDisplayId displayId;
            NvEnumCustom enumCustom;
            NvTryCustom tryCustom;
            NvSaveCustom saveCustom;
            NvRevertCustom revertCustom;
            bool initialized;
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate IntPtr NvQuery(uint id);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvInitialize();
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvDisplayId([MarshalAs(UnmanagedType.LPStr)] string name,out uint id);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvEnumCustom(uint id,uint index,IntPtr custom);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvTryCustom([In] uint[] ids,uint count,IntPtr custom);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvSaveCustom([In] uint[] ids,uint count,uint outputOnly,uint monitorOnly);
            [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NvRevertCustom([In] uint[] ids,uint count);
            [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
            [DllImport("kernel32.dll",CharSet=CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr library,string name);
            [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr library);
            [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern bool EnumDisplayDevices(string device,uint index,ref DisplayDevice output,uint flags);
            [DllImport("user32.dll",EntryPoint="EnumDisplaySettingsExW",CharSet=CharSet.Unicode)] static extern bool EnumDisplaySettings(string name,int index,IntPtr mode,uint flags);
            [DllImport("user32.dll",EntryPoint="ChangeDisplaySettingsExW",CharSet=CharSet.Unicode)] static extern int ChangeDisplaySettings(string name,IntPtr mode,IntPtr window,uint flags,IntPtr param);
            [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags,out uint paths,out uint modes);
            [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags,ref uint pathCount,IntPtr paths,ref uint modeCount,IntPtr modes,IntPtr topology);
            [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(IntPtr packet);
            [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct DisplayDevice
            {
                public uint Size;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=32)] public string DeviceName;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceString;
                public uint StateFlags;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceId;
                [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string DeviceKey;
            }
            static T Load<T>(NvQuery query,uint id) where T:class
            {
                IntPtr address=query(id);
                return address == IntPtr.Zero?null:Marshal.GetDelegateForFunctionPointer(address,typeof(T)) as T;
            }
            public NativeBackend()
            {
                try
                {
                    module=LoadLibraryEx(Path.Combine(Environment.SystemDirectory,Environment.Is64BitProcess?"nvapi64.dll":"nvapi.dll"),IntPtr.Zero,0x800);
                    if (module == IntPtr.Zero) return;
                    IntPtr entry=GetProcAddress(module,"nvapi_QueryInterface");
                    if (entry == IntPtr.Zero) return;
                    NvQuery query=(NvQuery)Marshal.GetDelegateForFunctionPointer(entry,typeof(NvQuery));
                    initialize=Load<NvInitialize>(query,0x0150e828); unload=Load<NvInitialize>(query,0xd22bdd7e);
                    if (initialize == null || unload == null || initialize()!=0) return;
                    initialized=true;
                    displayId=Load<NvDisplayId>(query,0xae457190);
                    enumCustom=Load<NvEnumCustom>(query,0xa2072d59);
                    tryCustom=Load<NvTryCustom>(query,0x1f7db630);
                    saveCustom=Load<NvSaveCustom>(query,0x49882876);
                    revertCustom=Load<NvRevertCustom>(query,0xcbbd40f0);
                }
                catch { Dispose(); }
            }
            public void Dispose()
            {
                if (initialized) { initialized=false; try { unload(); } catch {} }
                if (module != IntPtr.Zero) { IntPtr handle=module;module=IntPtr.Zero;FreeLibrary(handle); }
            }
            static IntPtr Zero(int size)
            {
                IntPtr pointer=Marshal.AllocHGlobal(size); for(int i=0;i<size;i++) Marshal.WriteByte(pointer,i,0); return pointer;
            }
            static IntPtr Add(IntPtr pointer,int offset) { return new IntPtr(pointer.ToInt64()+offset); }
            static uint U32(IntPtr pointer,int offset) { return unchecked((uint)Marshal.ReadInt32(pointer,offset)); }
            static byte[] Bytes(IntPtr pointer,int size) { byte[] data=new byte[size];Marshal.Copy(pointer,data,0,size);return data; }
            static string Text(IntPtr pointer,int offset,int chars) { return (Marshal.PtrToStringUni(Add(pointer,offset),chars)??"").TrimEnd('\0'); }
            static IntPtr Packet(uint type,int size,IntPtr path,int adapterOffset,int idOffset)
            {
                IntPtr packet=Zero(size);
                Marshal.WriteInt32(packet,0,(int)type);Marshal.WriteInt32(packet,4,size);
                Marshal.WriteInt64(packet,8,Marshal.ReadInt64(path,adapterOffset));
                Marshal.WriteInt32(packet,16,Marshal.ReadInt32(path,idOffset));return packet;
            }
            static byte[] ReadEdid(string monitorPath)
            {
                try
                {
                    string[] parts=(monitorPath??"").Split('#');
                    if(parts.Length<4 || !String.Equals(parts[0],"\\\\?\\DISPLAY",StringComparison.OrdinalIgnoreCase)) return null;
                    if(parts[1].IndexOfAny(new char[]{'\\','/'})>=0 || parts[2].IndexOfAny(new char[]{'\\','/'})>=0) return null;
                    using(RegistryKey key=Registry.LocalMachine.OpenSubKey("SYSTEM\\CurrentControlSet\\Enum\\DISPLAY\\"+parts[1]+"\\"+parts[2]+"\\Device Parameters",false))
                    {
                        byte[] bytes=key==null?null:key.GetValue("EDID") as byte[];
                        if(bytes==null || bytes.Length<128 || bytes.Length>32768) return null;
                        return bytes;
                    }
                }
                catch { return null; }
            }
            static Mode CurrentMode(string name)
            {
                IntPtr data=Zero(220);
                try
                {
                    Marshal.WriteInt16(data,68,220);
                    if(!EnumDisplaySettings(name,-1,data,0)) return null;
                    return new Mode { Width=U32(data,172),Height=U32(data,176),Bits=U32(data,168),Orientation=U32(data,84),
                        PositionX=Marshal.ReadInt32(data,76),PositionY=Marshal.ReadInt32(data,80),
                        DisplayFlags=U32(data,180),Frequency=U32(data,184),NativeBytes=Bytes(data,220) };
                }
                finally { Marshal.FreeHGlobal(data); }
            }
            public Source[] ReadSources()
            {
                HashSet<string> nvidia=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                HashSet<string> primary=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                for(uint i=0;i<64;i++)
                {
                    DisplayDevice device=new DisplayDevice();device.Size=(uint)Marshal.SizeOf(typeof(DisplayDevice));
                    if(!EnumDisplayDevices(null,i,ref device,0)) break;
                    if((device.StateFlags&1)!=0 && (device.DeviceId??"").IndexOf("VEN_10DE",StringComparison.OrdinalIgnoreCase)>=0) nvidia.Add(device.DeviceName);
                    if((device.StateFlags&4)!=0)primary.Add(device.DeviceName);
                }
                const uint flags=2;
                for(int attempt=0;attempt<4;attempt++)
                {
                    uint pathCount,modeCount;
                    int status=GetDisplayConfigBufferSizes(flags,out pathCount,out modeCount);
                    if(status!=0) throw new InvalidOperationException("Windows display topology query returned "+status+".");
                    if(pathCount>128 || modeCount>512) throw new InvalidOperationException("Windows returned an excessive display topology.");
                    IntPtr paths=Zero(Math.Max(1,(int)pathCount)*72),modes=Zero(Math.Max(1,(int)modeCount)*64);
                    try
                    {
                        status=QueryDisplayConfig(flags,ref pathCount,paths,ref modeCount,modes,IntPtr.Zero);
                        if(status==122) continue;
                        if(status!=0) throw new InvalidOperationException("Windows active display query returned "+status+".");
                        Dictionary<string,Source> byName=new Dictionary<string,Source>(StringComparer.OrdinalIgnoreCase);
                        Dictionary<string,List<Target>> targets=new Dictionary<string,List<Target>>(StringComparer.OrdinalIgnoreCase);
                        for(int index=0;index<pathCount;index++)
                        {
                            IntPtr path=Add(paths,index*72);
                            string name="";
                            IntPtr sourcePacket=Packet(1,84,path,0,8);
                            try { if(DisplayConfigGetDeviceInfo(sourcePacket)==0) name=Text(sourcePacket,20,32); }
                            finally { Marshal.FreeHGlobal(sourcePacket); }
                            if(String.IsNullOrEmpty(name)) continue;
                            Source source;
                            if(!byName.TryGetValue(name,out source))
                            {
                                Mode mode=CurrentMode(name); if(mode==null) continue;
                                source=new Source {DeviceName=name,Primary=primary.Contains(name),IsNvidia=nvidia.Contains(name),Mode=mode};byName.Add(name,source);targets.Add(name,new List<Target>());
                            }
                            Target target=new Target();
                            IntPtr targetPacket=Packet(2,420,path,20,28);
                            try { if(DisplayConfigGetDeviceInfo(targetPacket)==0) target.MonitorPath=Text(targetPacket,164,128); }
                            finally { Marshal.FreeHGlobal(targetPacket); }
                            target.Edid=ReadEdid(target.MonitorPath);
                            if(target.Edid!=null) using(SHA256 hash=SHA256.Create()) target.EdidHash=Convert.ToBase64String(hash.ComputeHash(target.Edid));
                            IntPtr preferred=Packet(3,80,path,20,28);
                            try { if(DisplayConfigGetDeviceInfo(preferred)==0) {target.PreferredWidth=U32(preferred,20);target.PreferredHeight=U32(preferred,24);} }
                            finally { Marshal.FreeHGlobal(preferred); }
                            target.RefreshNumerator=U32(path,48);target.RefreshDenominator=U32(path,52);
                            uint modeIndex=U32(path,32);
                            if(modeIndex<modeCount)
                            {
                                IntPtr timing=Add(modes,(int)modeIndex*64);
                                if(U32(timing,0)==2)
                                {
                                    target.PixelRate=unchecked((ulong)Marshal.ReadInt64(timing,16));
                                    target.RefreshNumerator=U32(timing,32);target.RefreshDenominator=U32(timing,36);
                                    target.SignalWidth=U32(timing,40);target.SignalHeight=U32(timing,44);
                                    target.HTotal=U32(timing,48);target.VTotal=U32(timing,52);
                                }
                            }
                            // GDI-to-NVAPI resolves the primary target for a cloned source.
                            // Cloned custom recreation is deliberately unsupported below.
                            if(source.IsNvidia && initialized && displayId!=null && targets[name].Count==0)
                            { uint id; if(displayId(name,out id)==0) target.DisplayId=id; }
                            targets[name].Add(target);
                        }
                        List<Source> output=new List<Source>();
                        foreach(KeyValuePair<string,Source> entry in byName)
                        {entry.Value.Targets=targets[entry.Key].ToArray();output.Add(entry.Value);}
                        return output.ToArray();
                    }
                    finally { Marshal.FreeHGlobal(paths);Marshal.FreeHGlobal(modes); }
                }
                throw new InvalidOperationException("The connected display list did not settle.");
            }
            public byte[][] EnumerateCustomModes(uint id)
            {
                if(!initialized || enumCustom==null) throw new InvalidOperationException("NVIDIA custom timing API is unavailable.");
                List<byte[]> result=new List<byte[]>();
                IntPtr memory=Zero(144);
                try
                {
                    for(uint index=0;index<256;index++)
                    {
                        for(int j=0;j<144;j++) Marshal.WriteByte(memory,j,0);
                        Marshal.WriteInt32(memory,0,0x10090);
                        int status=enumCustom(id,index,memory);
                        if(status==-7) return result.ToArray();
                        if(status!=0) throw new InvalidOperationException("NVIDIA custom timing enumeration returned "+status+".");
                        result.Add(Bytes(memory,144));
                    }
                    throw new InvalidOperationException("NVIDIA returned too many custom timings.");
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            static int Change(string name,Mode mode,uint flags)
            {
                if(mode==null || mode.NativeBytes==null || mode.NativeBytes.Length!=220) return -5;
                IntPtr memory=Zero(220);
                try
                {
                    Marshal.Copy(mode.NativeBytes,0,memory,220);
                    Marshal.WriteInt16(memory,68,220);Marshal.WriteInt16(memory,70,0);
                    // Include orientation, but never move a screen or change the primary display.
                    Marshal.WriteInt32(memory,72,unchecked((int)0x007C0080));
                    Marshal.WriteInt32(memory,84,(int)mode.Orientation);
                    Marshal.WriteInt32(memory,168,(int)mode.Bits);Marshal.WriteInt32(memory,172,(int)mode.Width);
                    Marshal.WriteInt32(memory,176,(int)mode.Height);Marshal.WriteInt32(memory,180,(int)mode.DisplayFlags);
                    Marshal.WriteInt32(memory,184,(int)mode.Frequency);
                    return ChangeDisplaySettings(name,memory,IntPtr.Zero,flags,IntPtr.Zero);
                }
                finally { Marshal.FreeHGlobal(memory); }
            }
            public bool IsModeListed(string name,Mode mode)
            {
                if(mode==null)return false;
                IntPtr memory=Zero(220);
                try
                {
                    // Index zero refreshes Windows' cached supported-mode list.
                    // Do not mistake ENUM_CURRENT_SETTINGS for a usable entry.
                    for(int index=0;index<16384;index++)
                    {
                        for(int offset=0;offset<220;offset++)Marshal.WriteByte(memory,offset,0);
                        Marshal.WriteInt16(memory,68,220);
                        if(!EnumDisplaySettings(name,index,memory,0))return false;
                        if(U32(memory,172)==mode.Width && U32(memory,176)==mode.Height
                            && U32(memory,168)==mode.Bits && U32(memory,84)==mode.Orientation
                            && (U32(memory,180)&2)==(mode.DisplayFlags&2) && U32(memory,184)==mode.Frequency)return true;
                    }
                    return false;
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            public void WaitForModeChange() { System.Threading.Thread.Sleep(500); }
            static int StagePosition(string name,Mode current,int x,int y,uint flags)
            {
                IntPtr memory=Zero(220);
                try
                {
                    byte[] bytes=PositionModeBytes(current,x,y);
                    Marshal.Copy(bytes,0,memory,220);
                    return ChangeDisplaySettings(name,memory,IntPtr.Zero,flags,IntPtr.Zero);
                }
                finally {Marshal.FreeHGlobal(memory);}
            }
            public int RestorePositions(string[] names,int[] x,int[] y)
            {
                return RestorePositionBatch(names,x,y,CurrentMode,StagePosition,
                    delegate {return ChangeDisplaySettings(null,IntPtr.Zero,IntPtr.Zero,0,IntPtr.Zero);});
            }
            public int TestMode(string name,Mode mode) { return Change(name,mode,2); }
            public int SetMode(string name,Mode mode) { return Change(name,mode,1); }
            public int TryCustomMode(uint id,byte[] custom)
            {
                if(!initialized || tryCustom==null || saveCustom==null || revertCustom==null || custom==null || custom.Length!=144) return -3;
                IntPtr memory=Zero(144);
                try {Marshal.Copy(custom,0,memory,144);return tryCustom(new uint[]{id},1,memory);}
                finally {Marshal.FreeHGlobal(memory);}
            }
            public int SaveCustomMode(uint id) { return initialized && saveCustom!=null?saveCustom(new uint[]{id},1,1,1):-3; }
            public int RevertCustomMode(uint id) { return initialized && revertCustom!=null?revertCustom(new uint[]{id},1):-3; }
        }
    }
}
