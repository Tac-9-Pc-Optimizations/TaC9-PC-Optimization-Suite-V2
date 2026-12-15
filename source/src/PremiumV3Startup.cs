using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;

namespace TaC9.PremiumSuite
{
    internal sealed partial class PremiumShellWindow
    {
        private readonly TaskCompletionSource<bool> v3Presented = new TaskCompletionSource<bool>();
        private readonly List<string> smokeMessages = new List<string>();
        private readonly List<Dictionary<string, object>> appUpdaterSmokeMessages = new List<Dictionary<string, object>>();
        private readonly Stopwatch presentationClock = Stopwatch.StartNew();
        private long firstVisibleMs;
        private bool presenting;
        private bool watchingPresentation;
        private bool startupCloaked;
        private bool firstFrameVerified;
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);
        [DllImport("dwmapi.dll")]
        private static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);

        private void PrepareV3NativePresentation(IntPtr handle)
        {
            // WPF opacity alone does not reliably cover the native WebView child surface.
            // Cloaking keeps DWM composing the scene without presenting a blank window.
            int enabled = 1;
            DwmSetWindowAttribute(handle, 3, ref enabled, sizeof(int));
            startupCloaked = DwmSetWindowAttribute(handle, 13, ref enabled, sizeof(int)) == 0;
        }
        private bool IsV3Smoke { get { return arguments.Any(value => string.Equals(value, "--ui-smoke", StringComparison.OrdinalIgnoreCase)); } }

        private async void WatchV3Presentation()
        {
            if (watchingPresentation || v3Presented.Task.IsCompleted) return;
            watchingPresentation = true;
            // A cold WebView can take longer to load the local document than to
            // play the entire intro. Time the scene only after its document loads.
            if (await Task.WhenAny(v3Presented.Task, Task.Delay(22000)) == v3Presented.Task || !IsLoaded) return;
            await UseV3StartupFallbackAsync();
            PresentV3Startup();
            if (await Task.WhenAny(v3Presented.Task, Task.Delay(90000)) == v3Presented.Task || !IsLoaded) return;
            MessageBox.Show("TaC9 could not display its interface after trying the static startup screen. Close and reopen the Suite.", "TaC9 Suite V3", MessageBoxButton.OK, MessageBoxImage.Error);
            Close();
        }

        private async Task UseV3StartupFallbackAsync()
        {
            if (!IsLoaded || browser.CoreWebView2 == null) return;
            try
            {
                Task<string> script = browser.CoreWebView2.ExecuteScriptAsync("if(document.getElementById('bootSplash'))window.TaC9Splash?.useFallback('native-renderer-recovery');true");
                Task observer = script.ContinueWith(task => { var ignored = task.Exception; }, TaskContinuationOptions.OnlyOnFaulted);
                if (await Task.WhenAny(script, Task.Delay(2000)) == script) await script;
            }
            catch { }
        }

        private async void WatchV3Playback()
        {
            while (IsLoaded && !startupPreparationComplete && !closingForUpdate) await Task.Delay(250);
            await Task.Delay(15000);
            if (startupPreparationComplete) await UseV3StartupFallbackAsync();
        }

        private async void PresentV3Startup()
        {
            if (presenting || v3Presented.Task.IsCompleted) return;
            presenting = true;
            try
            {
                string ready = await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                  const splash=document.querySelector('#bootSplash'),frame=document.querySelector('#bootHoneyFrame');
                  const canvas=frame?.contentDocument?.querySelector('#scene');
                  const holiday=document.documentElement.dataset.tac9Theme==='christmas';
                  const painted=holiday?frame?.contentWindow?.TaC9HoneySplash?.state.firstFramePainted:
                    Number(canvas?.dataset.frames)>0 && canvas?.style.opacity==='1';
                  return Boolean(window.TaC9Splash?.presented && (splash?.dataset.tac9Startup==='fallback' ||
                    (splash?.dataset.tac9Startup==='ready' && painted)));
                })()");
                if (ready != "true") return;
                if (IsV3Smoke)
                {
                    int cloak;
                    DwmGetWindowAttribute(new WindowInteropHelper(this).Handle, 14, out cloak, sizeof(int));
                    if (!startupCloaked || (cloak & 1) == 0) throw new Exception("Startup was exposed before its first scene frame.");
                    await CaptureV3Async(V3SmokeDirectory(), "v3-first-ready-frame.png");
                    firstFrameVerified = true;
                }
                Opacity = 1;
                ShowActivated = true;
                await Task.Delay(32);
                int disabled = 0;
                DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, 13, ref disabled, sizeof(int));
                firstVisibleMs = presentationClock.ElapsedMilliseconds;
                Activate();
                await Task.Delay(32);
                await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9Splash.startIntro();true");
                v3Presented.TrySetResult(true);
                WatchV3Playback();
            }
            catch (Exception error)
            {
                if (IsLoaded)
                {
                    MessageBox.Show("TaC9 could not present its startup scene.\r\n" + error.Message, "TaC9 Suite V3", MessageBoxButton.OK, MessageBoxImage.Error);
                    Close();
                }
            }
            finally { presenting = false; }
        }

        private bool RecordV3SmokeMessage(Dictionary<string, object> message)
        {
            if (!IsV3Smoke) return false;
            string action = Value(message, "action");
            if (!new[] { "run", "query", "license", "viewState", "sensorInterval", "healthMonitoring" }.Contains(action, StringComparer.OrdinalIgnoreCase)) return false;
            smokeMessages.Add(action + ":" + Value(message, "key") + Value(message, "view"));
            if (Value(message, "key").StartsWith("appUpdater", StringComparison.Ordinal)) appUpdaterSmokeMessages.Add(message);
            if (action == "viewState" || action == "healthMonitoring" ||
                (action == "query" && new[] { "healthSnapshot", "healthScan" }.Contains(Value(message, "key")))) return false;
            if (action == "query" && arguments.Contains("--gaming-session-smoke") &&
                new[] { "windowsNicGameSession", "windowsNicGaming", "windowsNicConnection" }.Contains(Value(message, "key"))) return false;
            // The normal navigation audit reads the tweak inventory to verify its recovery prompt.
            if (action == "query" && (Value(message, "key") == "dashboardSnapshot" || Value(message, "key") == "windowsPersonalTweaks" ||
                (arguments.Contains("--free-workspaces-smoke") && new[] { "windowsPreferences", "windowsStartupApps", "windowsScheduledTasks", "windowsNicGaming", "windowsNicConnection" }.Contains(Value(message, "key"))))) return false;
            // Smoke navigation checks real native messages without executing maintenance or changing settings.
            return true;
        }

        private async Task InstallV3SmokeAuditAsync()
        {
            if (!IsV3Smoke) return;
            if (arguments.Contains("--christmas-first-smoke"))
                await browser.CoreWebView2.AddScriptToExecuteOnDocumentCreatedAsync(
                    "if(window===top && location.hostname==='app-v3.tac9.local')localStorage.removeItem('tac9.christmasGift.2026.round2.pick');");
            if (arguments.Contains("--honey-stall-smoke"))
                await browser.CoreWebView2.AddScriptToExecuteOnDocumentCreatedAsync(@"addEventListener('DOMContentLoaded',()=>{
                  // Stall every source, including the 1080p recovery, to exercise the final static fallback.
                  for(const video of document.querySelectorAll('video'))video.addEventListener('playing',()=>setTimeout(()=>video.pause(),450));
                });");
            string gift = arguments.Contains("--honey-delay-smoke") ? "evergreen"
                : arguments.Contains("--honey-stall-smoke") || arguments.Contains("--simple-splash") ? "tartan" : "claret";
            await browser.CoreWebView2.AddScriptToExecuteOnDocumentCreatedAsync(@"(() => {
              const audit=window.tac9V3Audit={frames:0,invalid:0,assembly:false,outro:false,waitingMotionFrames:0,idleCycles:0,fastBeforeReady:0,glassHitTest:null,errors:[]};
              audit.expectedGift='" + gift + @"';
              let previousIdleTime=-1;
              audit.christmasPlayback={};
              audit.santaInvitation={cues:[],audioSeconds:0,audibleElement:false};
              audit.giftDelivery={stages:[],arrived:false,overlap:false};
              addEventListener('tac9:christmas-home-arrival',event=>{
                audit.giftDelivery.arrived=true;
                audit.giftDelivery.selected=event.detail?.selected===true;
                audit.giftDelivery.gift=event.detail?.gift;
                audit.giftDelivery.teamGone=!document.querySelector('.christmas-sleigh-flight,.santa-ticket-flight');
              },{once:true});
              const watchGift=new MutationObserver(()=>{
                const delivery=audit.giftDelivery,ticket=document.querySelector('.santa-ticket-flight');
                if(ticket?.dataset.stage && !delivery.stages.includes(ticket.dataset.stage))delivery.stages.push(ticket.dataset.stage);
                const award=document.getElementById('christmasGift');
                if(award && !award.hidden){
                  delivery.overlap ||= !delivery.arrived || Boolean(document.querySelector('#bootSplash,.christmas-sleigh-flight,.santa-ticket-flight'));
                  watchGift.disconnect();
                }
              });
              if(window===top)watchGift.observe(document,{subtree:true,childList:true,attributes:true,attributeFilter:['hidden','data-stage']});
              function sampleMovie(media,kind){
                if(!media?.getVideoPlaybackQuality || media.paused || !media.currentSrc || media.currentTime<=0)return;
                const q=media.getVideoPlaybackQuality(),now=performance.now();
                const file=media.currentSrc.split('/').pop();
                let s=audit.christmasPlayback[kind];
                if(!s || s.file!==file || q.totalVideoFrames<s.firstTotal){
                  s=audit.christmasPlayback[kind]={file,firstTotal:q.totalVideoFrames,firstDropped:q.droppedVideoFrames,startMs:now};
                }
                s.dropped=q.droppedVideoFrames-s.firstDropped;
                s.displayed=q.totalVideoFrames-s.firstTotal-s.dropped;
                s.seconds=(now-s.startMs)/1000;
                if(s.seconds>=.5)s.displayedFps=Math.round(s.displayed/s.seconds*10)/10;
              }
              addEventListener('error',e=>audit.errors.push(e.message||'Asset failed: '+(e.target.src||e.target.href||'')),true);
              addEventListener('unhandledrejection',e=>audit.errors.push(String(e.reason)));
              function sample(){
                const splash=document.querySelector('#bootSplash'),canvas=document.querySelector('#bootHoneyFrame'),hud=document.querySelector('.boot-progress-hud');
                if(splash && canvas && hud){
                  const r=canvas.getBoundingClientRect(),style=getComputedStyle(hud),reveal=document.body.dataset.tac9Reveal||'';
                  const choosing=splash.dataset.choosingGift==='true';
                  audit.frames++;
                  if(r.width!==innerWidth || r.height!==innerHeight || canvas.parentElement!==splash) audit.invalid++;
                  if((style.visibility==='visible' && Number(style.opacity)===1)!==(!reveal&&!choosing&&!splash.dataset.openingGift)) audit.invalid++;
                  if(choosing){
                    const a=document.querySelector('audio[data-santa-invitation]'),c=document.querySelector('.santa-invitation:not([hidden]) span');
                    const narration=audit.santaInvitation;
                    narration.beginMs ??= performance.now();
                    if(c && !narration.cues.includes(c.textContent))narration.cues.push(c.textContent);
                    if(a && a.currentTime>0){narration.audioSeconds=Math.max(narration.audioSeconds,a.currentTime);narration.audibleElement ||= !a.muted && a.volume>0;}
                    if(window.TaC9Splash?.state.runtimeReady && (narration.cues.length>=3 || performance.now()-narration.beginMs>9000))
                      document.querySelector('#christmasGiftChoices [data-gift-choice='+audit.expectedGift+']')?.click();
                  }
                  if(splash.dataset.tac9Assembly==='assembling') audit.assembly=true;
                  if(reveal==='charging' || reveal==='expanding') audit.outro=true;
                  const state=canvas.contentWindow?.TaC9HoneySplash?.state;
                  if(state&&state.time>3.65&&!window.TaC9Splash.state.runtimeReady)audit.fastBeforeReady++;
                  const holiday=document.documentElement.dataset.tac9Theme==='christmas';
                  const player=canvas.contentDocument;
                  if(holiday && player){
                    sampleMovie(player.getElementById('idleScene'),'idle');
                    sampleMovie(player.getElementById('scene'),'selected');
                  }
                  const surface=player?.getElementById('movieSurface');
                  const alpha=holiday?Number(getComputedStyle(splash).opacity):surface?Number(canvas.contentWindow.getComputedStyle(surface).opacity):1;
                  const midReveal=holiday?(alpha>0 && alpha<.999):state?.time>=8.1;
                  if(!audit.glassHitTest && state && midReveal && window.TaC9Splash.state.handoff!==null){
                    const home=document.querySelector('.nav-button[data-view=home]');
                    const bounds=home?.getBoundingClientRect();
                    const hit=bounds&&document.elementFromPoint(bounds.x+bounds.width/2,bounds.y+bounds.height/2);
                    const glass=player.getElementById('glassHoney');
                    let coveredPixels=0;
                    if(glass?.width && glass.height){
                      const probe=document.createElement('canvas');probe.width=48;probe.height=27;
                      const context=probe.getContext('2d');
                      context.drawImage(glass,0,0,48,27);
                      const pixels=context.getImageData(0,0,48,27).data;
                      for(let i=3;i<pixels.length;i+=4)if(pixels[i]>12)coveredPixels++;
                    }
                    audit.glassHitTest={mediaTime:state.time,hitElement:hit?.id||hit?.tagName,riskOpen:!!document.querySelector('#startupRiskDialog[open]'),homeReached:!!hit&&home.contains(hit),
                      workspaceInteractive:document.querySelector('.app')?.inert===false,
                      theme:holiday?'christmas':'classic',surfaceOpacity:alpha,
                      openingMotionSeconds:holiday?state.visibleOpeningSeconds:null,
                      giftMode:holiday?state.mode:null,
                      holidayFilm:holiday&&!glass&&player.documentElement.dataset.tac9Theme==='christmas'&&
                        (state.selectedGift===
                          window.TaC9GiftState.savedGift && state.selectedGift===audit.expectedGift &&
                          ['','-1440','-2160'].some(tier=>new URL(player.getElementById('scene').currentSrc).pathname.endsWith('/christmas-pick-'+audit.expectedGift+tier+'.mp4'))
                          || state.mode==='returning' && /\/christmas-idle(?:-1440|-2160)?\.mp4$/.test(new URL(player.getElementById('idleScene').currentSrc).pathname)),
                      visibleHoneySamples:coveredPixels,glassPresent:coveredPixels>0&&canvas.contentWindow.getComputedStyle(glass).display!=='none'};
                  }
                  if(state?.waitingForHost){
                    if(!state.activePaused&&state.idleTime!==previousIdleTime)audit.waitingMotionFrames++;
                    previousIdleTime=state.idleTime;audit.idleCycles=Math.max(audit.idleCycles,state.idleCycles);
                  }
                }
                if(document.body?.dataset.tac9Reveal!=='complete') requestAnimationFrame(sample);
              }
              requestAnimationFrame(sample);
            })()");
        }

        private async Task WaitV3Async(string condition, int timeoutMs)
        {
            Stopwatch elapsed = Stopwatch.StartNew();
            while (elapsed.ElapsedMilliseconds < timeoutMs)
            {
                if (await browser.CoreWebView2.ExecuteScriptAsync("Boolean(" + condition + ")") == "true") return;
                await Task.Delay(100);
            }
            if (IsV3Smoke)
            {
                string directory = V3SmokeDirectory();
                await CaptureV3Async(directory, "v3-timeout.png");
                File.WriteAllText(Path.Combine(directory, "v3-timeout-dom.json"), await browser.CoreWebView2.ExecuteScriptAsync("({health:document.querySelector('#healthCenterFrame')?.contentDocument?.body.innerText,frame:document.querySelector('#healthCenterFrame')?.src})"));
                if (arguments.Contains("--gaming-session-smoke"))
                    File.WriteAllText(Path.Combine(directory,"gaming-network-timeout.json"), await browser.CoreWebView2.ExecuteScriptAsync("({view:document.querySelector('.nav-button.active')?.dataset.view,busy:Boolean(window.TaC9Core?.isBusy()),controls:[...document.querySelectorAll('#nicSessionPanel button')].map(b=>[b.id,b.disabled]),status:document.querySelector('#nicSessionPanel [role=status]')?.textContent,progress:document.querySelector('#nicSessionTime')?.textContent})"));
                File.WriteAllText(Path.Combine(directory, "v3-timeout-sensors.json"), json.Serialize(new {activeView,healthMonitoringEnabled,cpuTelemetryRequested,cpuTelemetryStarted,cpuTelemetryStarting,reading=cpuTelemetry.Read()}));
            }
            throw new TimeoutException("V3 verification timed out: " + condition);
        }

        private async Task CaptureV3Async(string directory, string name)
        {
            using (FileStream file = File.Create(Path.Combine(directory, name)))
                await browser.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, file);
        }

        private static void VerifyChristmasHandoffFrame(string file)
        {
            using (var frame = new System.Drawing.Bitmap(file))
            {
                // A transparent child document once presented an entirely white
                // frame. Both the room and Home contain dark and bright details.
                int darkest = 255, brightest = 0;
                for (int y = frame.Height / 36; y < frame.Height; y += Math.Max(1, frame.Height / 18))
                for (int x = frame.Width / 64; x < frame.Width; x += Math.Max(1, frame.Width / 32))
                {
                    var pixel = frame.GetPixel(x, y);
                    int light = (pixel.R + pixel.G + pixel.B) / 3;
                    darkest = Math.Min(darkest, light);
                    brightest = Math.Max(brightest, light);
                }
                if (brightest - darkest < 18)
                    throw new Exception("The Christmas startup handed off through a blank frame: " + file);
            }
        }

        private async Task VerifySavedChristmasTicketAsync()
        {
            await WaitV3Async("document.getElementById('homeChristmasTicket')?.hidden === false", 9000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('homeChristmasTicket').click()");
            await WaitV3Async("!document.querySelector('#christmasGift').hidden && !document.querySelector('#christmasGift .gift-redemption').hidden && document.querySelector('#christmasGift code').textContent==='QA SAMPLE - NOT REDEEMABLE'", 3000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-gift-dismiss]').click()");
            await WaitV3Async("document.querySelector('#christmasGift').hidden && document.activeElement===document.getElementById('homeChristmasTicket')", 3000);
        }

        private async Task VerifyNvidiaNoticeAsync(string directory)
        {
            bool repeat = arguments.Contains("--expect-nvidia-notice-seen");
            if (!repeat && !arguments.Contains("--expect-nvidia-notice")) return;
            await WaitV3Async(@"localStorage.getItem('tac9.nvidiaProfile.13.0.31.4.seen')==='1' &&
                !document.querySelector('#bootSplash') && document.querySelector('#christmasGift').hidden", 15000);
            const string visible = @"(() => {
                const notice=document.getElementById('nvidiaProfileNotice');
                return Boolean(notice && !notice.hidden && notice.getClientRects().length);
            })()";
            if (repeat)
            {
                await Task.Delay(700);
                if (await browser.CoreWebView2.ExecuteScriptAsync(visible) != "false")
                    throw new Exception("The NVIDIA profile notice repeated after it was seen.");
            }
            else
            {
                await WaitV3Async(visible, 5000);
                await WaitV3Async(@"(() => {
                    const notice=document.getElementById('nvidiaProfileNotice');
                    return notice.dataset.operation==='npi' && notice.textContent.includes('617.42')
                        && !document.getElementById('nvidiaProfileAction').disabled;
                })()", 5000);
                await CaptureV3Async(directory, "nvidia-profile-notice.png");
                await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('nvidiaProfileDismiss').click()");
                await WaitV3Async("!(" + visible + ")", 3000);
            }
            File.WriteAllText(Path.Combine(directory, "nvidia-notice.json"), json.Serialize(new {
                passed=true, priorTicketRestored=true, shown=!repeat, displayedAgain=false
            }));
        }

        private async Task VerifyStartupRiskAsync(string directory)
        {
            // Use the same checkbox, Continue action and native reply as a normal
            // launch. RecordV3SmokeMessage still intercepts all maintenance calls.
            await WaitV3Async("document.querySelector('#startupRiskDialog[open]')", 8000);
            const string pending = @"(() => {
                const dialog = document.getElementById('startupRiskDialog');
                const check = dialog.querySelector('#startupRiskConfirm');
                const next = dialog.querySelector('#startupRiskContinue');
                const exit = dialog.querySelector('#startupRiskExit');
                return !!(dialog.getClientRects().length && check && !check.checked && !check.disabled &&
                    next?.disabled && exit && !exit.disabled && !document.getElementById('bootSplash'));
            })()";
            if (startupRiskAccepted || await browser.CoreWebView2.ExecuteScriptAsync(pending) != "true")
                throw new Exception("The startup notice did not require a new confirmation.");
            await CaptureV3Async(directory, "startup-risk-notice.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('startupRiskConfirm').click()");
            await WaitV3Async("document.getElementById('startupRiskConfirm').checked && !document.getElementById('startupRiskContinue').disabled", 3000);
            if (startupRiskAccepted) throw new Exception("Checking the box alone accepted the startup notice.");
            await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('startupRiskContinue').click()");
            await WaitV3Async("!document.querySelector('#startupRiskDialog[open]')", 5000);
            if (!startupRiskAccepted) throw new Exception("The startup notice closed without native acceptance.");
        }

        private async Task RunV3SmokeAsync()
        {
            string directory = V3SmokeDirectory();
            try
            {
                await v3Presented.Task;
                if (arguments.Contains("--sensor-restart-smoke") && !arguments.Contains("--health-after-sensor-setup"))
                {
                    File.WriteAllText(Path.Combine(directory, "sensor-restart-before.json"), json.Serialize(new { pid=Process.GetCurrentProcess().Id, maintenanceActionsExecuted=false, sensorInstallerExecuted=false }));
                    Application.Current.Shutdown(23);
                    return;
                }
                if (arguments.Contains("--sensor-restart-smoke"))
                {
                    var before = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(directory, "sensor-restart-before.json")));
                    if (mode.View != "health" || Convert.ToInt32(before["pid"]) == Process.GetCurrentProcess().Id)
                        throw new Exception("Sensor restart did not open a new protected shell in PC Health Center.");
                    File.WriteAllText(Path.Combine(directory, "sensor-restart-passed.json"), json.Serialize(new { passed=true, previousPid=before["pid"], pid=Process.GetCurrentProcess().Id, view=mode.View, sensorInstallerExecuted=false }));
                }
                if (arguments.Contains("--christmas-first-smoke") && !arguments.Contains("--simple-splash") && !arguments.Contains("--honey-stall-smoke"))
                {
                    await WaitV3Async("document.getElementById('bootHoneyFrame')?.contentWindow?.TaC9HoneySplash?.state.time>=2.8 && window.TaC9Splash.state.handoff===null", 40000);
                    await CaptureV3Async(directory, "christmas-gift-room-and-sleigh.png");
                    VerifyChristmasHandoffFrame(Path.Combine(directory, "christmas-gift-room-and-sleigh.png"));
                }
                await WaitV3Async("window.TaC9Splash?.state.handoff !== null", 40000);
                if (await browser.CoreWebView2.ExecuteScriptAsync("Boolean(window.TaC9Splash.state.workspacePainted && window.TaC9Splash.state.workspacePaintedAt <= window.TaC9Splash.state.handoff)") != "true")
                    throw new Exception("The workspace was not painted before the splash fade.");
                await CaptureV3Async(directory, "honey-crossfade-start.png");
                await Task.Delay(200);
                await CaptureV3Async(directory, "honey-crossfade-middle.png");
                if (arguments.Contains("--christmas-first-smoke") || arguments.Contains("--christmas-returning-smoke"))
                    VerifyChristmasHandoffFrame(Path.Combine(directory, "honey-crossfade-middle.png"));
                if (!arguments.Contains("--honey-stall-smoke") && !arguments.Contains("--simple-splash"))
                {
                    await WaitV3Async("Boolean(window.tac9V3Audit?.glassHitTest)", 5000);
                    if (await browser.CoreWebView2.ExecuteScriptAsync("(()=>{const hit=window.tac9V3Audit.glassHitTest;return hit.homeReached&&hit.workspaceInteractive&&(hit.theme==='christmas'?hit.holidayFilm:hit.glassPresent)})()") != "true")
                        throw new Exception("The startup scene did not reveal an interactive Home control. " + await browser.CoreWebView2.ExecuteScriptAsync("window.tac9V3Audit.glassHitTest"));
                }
                await WaitV3Async("!document.querySelector('#bootSplash')", 40000);
                await VerifyStartupRiskAsync(directory);
                if (!RequiresSuiteLicense) await VerifyFreeEditionAsync(directory);
                if (arguments.Contains("--christmas-returning-smoke"))
                {
                    if (await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9GiftState.claimed && window.TaC9GiftState.savedGift==='claret' && !window.TaC9GiftState.selectedThisLaunch && document.querySelector('#christmasGift').hidden") != "true")
                        throw new Exception("A returning customer did not enter Home with their previous claim saved.");
                    await VerifySavedChristmasTicketAsync();
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#notificationsButton').click()");
                    await WaitV3Async("!document.querySelector('#christmasGift').hidden && document.querySelector('[data-gift-claim]').hidden && !document.querySelector('#christmasGift .gift-redemption').hidden", 3000);
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-gift-dismiss]').click()");
                    await VerifyNvidiaNoticeAsync(directory);
                }
                if (arguments.Contains("--christmas-first-smoke"))
                {
                    await WaitV3Async("window.TaC9GiftState.savedGift===window.tac9V3Audit.expectedGift && window.tac9V3Audit.giftDelivery.gift===window.tac9V3Audit.expectedGift && !document.querySelector('#christmasGift').hidden && !document.querySelector('[data-gift-claim]').disabled", 9000);
                    if (await browser.CoreWebView2.ExecuteScriptAsync("window.tac9V3Audit.giftDelivery.arrived && !window.tac9V3Audit.giftDelivery.overlap && !document.querySelector('#bootSplash,.christmas-sleigh-flight,.santa-ticket-flight')") != "true")
                        throw new Exception("The Home coupon appeared before the Christmas delivery finished.");
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-gift-claim]').click()");
                    if (await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9GiftState.claimed && !document.querySelector('#bootSplash,#christmasClaimCelebration') && !document.querySelector('#christmasGift .gift-redemption').hidden") != "true")
                        throw new Exception("Claiming the coupon should reveal the code immediately on Home.");
                    if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#christmasGift code').textContent==='QA SAMPLE - NOT REDEEMABLE' && document.querySelector('#christmasGift a').hostname==='discord.gg'") != "true")
                        throw new Exception("The selected gift did not produce its redeemable coupon.");
                    await CaptureV3Async(directory, "christmas-saved-coupon.png");
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-gift-dismiss]').click()");
                    await VerifySavedChristmasTicketAsync();
                }
                if ((arguments.Contains("--honey-stall-smoke") || arguments.Contains("--simple-splash")) &&
                    await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9Splash.state.failed") != "true")
                    throw new Exception("The compatible startup fallback was not exercised.");
                if (!arguments.Contains("--honey-stall-smoke") && !arguments.Contains("--simple-splash") &&
                    await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9Splash.state.failed") != "false")
                    throw new Exception("Healthy startup unexpectedly required the static fallback.");
                await WaitV3Async("window.TaC9Core?.nativeRuntime===true", 5000);
                if (arguments.Contains("--free-workspaces-smoke"))
                    await AuditFreeWorkspacesAsync(directory);
                else if (arguments.Contains("--gaming-session-smoke"))
                {
                    await AuditV3GamingNetworkAsync(directory);
                    return;
                }
                await WaitV3Async("document.title.endsWith(' V3') && document.querySelector('#runtimeVersion').textContent.includes('V3 Runtime " + new Version(RuntimeVersion).ToString(3) + "')", 5000);
                await WaitV3Async("document.querySelector('#topBuildVersion')?.textContent === '" + RuntimeVersion + "' && !document.querySelector('#topBuildVersion').hidden", 5000);
                if (await browser.CoreWebView2.ExecuteScriptAsync("Boolean(document.querySelector('[src*=\"visual-preview.js\"],.visual-preview-controls'))") != "false")
                    throw new Exception("Preview-only controls remain in the production UI.");
                var audit = json.Deserialize<Dictionary<string, object>>(await browser.CoreWebView2.ExecuteScriptAsync("window.tac9V3Audit"));
                if (Convert.ToInt32(audit["invalid"]) != 0 || !Convert.ToBoolean(audit["assembly"]) || !Convert.ToBoolean(audit["outro"]))
                    throw new Exception("The production splash or progress visibility failed verification.");
                if (arguments.Contains("--honey-delay-smoke") && (Convert.ToInt32(audit["waitingMotionFrames"]) < 20 || Convert.ToInt32(audit["idleCycles"]) < 1))
                    throw new Exception("The delayed native startup did not retain moving globe playback.");
                if (Convert.ToInt32(audit["fastBeforeReady"]) != 0)
                    throw new Exception("The fast-spin sequence started before native preparation finished.");
                var screens = new[] { "home", "suite", "repair", "gpu", "installer", "mw4-network", "app-updater", "cleanup", "debloat", "islc", "health", "socials" };
                foreach (string screen in screens)
                {
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('.nav-button[data-view=\"" + screen + "\"]').click()");
                    await WaitV3Async("document.querySelector('.view.active')?.dataset.screen==='" + screen + "'", 5000);
                    await Task.Delay(450);
                    if (screen == "suite")
                    {
                        await AuditV3OptimizationSourceAsync(directory);
                        if (!RequiresSuiteLicense && !arguments.Contains("--free-workspaces-smoke"))
                        {
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-screen=suite] [data-workspace=personal-tweaks]').click()");
                            await VerifyIndividualTweakWarningAsync(directory);
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBack').click()");
                            await WaitV3Async("document.getElementById('workspaceLayer').hidden", 3000);
                        }
                    }
                    if (screen == "repair")
                    {
                        string expectedPage = repairMode == "standard" ? "repairChanges" : "repairDiagnostics";
                        string pageMode = await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-screen=repair]').dataset.repairMode");
                        string pageId = await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('.repair-main .stage-track:not([hidden])')?.id");
                        if (pageMode != json.Serialize(repairMode) || pageId != json.Serialize(expectedPage))
                            throw new Exception("Windows Repair did not reflect native OS detection.");
                        if (new[] { "dismCheck", "dismScan", "sfcVerify" }.Any(k => OperationRoute.Resolve(k) == null))
                            throw new Exception("Missing diagnostic route.");
                        File.WriteAllText(Path.Combine(directory, "repair-mode.json"), json.Serialize(new { mode = repairMode, page = expectedPage }));
                    }
                    if (screen == "cleanup") await AuditV3CleanupAsync(directory);
                    if (screen == "app-updater") await AuditV3AppUpdaterAsync(directory);
                    if (screen == "health")
                    {
                        await WaitV3Async("document.querySelector('#healthCenterFrame')?.contentDocument?.querySelector('[data-tab=thermals]')", 10000);
                        if (arguments.Contains("--expect-clock-sections"))
                        {
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('.trend-panel').scrollIntoView({block:'end'})");
                            await Task.Delay(600);
                            string chartAudit = await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                              const d=document.querySelector('#healthCenterFrame').contentDocument;
                              const c=d.querySelector('#overviewChart').getBoundingClientRect(), p=d.querySelector('.trend-panel').getBoundingClientRect(), f=d.querySelector('.view-footer').getBoundingClientRect();
                              return c.height>150 && c.bottom<=p.bottom-2 && c.bottom<=f.top;
                            })()");
                            if (chartAudit != "true") throw new Exception("Live health trend is clipped by its panel or footer.");
                            await CaptureV3Async(directory, "v3-trend-clearance.png");
                        }
                        await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('[data-tab=thermals]').click()");
                        await WaitV3Async("document.querySelector('#healthCenterFrame')?.contentDocument?.querySelector('#healthSourceTitle')?.textContent.includes('VERIFIED LIVE SOURCES')", 30000);
                        if (arguments.Contains("--expect-hotspot"))
                        {
                            await WaitV3Async("document.querySelector('#healthCenterFrame')?.contentDocument?.querySelector('#thermalHotspotState')?.textContent.includes('DELTA')", 15000);
                            for (int refresh = 0; refresh < 3; refresh++)
                            {
                                await RunHealthQueryAsync("healthSnapshot", null, false);
                                await Task.Delay(700);
                                if (!cpuTelemetry.Read().GpuHotspotC.HasValue) throw new Exception("A health refresh disrupted the live hotspot reader.");
                            }
                        }
                        await Task.Delay(1000);
                        if (arguments.Contains("--expect-expanded-sensors"))
                        {
                            await WaitV3Async("document.querySelector('#healthCenterFrame')?.contentDocument?.querySelectorAll('#healthSensorTable [data-health-sensor-key]').length>9 && document.querySelector('#healthCenterFrame')?.contentDocument?.querySelectorAll('#healthVoltageTable [data-health-sensor-key]').length>0", 10000);
                            File.WriteAllText(Path.Combine(directory, "v3-expanded-sensor-tables.json"), await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                              const d=document.querySelector('#healthCenterFrame').contentDocument;
                              return {thermals:d.querySelector('#healthSensorTable').innerText,voltages:d.querySelector('#healthVoltageTable').innerText,
                                thermalCount:d.querySelectorAll('#healthSensorTable [data-health-sensor-key]').length,
                                voltageCount:d.querySelectorAll('#healthVoltageTable [data-health-sensor-key]').length};
                            })()"));
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#healthSensorTable').closest('section').scrollIntoView()");
                            await Task.Delay(500);
                            await CaptureV3Async(directory, "v3-expanded-thermals.png");
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#healthVoltageTable').closest('section').scrollIntoView()");
                            await Task.Delay(500);
                            await CaptureV3Async(directory, "v3-expanded-voltages.png");
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#healthVoltageTable').lastElementChild.scrollIntoView({block:'end'})");
                            await Task.Delay(500);
                            await CaptureV3Async(directory, "v3-expanded-gpu-voltages.png");
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('[data-tab=thermals]').scrollIntoView()");
                            await Task.Delay(300);
                        }
                        if (arguments.Contains("--expect-power-sensors"))
                        {
                            await WaitV3Async("document.querySelector('#healthCenterFrame')?.contentDocument?.querySelectorAll('#healthPowerTable [data-health-sensor-key]').length>0", 10000);
                            File.WriteAllText(Path.Combine(directory, "v3-power-sensor-tables.json"), await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                              const d=document.querySelector('#healthCenterFrame').contentDocument;
                              return {power:d.querySelector('#healthPowerTable').innerText,powerCount:d.querySelectorAll('#healthPowerTable [data-health-sensor-key]').length};
                            })()"));
                            foreach (string device in new[] { "cpu", "gpu", "memory", "motherboard", "storage", "all" })
                            {
                                await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('[data-sensor-device=" + device + "]').click()");
                                await Task.Delay(500);
                                string auditScript = @"(() => {
                                  const d=document.querySelector('#healthCenterFrame').contentDocument;
                                  const counts=['healthSensorTable','healthVoltageTable','healthPowerTable'].map(id=>d.querySelectorAll('#'+id+' [data-health-sensor-key]').length);
                                  const headers=['healthSensorTable','healthVoltageTable','healthPowerTable'].every(id=>d.querySelector('#'+id+' .table-head').innerText.includes('AVERAGE'));
                                  return headers && counts.some(n=>n>0) && d.querySelector('[data-sensor-device=" + device + @"]').getAttribute('aria-pressed')==='true';
                                })()";
                                if (await browser.CoreWebView2.ExecuteScriptAsync(auditScript) != "true") throw new Exception("Sensor device filter or average header failed: " + device);
                                await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('.sensor-device-toolbar').scrollIntoView({block:'center'})");
                                await Task.Delay(300);
                                await CaptureV3Async(directory, "v3-sensor-filter-" + device + ".png");
                                if (arguments.Contains("--expect-vcore-ram") && (device == "cpu" || device == "memory"))
                                {
                                    string focusedAudit = @"(() => {
                                      const d=document.querySelector('#healthCenterFrame').contentDocument;
                                      const rows=[...d.querySelectorAll('#healthVoltageTable [data-health-sensor-key]')];
                                      if ('" + device + @"'==='cpu') return rows[0]?.firstElementChild.textContent==='CPU Vcore' && rows[0].querySelector('b').textContent!=='--' && rows.some(r=>r.innerText.includes('VID'));
                                      return !d.querySelector('#healthMemoryActivityPanel').hidden &&
                                        d.querySelectorAll('#healthMemoryActivityTable [data-health-sensor-key]').length>=6 &&
                                        d.querySelector('#healthMemoryActivityTable .table-head').innerText.includes('AVERAGE') &&
                                        rows.some(r=>r.firstElementChild.textContent==='CPU memory-controller I/O (VDDIO)' && r.querySelector('b').textContent!=='--');
                                    })()";
                                    if (await browser.CoreWebView2.ExecuteScriptAsync(focusedAudit) != "true") throw new Exception("Vcore or memory coverage failed: " + device);
                                    File.WriteAllText(Path.Combine(directory, "v3-vcore-ram-" + device + ".json"), await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                                      const d=document.querySelector('#healthCenterFrame').contentDocument;
                                      return {voltages:d.querySelector('#healthVoltageTable').innerText,activity:d.querySelector('#healthMemoryActivityTable').innerText,thermals:d.querySelector('#healthSensorTable').innerText,power:d.querySelector('#healthPowerTable').innerText};
                                    })()"));
                                    string table = device == "cpu" ? "healthVoltageTable" : "healthMemoryActivityTable";
                                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#" + table + "').closest('section').scrollIntoView({block:'start'})");
                                    await Task.Delay(300);
                                    await CaptureV3Async(directory, "v3-vcore-ram-" + device + ".png");
                                    if (device == "memory")
                                    {
                                        await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#healthVoltageTable').closest('section').scrollIntoView({block:'center'})");
                                        await Task.Delay(300);
                                        await CaptureV3Async(directory, "v3-ram-voltage.png");
                                    }
                                }
                                if (device == "cpu" || device == "gpu")
                                {
                                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('#healthPowerTable').closest('section').scrollIntoView({block:'center'})");
                                    await Task.Delay(300);
                                    await CaptureV3Async(directory, "v3-power-" + device + ".png");
                                }
                            }
                            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('[data-tab=thermals]').scrollIntoView()");
                            await Task.Delay(300);
                        }
                        if (arguments.Contains("--expect-clock-sections"))
                        {
                            foreach (string kind in new[] { "clocks", "utilization", "cooling", "current", "data-rates", "memory" })
                            {
                                string device = kind == "clocks" ? "cpu" : "all";
                                await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                                  const d=document.querySelector('#healthCenterFrame').contentDocument;
                                  d.querySelector('[data-sensor-device=" + device + @"]').click();
                                  const s=d.querySelector('#sensorKind'); s.value='" + kind + @"'; s.dispatchEvent(new d.defaultView.Event('change',{bubbles:true}));
                                })()");
                                await Task.Delay(350);
                                string auditScript = @"(() => {
                                  const d=document.querySelector('#healthCenterFrame').contentDocument;
                                  const panels=[...d.querySelectorAll('.sensor-table-panel')].filter(p=>!p.hidden);
                                  return panels.length>0 && panels.every(p=>p.querySelectorAll('[data-health-sensor-key]').length>0 && p.querySelector('.table-head').innerText.includes('AVERAGE')) &&
                                    ('" + kind + @"'!=='clocks' || d.querySelector('#healthClockTable').innerText.includes('Effective'));
                                })()";
                                if (await browser.CoreWebView2.ExecuteScriptAsync(auditScript) != "true") throw new Exception("Extended sensor section failed: " + kind);
                                File.WriteAllText(Path.Combine(directory, "v3-section-" + kind + ".json"), await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                                  const d=document.querySelector('#healthCenterFrame').contentDocument;
                                  return [...d.querySelectorAll('.sensor-table-panel')].filter(p=>!p.hidden).map(p=>({table:p.querySelector('.thermal-table').id,rows:p.querySelectorAll('[data-health-sensor-key]').length,text:p.innerText}));
                                })()"));
                                await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#healthCenterFrame').contentDocument.querySelector('.sensor-device-toolbar').scrollIntoView({block:'start'})");
                                await Task.Delay(300);
                                await CaptureV3Async(directory, "v3-section-" + kind + ".png");
                            }
                            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                              const d=document.querySelector('#healthCenterFrame').contentDocument;
                              const s=d.querySelector('#sensorKind'); s.value='all'; s.dispatchEvent(new d.defaultView.Event('change',{bubbles:true}));
                              d.querySelector('[data-tab=thermals]').scrollIntoView();
                            })()");
                        }
                        await CaptureV3Async(directory, "v3-live-hotspot.png");
                        File.WriteAllText(Path.Combine(directory, "v3-live-hotspot.json"), await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                          const d=document.querySelector('#healthCenterFrame').contentDocument;
                          return {hotspot:d.querySelector('#thermalHotspot').textContent,state:d.querySelector('#thermalHotspotState').textContent,sensors:d.querySelector('#healthSensorTable').innerText};
                        })()"));
                    }
                    await CaptureV3Async(directory, "v3-" + screen + ".png");
                }
                if (arguments.Contains("--expect-customer-layout")) await AuditV3CustomerLayoutAsync(directory, screens);
                if (!OperationRoute.Resolve("cod").Free || !OperationRoute.Resolve("socialDiscord").Free || OperationRoute.Resolve("x3d") != null)
                    throw new Exception("Free-access or removed-tester route policy changed.");
                string[] queryKeys = { "windowsCatalog", "windowsServices", "windowsRegistry", "windowsPersonal", "windowsValorantCheck", "windowsCleanupScan", "appUpdaterScan", "appUpdaterExclusions", "gpuState", "islcState", "debloatApps", "codState" };
                if (queryKeys.Any(key => OperationRoute.ResolveQuery(key) == null)) throw new Exception("A production query route is missing.");
                if (OperationRoute.Resolve("windowsCleanupSelected") == null || OperationRoute.Resolve("windowsCleanupOpenFolder") == null)
                    throw new Exception("A cleanup action route is missing.");
                if (new[] { "appUpdaterApply", "appUpdaterSetup", "appUpdaterOpenLogs" }.Any(key => OperationRoute.Resolve(key) == null))
                    throw new Exception("An App Updater action route is missing.");
                if (RequiresSuiteLicense)
                {
                    await VerifyLicensedEditionAsync(directory);
                }
                string errors = await browser.CoreWebView2.ExecuteScriptAsync("JSON.stringify(window.tac9V3Audit.errors)");
                if (errors != "\"[]\"") throw new Exception("Production UI errors: " + errors);
                // Window controls must work from either a maximized or restored desktop window.
                var originalState = WindowState;
                if (WindowState != WindowState.Maximized)
                {
                    HandleWindowCommand("maximize");
                    await Task.Delay(300);
                    if (WindowState != WindowState.Maximized) throw new Exception("Maximize failed from " + originalState + "; current state: " + WindowState);
                }
                HandleWindowCommand("maximize");
                await Task.Delay(300);
                if (WindowState != WindowState.Normal) throw new Exception("Windowed restore failed from Maximized; current state: " + WindowState);
                HandleWindowCommand("maximize");
                await Task.Delay(300);
                if (WindowState != WindowState.Maximized) throw new Exception("Full-screen restore failed.");
                File.WriteAllText(Path.Combine(directory, "v3-smoke-passed.json"), json.Serialize(new {
                    passed=true, edition="V3", version=RuntimeVersion, nativeRuntime=true, firstVisibleMs=firstVisibleMs,
                    startupCloaked=startupCloaked, firstFrameVerified=firstFrameVerified, paintedWorkspaceBeforeCrossfade=true,
                    expandedSensorsVerified=arguments.Contains("--expect-expanded-sensors"),
                    powerAveragesAndDeviceFiltersVerified=arguments.Contains("--expect-power-sensors"),
                    vcoreAndRamCoverageVerified=arguments.Contains("--expect-vcore-ram"),
                    extendedSectionsAndTrendClearanceVerified=arguments.Contains("--expect-clock-sections"),
                    customer1080AndScaledLayoutVerified=arguments.Contains("--expect-customer-layout"),
                    sensorInstallerExecuted=false,
                    screens=screens, audit=audit, nativeMessages=smokeMessages, queryRoutes=queryKeys,
                    freeEditionVerified=!RequiresSuiteLicense, licenseGatewayVerified=RequiresSuiteLicense, codAndSocialsFree=true, testerRemoved=true,
                    v3BrandingVerified=true, fullScreenRestoreVerified=true,
                    maintenanceActionsExecuted=false, startupOnlineUpdateSkippedForSmoke=true
                }));
            }
            catch (Exception error)
            {
                File.WriteAllText(Path.Combine(directory, "v3-smoke-error.txt"), error.ToString());
                File.WriteAllText(Path.Combine(directory, "v3-smoke-messages.json"), json.Serialize(smokeMessages));
            }
            finally { Close(); }
        }

        private async Task VerifyFreeEditionAsync(string directory)
        {
            await WaitV3Async("document.documentElement.dataset.tac9Access==='free' && !document.querySelector('#licenseButton').getClientRects().length", 5000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#licenseButton').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#licenseOverlay').hidden") != "true" ||
                smokeMessages.Any(message => message.StartsWith("license:", StringComparison.Ordinal)))
                throw new Exception("The free edition opened the license dialog or requested a license.");
            string[] apps = { "windows", "gpu_debloat", "islc" };
            foreach (string app in apps)
            {
                string result = Path.Combine(directory, "free-access-" + app + ".txt");
                TryDelete(result);
                int exit = await RunGatewayAsync(new[] { "premium-license-check", "license-app", app, "result-file", result }, null);
                if (exit != 0 || !File.Exists(result) || File.ReadAllText(result).Trim() != "FREE")
                    throw new Exception("The packaged gateway did not grant free access to " + app + ".");
            }
            string[] queryKeys = arguments.Contains("--expect-free-engines")
                ? new[] { "windowsServices", "debloatApps", "gpuState", "islcState" }
                : new string[0];
            foreach (string key in queryKeys)
            {
                object request = key == "debloatApps" ? new { includeOther=false, includeProtected=true } : null;
                int exit = await RunEngineRouteAsync(key, OperationRoute.ResolveQuery(key), request, false, true, false);
                if (exit != 0) throw new Exception("The packaged read-only query " + key + " exited with code " + exit + ".");
            }
            File.WriteAllText(Path.Combine(directory, "free-edition-passed.json"), json.Serialize(new {
                passed=true, apps=apps, readOnlyQueries=queryKeys, licenseScreenHidden=true, maintenanceActionsExecuted=false
            }));
        }

        private async Task VerifyLicensedEditionAsync(string directory)
        {
            string statusPath = Path.Combine(directory, "license-status.txt");
            int statusExit = await RunGatewayAsync(new[] { "premium-license-status", statusPath }, null);
            string licenseStatus = File.Exists(statusPath) ? File.ReadAllText(statusPath).Trim() : "";
            if (statusExit != 0 || (licenseStatus != "SAVED" && licenseStatus != "MISSING")) throw new Exception("The real license gateway did not respond.");
            SendLicense("missing", "Enter or request a license to unlock protected tools.", null, true);
            await WaitV3Async("!document.querySelector('#licenseOverlay')?.hidden", 5000);
            await AuditV3LicenseLayoutAsync(directory);
            await CaptureV3Async(directory, "v3-license.png");
        }

        private async Task AuditV3OptimizationSourceAsync(string directory)
        {
            int start = smokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-screen=suite] [data-optimization-source=personal]').click()");
            await WaitV3Async(@"(() => {
                const source = document.querySelector('#optimizationSourceCode').textContent;
                const files = document.querySelector('#optimizationSourceFile');
                return document.querySelector('#optimizationSourceDialog').open && files.value === 'all'
                    && files.options.length > 2 && !document.querySelector('#optimizationSourceCopy').hidden
                    && ['Invoke-TaC9RpsWorker','New-TaC9ReviewedPersonalSettingsRunner',
                        'New-TaC9ReviewedPersonalRestoreRunner','Invoke-TaC9PersonalRecommendedCleanup']
                        .every(name => source.includes('function ' + name + ' '));
            })()", 15000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#optimizationSourceClose').click();document.querySelector('[data-screen=suite] [data-optimization-source=cards]').click()");
            await WaitV3Async("!document.querySelector('#optimizationSourceGroup').hidden && document.querySelector('#optimizationSourceControl option[value=\"card:17\"]') !== null", 10000);
            await browser.CoreWebView2.ExecuteScriptAsync("const sourcePicker=document.querySelector('#optimizationSourceControl');sourcePicker.value='card:18';sourcePicker.dispatchEvent(new Event('change'));");
            await WaitV3Async("!document.querySelector('#optimizationSourcePanel').hidden && /restorehealth/i.test(document.querySelector('#optimizationSourceCode').textContent) && !/scannow|function\\s+|Write-TaC9/i.test(document.querySelector('#optimizationSourceCode').textContent)", 5000);
            await CaptureV3Async(directory, "v3-optimization-source.png");
            await browser.CoreWebView2.ExecuteScriptAsync("(() => { const picker=document.querySelector('#optimizationSourceControl');picker.value='card:17';picker.dispatchEvent(new Event('change')); })()");
            await WaitV3Async(@"(() => {
                const source=document.querySelector('#optimizationSourceCode').textContent;
                return /\/ScanHealth[\s\S]+\/RestoreHealth[\s\S]+\/scannow/i.test(source)
                    && !/New-TaC9ApplySelectedScript|ProgressPath|SelectedItems/i.test(source)
                    && document.querySelector('#optimizationSourceFile').parentElement.hidden;
            })()", 5000);
            await CaptureV3Async(directory, "v3-combined-repair-source.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#optimizationSourceClose').click()");
            if (smokeMessages.Skip(start).Any(message => message.StartsWith("run:") || message.StartsWith("license:")))
                throw new Exception("Viewing Optimization source requested an operation or license.");
            File.WriteAllText(Path.Combine(directory, "v3-optimization-source.json"), json.Serialize(new {
                passed=true, personalOpened=true, completePersonalSourceOpened=true, repairSourceOpenedFromCatalog=true, combinedRepairCommandsInOrder=true, nativeActionsRequested=false
            }));
        }

        // Read-only WebView check. Continue only opens the list in this isolated smoke profile.
        private async Task VerifyIndividualTweakWarningAsync(string directory)
        {
            int start = smokeMessages.Count;
            await WaitV3Async("document.querySelector('#personalTweaksRisk[open]')", 5000);
            await WaitV3Async("document.querySelector('#workspaceBody .personal-tweak-item')", 60000);
            const string blocked = @"(() => {
                const dialog = document.querySelector('#personalTweaksRisk:modal');
                const rows = [...document.querySelectorAll('#workspaceBody .personal-tweak-item')];
                const writes = document.querySelectorAll('#workspaceBody option[data-write-action]');
                return !!dialog && dialog.textContent.includes('rstrui.exe') &&
                    !dialog.querySelector('#tweaksRiskCheck').checked && dialog.querySelector('#tweaksRiskContinue').disabled &&
                    rows.length === 34 && rows.every(row => row.querySelector('.tweak-effect')?.textContent.trim()
                        && row.querySelector('[data-settings-control=registry-values]') && row.querySelector('[data-personal-source]'))
                    && writes.length > 0 && [...writes].every(option => option.disabled);
            })()";
            if (await browser.CoreWebView2.ExecuteScriptAsync(blocked) != "true")
                throw new Exception("Individual tweaks must show the recovery notice and block changes before acknowledgment.");
            await CaptureV3Async(directory, "tweaks-risk-notice.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#tweaksRiskCheck').click()");
            await WaitV3Async("!document.querySelector('#tweaksRiskContinue').disabled && !document.querySelector('#workspaceBody option[data-write-action]:enabled')", 3000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#tweaksRiskContinue').click()");
            await WaitV3Async("!document.getElementById('personalTweaksRisk') && document.querySelector('#workspaceBody option[data-write-action]:enabled')", 5000);
            await CaptureV3Async(directory, "individual-tweaks-list.png");
            if (smokeMessages.Skip(start).Any(message => message.StartsWith("run:") || message.StartsWith("license:")))
                throw new Exception("Reviewing the Individual Tweaks notice dispatched a change.");
        }

        private async Task AuditFreeWorkspacesAsync(string directory)
        {
            await WaitV3Async("document.querySelector('.view.active')?.dataset.screen==='home' && document.querySelector('.nav-button.active')?.dataset.view==='home'", 5000);
            if (await browser.CoreWebView2.ExecuteScriptAsync("Boolean(document.querySelector('[data-screen=home] #dashboardOverview') && !document.querySelector('[data-screen=suite] #dashboardOverview') && document.querySelector('[data-screen=suite] .command-panel') && !document.querySelector('[data-screen=home] .command-panel'))") != "true")
                throw new Exception("The Home dashboard and Optimization Suite controls must open on their separate pages.");
            await WaitV3Async("!document.querySelector('#dashboardFacts').hidden && document.querySelectorAll('#dashboardFacts .dashboard-volume').length>0", 30000);
            await CaptureV3Async(directory, "dashboard-live.png");
            var counts = new Dictionary<string, int>();
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const receive=window.TaC9Native.receive;
              window.tac9CatalogProbe={};
              window.TaC9Native.receive=function(m){
                if(m.type==='query' && m.key==='windowsPersonalTweaks' && m.success && Array.isArray(m.data?.items))
                  window.tac9TweakMenuAudit=m.data.items.map(({id,state,available,canReset,canUndo}) => ({id,state,available,canReset,canUndo}));
                if(m.type==='query' && m.key==='windowsPreferences' && m.success && Array.isArray(m.data?.items))
                  window.tac9PreferenceAudit=m.data.items.map(r=>({id:r.id,category:r.category,value:r.value,
                    choices:r.options.map(o=>o.id),suggested:r.available===true?r.recommendedChoice:null,
                    matches:r.matchesRecommendation,referenceOnly:r.options.some(o=>o.id===r.recommendedChoice && o.referenceOnly===true)}));
                if(m.type==='query' && m.data?.requestId==='catalog-'+m.key)
                  window.tac9CatalogProbe[m.key]={result:m.success && Array.isArray(m.data.items)?m.data.items.length:-1,message:m.message};
                return receive.call(this,m);
              };
            })()");
            foreach (string key in new[] { "windowsPreferences", "windowsPersonalTweaks", "windowsStartupApps", "windowsScheduledTasks" })
            {
                await browser.CoreWebView2.ExecuteScriptAsync("window.TaC9Core.postNative({action:'query',key:'" + key + "',payload:{requestId:'catalog-" + key + "'}})");
                await WaitV3Async("window.tac9CatalogProbe['" + key + "'] !== undefined", 90000);
                var reply = json.Deserialize<Dictionary<string, object>>(await browser.CoreWebView2.ExecuteScriptAsync("window.tac9CatalogProbe['" + key + "']"));
                int count = Convert.ToInt32(reply["result"]);
                if (count < 0 || (key == "windowsPreferences" && count < 47) || (key == "windowsPersonalTweaks" && count < 33))
                    throw new Exception("Incomplete native catalog " + key + ": " + reply["message"] + " (" + count + ")");
                counts[key] = count;
            }
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#windowsSettingsShortcut').click()");
            await WaitV3Async("!document.querySelector('#workspaceLayer').hidden && document.querySelector('#workspaceBody .pref-row select.pref-choice')", 60000);
            await CaptureV3Async(directory, "windows-settings-live.png");
            string recommendationCheck = await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const tabs=[...document.querySelectorAll('#windowsPrefTabs [data-pref-category]')];
              const snapshot=window.tac9PreferenceAudit;
              if(snapshot.find(r=>r.id==='this-pc')?.suggested!=='off' || snapshot.find(r=>r.id==='game-mode')?.suggested!=='on')
                return 'Expected TaC9 reference choices for This PC and Game Mode';
              let count=0;
              for(const tab of tabs){
                document.querySelector('[data-pref-category='+CSS.escape(tab.dataset.prefCategory)+']').click();
                for(const expected of snapshot.filter(r=>r.category===tab.dataset.prefCategory)){
                  const row=document.querySelector('.pref-row[data-pref-id='+CSS.escape(expected.id)+']');
                  const control=row?.querySelector('[data-settings-control=value]');
                  const hint=row?.querySelector('.pref-recommendation');
                  const choice=expected.choices.includes(expected.suggested)?expected.suggested:null;
                  if(!control || (row.dataset.recommendedChoice ?? null)!==choice || Boolean(hint)!==Boolean(choice)) return 'Label or control mismatch for '+expected.id;
                  if(control.tagName!=='SELECT' || JSON.stringify([...control.options].filter(o=>!o.disabled).map(o=>o.value))!==JSON.stringify(expected.choices)) return 'Choice list mismatch for '+expected.id;
                  if(control.value!==(expected.choices.includes(expected.value)?expected.value:'')) return 'Current option mismatch for '+expected.id;
                  if(!choice) continue;
                  if(!hint.textContent.trim() || !hint.id || !(control.getAttribute('aria-describedby') || '').split(/\s+/).includes(hint.id)) return 'Inaccessible hint for '+expected.id;
                  if(typeof expected.matches!=='boolean' || hint.dataset.matches!==String(expected.matches)) return 'Reference status mismatch for '+expected.id;
                  count++;
                }
              }
              return count;
            })()");
            int recommendations;
            if (!int.TryParse(recommendationCheck, out recommendations) || recommendations < 1)
                throw new Exception("Windows Settings recommendation verification failed: " + recommendationCheck);
            counts["recommendedWindowsSettings"] = recommendations;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBack').click();document.querySelector('.nav-button[data-view=suite]').click();document.querySelector('[data-screen=suite] [data-workspace=personal-tweaks]').click()");
            await WaitV3Async("document.querySelectorAll('.personal-tweak-row').length===" + counts["windowsPersonalTweaks"], 60000);
            await VerifyIndividualTweakWarningAsync(directory);
            string tweakMenus = await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const list = document.querySelector('#workspaceBody .personal-tweak-list');
              if (!list || list.querySelector('[role=switch],input[type=range],.personal-tweak-track')) return 'Unexpected slider';
              const menus = list.querySelectorAll('select[data-personal-choice]');
              for (const item of window.tac9TweakMenuAudit) {
                const menu = list.querySelector('select[data-personal-choice='+CSS.escape(item.id)+']');
                if (!menu || menu.value !== '') return 'Missing current state for '+item.id;
                if (menu.matches(':disabled')) return 'Menu cannot be opened for '+item.id;
                const actions = [...menu.options].filter(option => option.value && !option.disabled).map(option => option.value);
                const expected = ['source'];
                if (item.available) expected.push('apply');
                if (typeof item.canReset !== 'boolean') return 'Missing reset capability for '+item.id;
                if (item.canReset) expected.push('reset');
                if (item.canUndo) expected.push('undo');
                if (actions.length !== expected.length || expected.some(action => !actions.includes(action))) return 'Wrong choices for '+item.id;
              }
              return menus.length;
            })()");
            int tweakMenuCount;
            if (!int.TryParse(tweakMenus, out tweakMenuCount) || tweakMenuCount != counts["windowsPersonalTweaks"])
                throw new Exception("Individual tweak menu verification failed: " + tweakMenus);
            counts["individualTweakMenus"] = tweakMenuCount;
            counts["clickableAppliedTweaksWithoutBackup"] = int.Parse(await browser.CoreWebView2.ExecuteScriptAsync(
                "window.tac9TweakMenuAudit.filter(item => item.available && item.state === 'Applied' && !item.canUndo).length"));
            counts["resettableTweaksWithoutBackup"] = int.Parse(await browser.CoreWebView2.ExecuteScriptAsync(
                "window.tac9TweakMenuAudit.filter(item => item.canReset && !item.canUndo).length"));
            await CaptureV3Async(directory, "individual-tweak-menus.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBody [data-settings-row=game-mode] [data-settings-control=registry-values]').click()");
            await WaitV3Async("document.querySelector('#workspaceBody details[open] pre')?.textContent.includes('GameBar')", 5000);
            await CaptureV3Async(directory, "individual-tweak-registry.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBody [data-personal-source=game-mode]').click()");
            await WaitV3Async("document.querySelector('#optimizationSourceDialog').open && [2,3].includes(document.querySelector('#optimizationSourceFile').options.length) && /AutoGameModeEnabled/i.test(document.querySelector('#optimizationSourceCode').textContent) && !/Set-TaC9RpsRegistry/i.test(document.querySelector('#optimizationSourceCode').textContent)", 5000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#optimizationSourceClose').click()");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('.personal-tweak-row').click()");
            await WaitV3Async("document.querySelector('#personalSourceCode')?.textContent.length>20", 10000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBack').click();document.querySelector('#workspaceBack').click();document.querySelector('.nav-button[data-view=home]').click()");
            counts["gamingNetworkAdapters"] = await AuditV3GamingNetworkAsync(directory);
            File.WriteAllText(Path.Combine(directory, "free-workspaces-passed.json"), json.Serialize(counts));
        }

        private async Task<int> AuditV3GamingNetworkAsync(string directory)
        {
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('.nav-button[data-view=mw4-network]').click()");
            await WaitV3Async("document.querySelector('#workspaceLayer.nic-workspace') && document.querySelector('#nicConnectionPanel dl') && (document.querySelector('#nicAdapterPicker option[value]:not([value=\"\"])') || document.querySelector('#nicAdapterPanel')?.textContent.includes('no network adapters'))", 90000);
            await WaitV3Async("document.querySelector('#nicMatchPanel')?.textContent.includes('MW4')", 10000);
            int adapterCount = int.Parse(await browser.CoreWebView2.ExecuteScriptAsync("[...document.querySelectorAll('#nicAdapterPicker option')].filter(o=>o.value).length"));
            await CaptureV3Async(directory, "gaming-network-live.png");
            if (arguments.Contains("--gaming-session-smoke"))
            {
                await WaitV3Async("document.querySelector('.nav-button[data-view=mw4-network][aria-current=page]') && document.querySelector('#nicSessionRecord:not([disabled])') && !document.querySelector('#nicAdvancedTools').open", 10000);
                if (adapterCount > 0)
                {
                    await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('nicAdvancedTools').open=true;document.getElementById('nicDriverTools').open=true;document.getElementById('nicDriverInventory').open=true");
                    await WaitV3Async("Boolean(document.querySelector('#nicDriverInventory tbody tr') || !document.querySelector('#nicDriverInventory input'))", 5000);
                    File.WriteAllText(Path.Combine(directory,"gaming-network-inventory.json"), await browser.CoreWebView2.ExecuteScriptAsync("({count:document.querySelectorAll('#nicDriverInventory tbody tr').length,summary:document.querySelector('#nicDriverInventory summary').textContent,detail:document.querySelector('#nicDriverInventory p')?.textContent})"));
                    await browser.CoreWebView2.ExecuteScriptAsync("document.getElementById('nicDriverTools').open=false;document.getElementById('nicAdvancedTools').open=false");
                }
                await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#nicSessionOptions').open=true;const hud=document.getElementById('nicSessionHud');if(hud.checked)hud.click();document.querySelector('#nicSessionOptions').open=false;document.getElementById('nicSessionRecord').click()");
                await WaitV3Async("Boolean(document.getElementById('nicSessionTime'))", 5000);
                await WaitV3Async("document.querySelector('#nicSessionPanel .nic-session-table') && document.querySelector('#nicSessionCopy') && document.querySelector('#nicSessionAdvice strong')", 145000);
                await browser.CoreWebView2.ExecuteScriptAsync("const metric=document.querySelector('#nicSessionPanel .nic-graphs select');metric.value='rtt';metric.dispatchEvent(new Event('change'))");
                await WaitV3Async("document.querySelector('#nicSessionPanel .nic-graph-plot:not([hidden]) canvas') && document.querySelectorAll('#nicSessionPanel .nic-graph-tables tbody tr').length > 0", 5000);
                await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#nicSessionPanel .nic-graphs').scrollIntoView({block:'center'})");
                await CaptureV3Async(directory, "gaming-network-measurement.png");
                File.WriteAllText(Path.Combine(directory,"gaming-network-measurement.txt"), await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#nicSessionPanel').innerText"));
            }
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#workspaceBack').click();document.querySelector('.nav-button[data-view=home]').click()");
            File.WriteAllText(Path.Combine(directory, "gaming-network-passed.json"), json.Serialize(new {adapterCount, maintenanceActionsExecuted=false}));
            return adapterCount;
        }

        private async Task AuditV3CleanupAsync(string directory)
        {
            await WaitV3Async("Boolean(window.TaC9Cleanup && document.querySelector('#cleanupScan'))", 5000);
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupClean').hidden && document.querySelector('#cleanupClean').disabled && document.querySelector('#cleanupScan').classList.contains('primary-button')") != "true")
                throw new Exception("Scan must be the primary action before the cleanup inventory is ready.");
            await CaptureV3Async(directory, "v3-cleanup-scan-first.png");
            // The smoke gateway records this query but never performs cleanup.
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              document.querySelector('#cleanupScan').click();
              window.TaC9Cleanup.handleQuery({key:'windowsCleanupScan',success:true,data:{scanId:'fixture-only',categories:[
                {id:'user-temp',label:'User temporary files',group:'recommended',tempScope:'current-contents',description:'Current temporary files and empty folders.',selectedByDefault:true,available:true,fileCount:42,directoryCount:1,bytes:125829120,paths:[]},
                {id:'windows-temp',label:'Windows temporary files',group:'recommended',tempScope:'current-contents',description:'Current temporary files and empty folders.',selectedByDefault:true,available:true,fileCount:0,directoryCount:2,bytes:0,paths:[]},
                {id:'delivery-optimization',label:'Delivery Optimization cache',group:'recommended',description:'Windows-managed cleanup, deferred during active transfers.',selectedByDefault:true,available:true,fileCount:0,bytes:0,estimateKnown:false,paths:[]},
                {id:'tac9-setup',label:'TaC9 setup and recovery files',group:'recommended',description:'One verified completed update package. The installed Suite, saved rollback copy and recovery files are preserved.',selectedByDefault:true,available:true,availabilityState:'ready',fileCount:1,directoryCount:0,bytes:8192,paths:[]},
                {id:'recycle-bin',label:'Recycle Bin',group:'recommended',description:'Empty your Windows account’s entire Recycle Bin across all drives after confirmation, including items added since scanning.',confirmKind:'recycle',selectedByDefault:true,available:true,recycleBinScope:'current-user-all-drives',itemCount:3,fileCount:0,directoryCount:0,bytes:1024,paths:[]},
                {id:'thumbnails',label:'Thumbnail cache',group:'recommended',description:'Windows rebuilds thumbnail previews.',selectedByDefault:true,available:true,fileCount:2,bytes:2048,paths:[]},
                {id:'crash-dumps',label:'Crash dumps',group:'recommended',description:'Crash dumps with no age cutoff. Files in use are skipped.',selectedByDefault:true,available:true,fileCount:3,bytes:16384,paths:[]},
                {id:'brave-cache',label:'Brave browser cache',group:'browsers',description:'Can be cleaned while Brave is open. Locked files are skipped individually.',selectedByDefault:true,available:true,availabilityState:'ready',fileCount:4,bytes:8192,paths:[]},
                {id:'partial-cache',label:'Partial cache fixture',group:'recommended',description:'Captured files from a limited scan.',selectedByDefault:true,available:true,availabilityState:'limited',limited:true,fileCount:2,bytes:1024,estimateKnown:true,reason:'Only the scanned 2 files can be cleaned. Scan again afterward.',paths:[]},
                {id:'incomplete-cache',label:'Incomplete cache fixture',group:'review',description:'No verified files captured.',selectedByDefault:true,available:false,availabilityState:'limited',limited:true,fileCount:0,bytes:0,estimateKnown:true,paths:[]},
                {id:'nvidia-shaders',label:'NVIDIA shader caches',group:'shaders',description:'Games rebuild shaders. The next launch can take longer or stutter.',confirmKind:'shader',selectedByDefault:false,available:true,fileCount:20,bytes:20971520,paths:[]},
                {id:'component-cleanup',label:'Windows component cleanup (DISM)',group:'deep',description:'Supported Windows servicing.',confirmKind:'deep',selectedByDefault:false,available:true,fileCount:0,bytes:0,estimateKnown:false,paths:[]}
              ]}});
            })()");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const rows=[...document.querySelectorAll('[data-cleanup-id]')];
              const expected=['user-temp','windows-temp','delivery-optimization','tac9-setup','thumbnails','crash-dumps','brave-cache','partial-cache','recycle-bin'];
              const selected=rows.filter(e=>e.checked).map(e=>e.dataset.cleanupId);
              const setup=rows.find(e=>e.dataset.cleanupId==='tac9-setup');
              const brave=rows.find(e=>e.dataset.cleanupId==='brave-cache');
              const partial=rows.find(e=>e.dataset.cleanupId==='partial-cache');
              const incomplete=rows.find(e=>e.dataset.cleanupId==='incomplete-cache');
              const temp=rows.find(e=>e.dataset.cleanupId==='user-temp');
              const folderOnly=rows.find(e=>e.dataset.cleanupId==='windows-temp');
              return rows.length===12 && JSON.stringify(selected)===JSON.stringify(expected) && !setup.disabled && setup.checked && /1 files/.test(setup.closest('article').textContent) && !brave.disabled && brave.checked && brave.closest('article').querySelector('[data-cleanup-availability]').textContent==='Ready' && setup.closest('article').querySelector('[data-cleanup-availability]').textContent==='Ready' && !folderOnly.disabled && folderOnly.checked && /0 files · 2 folders/.test(folderOnly.closest('article').textContent) && /0 B/.test(folderOnly.closest('article').textContent) && /42 files · 1 folder/.test(temp.closest('article').textContent) && !partial.disabled && partial.checked && partial.closest('article').querySelector('[data-cleanup-availability]').textContent==='Partial scan' && /1.0 KB/.test(partial.closest('article').textContent) && /scan again after cleanup/.test(partial.closest('article').textContent) && incomplete.disabled && !incomplete.checked && incomplete.closest('article').querySelector('[data-cleanup-availability]').textContent==='Scan incomplete' && !rows.find(e=>e.dataset.cleanupId==='nvidia-shaders').checked && !rows.find(e=>e.dataset.cleanupId==='component-cleanup').checked && !document.querySelector('#cleanupClean').disabled;
            })()") != "true") throw new Exception("Cleanup selection defaults or unavailable-category gate failed.");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const input=document.querySelector('[data-cleanup-id=recycle-bin]');
              const row=input.closest('article').textContent;
              const groupRows=[...input.closest('.cleanup-group').querySelectorAll('[data-cleanup-id]')];
              return row.includes('3 recycled items') && !/0 files|3 files/.test(row) && groupRows[groupRows.length-1].dataset.cleanupId==='recycle-bin';
            })()") != "true") throw new Exception("Whole-account Recycle Bin must show shell item counts without fabricated file counts.");
            await CaptureV3Async(directory, "v3-cleanup-scanned.png");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const clean = document.querySelector('#cleanupClean');
              return !clean.hidden && clean.classList.contains('primary-button') &&
                document.querySelector('#cleanupScan').classList.contains('secondary-button') &&
                document.querySelectorAll('details.cleanup-optional:not([open])').length === 2 &&
                !document.querySelector('.cleanup-paths[open]');
            })()") != "true") throw new Exception("Cleanup must prioritize the selected items and initially collapse technical details and optional groups.");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupClearSelection').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelectorAll('[data-cleanup-id]:checked').length===0 && document.querySelector('#cleanupClean').disabled") != "true")
                throw new Exception("Clear selection must remove all cleanup checkmarks.");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupSelectRecommended').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const selected=[...document.querySelectorAll('[data-cleanup-id]:checked')].map(e=>e.dataset.cleanupId);
              return JSON.stringify(selected)===JSON.stringify(['user-temp','windows-temp','delivery-optimization','tac9-setup','thumbnails','crash-dumps','brave-cache','partial-cache','recycle-bin']) && !document.querySelector('#cleanupClean').disabled;
            })()") != "true") throw new Exception("Recommended must restore the available cleanup preset including Recycle Bin.");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupClean').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupConfirmNotes').textContent.includes('Temp cleanup includes eligible files added or changed since the scan.')") != "true")
                throw new Exception("Cleanup confirmation must describe the current contents of the selected Temp folders.");
            if (await browser.CoreWebView2.ExecuteScriptAsync("!document.querySelector('#cleanupConfirm').hidden && document.querySelector('#cleanupConfirmNotes').textContent.includes('Permanently empty your Windows account’s entire Recycle Bin across all drives, including items added since scanning.') && !/Shader reset/i.test(document.querySelector('#cleanupConfirmNotes').textContent)") != "true")
                throw new Exception("Default Recycle Bin cleanup requires explicit whole-account confirmation including items added after scanning.");
            await CaptureV3Async(directory, "v3-cleanup-preset-confirm.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupConfirmCancel').click()");
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const e=document.querySelector('[data-cleanup-id=nvidia-shaders]');
              const group=e.closest('details.cleanup-optional');
              group.querySelector('summary').click();
              if (!group.open) return;
              e.click();
              document.querySelector('#cleanupClean').click();
            })()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("!document.querySelector('#cleanupConfirm').hidden && /permanently/i.test(document.querySelector('#cleanupConfirmNotes').textContent) && /stutter/i.test(document.querySelector('#cleanupConfirmNotes').textContent)") != "true")
                throw new Exception("Sensitive cleanup confirmation failed.");
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupConfirmItems').textContent.endsWith('Recycle Bin') && document.querySelector('.cleanup-protected').textContent.includes('does not apply to items already in the Recycle Bin')") != "true")
                throw new Exception("Recycle Bin must be listed last and excluded from the file-preservation claim.");
            await CaptureV3Async(directory, "v3-cleanup-confirm.png");
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              document.querySelector('#cleanupConfirmCancel').click();
              window.TaC9Cleanup.handleOperationResult({key:'windowsCleanupSelected',success:true,message:'Fixture report only; no files removed.',data:{Success:true,Message:'Fixture report only; no files removed.',Results:[{Id:'user-temp',Label:'User temporary files',Status:'OK',Message:'Fixture: locked and changed files retained.',DeletedFiles:39,DeletedDirectories:1,DeletedBytes:104857600,SkippedFiles:3,FailedFiles:0},{Id:'windows-temp',Label:'Windows temporary files',Status:'OK',Message:'Fixture: verified empty temporary folders removed.',DeletedFiles:0,DeletedDirectories:2,DeletedBytes:0,SkippedFiles:0,FailedFiles:0},{Id:'brave-cache',Label:'Brave browser cache',Status:'Partial',Message:'Browser stayed open; locked files retained.',DeletedFiles:0,DeletedDirectories:0,DeletedBytes:0,SkippedFiles:2,FailedFiles:0},{Id:'recycle-bin',Label:'Recycle Bin',Status:'OK',Message:'Fixture: your Windows account’s Recycle Bin is empty across all drives.',BytesMeasured:false,DeletedFiles:0,DeletedDirectories:0,DeletedBytes:0,SkippedFiles:0,FailedFiles:0}]}});
            })()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#cleanupClean').disabled && document.querySelector('#cleanupCategories').textContent.includes('39 counted files · 3 folders') && document.querySelector('#cleanupCategories').textContent.includes('0 B · 0 files · 2 folders') && document.querySelector('#cleanupCategories').textContent.includes('empty folders do not add bytes')") != "true")
                throw new Exception("Cleanup results must invalidate the scan and display measured removal.");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const row=[...document.querySelectorAll('.cleanup-result')].find(e=>e.textContent.includes('Recycle Bin'));
              return row && row.textContent.includes('Recycle Bin is empty across all drives.') && row.textContent.includes('Windows-managed cleanup') && !/3 files|3 counted files/.test(row.textContent);
            })()") != "true") throw new Exception("Native Recycle Bin result must show its verified Windows outcome without measured deletion counts.");
            await CaptureV3Async(directory, "v3-cleanup-results.png");
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              document.querySelector('#cleanupScan').click();
              window.TaC9Cleanup.handleQuery({key:'windowsCleanupScan',success:true,data:{scanId:'fixture-setup-empty',categories:[{id:'tac9-setup',label:'TaC9 setup and recovery files',group:'recommended',description:'Remove verified leftovers from a completed Suite update. The installed Suite, saved rollback copy and recovery files are preserved.',selectedByDefault:true,available:false,availabilityState:'empty',reason:'No verified completed-update leftovers. Installed Suite, rollback and recovery files are preserved.',fileCount:0,directoryCount:0,bytes:0,paths:[]}]}});
              document.querySelector('#cleanupSelectRecommended').click();
            })()");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const setup=document.querySelector('[data-cleanup-id=tac9-setup]');
              return setup.disabled && !setup.checked && setup.closest('article').querySelector('[data-cleanup-availability]').textContent==='Nothing to clean' && document.querySelector('#cleanupClean').disabled;
            })()") != "true") throw new Exception("Setup with no verified completed leftovers must be Nothing to clean and unchecked.");
            await CaptureV3Async(directory, "v3-cleanup-setup-empty.png");
            File.WriteAllText(Path.Combine(directory,"v3-cleanup-ui-passed.json"),json.Serialize(new {passed=true,scanRequired=true,requestedPresetDefaultsVerified=true,recycleDefaultOn=true,recycleWholeAccountConfirmation=true,recycleShellItemCountVisible=true,recycleNativeOutcomeUnmeasured=true,shaderAndDeepDefaultsOff=true,verifiedSetupSelectable=true,emptySetupNothingToClean=true,folderOnlySelectable=true,mixedFileFolderCountsVisible=true,deletedDirectoryCountsVisible=true,fileBytesSeparateFromDirectories=true,openBrowserSelectable=true,categoryAvailabilityVisible=true,partialBatchSelectable=true,emptyPartialBlocked=true,partialCountAndRescanVisible=true,recommendedResetVerified=true,confirmationVerified=true,staleScanCleared=true,fixtureCategoryCount=12,defaultSelectedCount=9,fixtureOnly=true,cleanupExecuted=false}));
        }

        private async Task<Dictionary<string, object>> WaitForAppUpdaterSmokePayloadAsync(string key, int start)
        {
            var timer = Stopwatch.StartNew();
            while (timer.ElapsedMilliseconds < 5000)
            {
                var message = appUpdaterSmokeMessages.Skip(start).FirstOrDefault(item => Value(item, "key") == key);
                if (message != null) return Payload(message) as Dictionary<string, object> ?? new Dictionary<string, object>();
                await Task.Delay(30);
            }
            throw new Exception("The App Updater page did not send its expected native message: " + key);
        }

        private object AppUpdaterSmokeScan(string requestId, string scanId, bool excludeSecond)
        {
            return new {
                requestId=requestId, scanId=scanId,
                preflight=new {ready=true, message="Fixture: Microsoft WinGet is ready. No installed apps are changed by this test.", setupAllowed=false, setupPlan=new string[0]},
                apps=new[] {
                    new {id="fixture-a",packageId="Fixture.Editor",name="Fixture Editor",source="winget",installedVersion="1.0",availableVersion="2.0",status="available",eligible=true,pinned=false,excluded=false,reason="Reviewed fixture update."},
                    new {id="fixture-b",packageId="Fixture.Browser",name="Fixture Browser",source="winget",installedVersion="3.0",availableVersion="4.0",status=excludeSecond?"excluded":"available",eligible=!excludeSecond,pinned=false,excluded=excludeSecond,reason="Reviewed fixture update."},
                    new {id="fixture-pinned",packageId="Fixture.Pinned",name="Fixture Pinned",source="winget",installedVersion="1.0",availableVersion="2.0",status="pinned",eligible=false,pinned=true,excluded=false,reason="The existing package pin is respected."},
                    new {id="fixture-unknown",packageId="Fixture.Unknown",name="Fixture Unknown",source="winget",installedVersion="Unknown",availableVersion="2.0",status="unknown-version",eligible=false,pinned=false,excluded=false,reason="The installed version cannot be verified."},
                    new {id="fixture-store",packageId="Fixture.Store",name="Fixture Store",source="msstore",installedVersion="1.0",availableVersion="2.0",status="store-only",eligible=false,pinned=false,excluded=false,reason="This Store package is outside supported coverage."},
                    new {id="fixture-suite",packageId="TaC9.Suite",name="TaC9 Suite",source="winget",installedVersion=RuntimeVersion,availableVersion="99.0",status="protected",eligible=false,pinned=false,excluded=false,reason="The Suite uses its existing updater."},
                    new {id="fixture-unmatched",packageId="ARP\\Machine\\X86\\FixtureGame",name="Grand Theft Auto V",source="",installedVersion="1.0.3258.0",availableVersion="",status="unsupported",eligible=false,pinned=false,excluded=false,reason="Not matched to an installed app in the official winget catalog."},
                    new {id="fixture-current",packageId="Fixture.Current",name="Fixture Current",source="winget",installedVersion="2.0",availableVersion="2.0",status="no-applicable-update",eligible=false,pinned=false,excluded=false,reason="No applicable update is offered."}
                }
            };
        }

        private async Task AuditV3AppUpdaterAsync(string directory)
        {
            await WaitV3Async("Boolean(window.TaC9AppUpdater && document.querySelector('#appUpdaterScan'))", 5000);
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterReview').disabled && document.querySelector('#appUpdaterSetup').hidden") != "true")
                throw new Exception("App Updater must require a scan before any install or setup action.");
            await CaptureV3Async(directory, "v3-app-updater-scan-first.png");

            int messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterScan').click()");
            var scanRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterScan", messageStart);
            string requestId = Value(scanRequest, "requestId");
            if (string.IsNullOrWhiteSpace(requestId)) throw new Exception("App Updater scan must have a request correlation id.");
            // These responses contain only synthetic app records. The smoke message
            // interceptor prevents query, setup, update and log-opening execution.
            SendEngineResult("query", "appUpdaterScan", true, "Synthetic inventory only.", AppUpdaterSmokeScan("stale-request", "stale-scan", false), 0);
            await Task.Delay(80);
            if (await browser.CoreWebView2.ExecuteScriptAsync("document.querySelectorAll('[data-app-update-id]').length===0 && document.querySelector('#appUpdaterScan').disabled") != "true")
                throw new Exception("App Updater accepted a stale scan response.");
            SendEngineResult("query", "appUpdaterScan", true, "Synthetic inventory only.", AppUpdaterSmokeScan(requestId, "fixture-scan-1", false), 0);
            await WaitV3Async("document.querySelectorAll('[data-app-update-id]').length===3", 5000);
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const rows=[...document.querySelectorAll('[data-app-update-id]')];
              return rows.filter(e=>!e.disabled).length===2 && rows.every(e=>!e.checked) && document.querySelector('#appUpdaterReview').disabled
                && rows.find(e=>e.dataset.appUpdateId==='fixture-pinned').disabled
                && ['fixture-unknown','fixture-store','fixture-suite','fixture-unmatched','fixture-current'].every(id=>!rows.some(e=>e.dataset.appUpdateId===id))
                && document.querySelector('#appUpdaterInventory').textContent.includes('1.0') && document.querySelector('#appUpdaterInventory').textContent.includes('2.0');
            })()") != "true") throw new Exception("App Updater must show only available targets, leave updates unselected and respect pins.");

            int messagesBeforeSearch = appUpdaterSmokeMessages.Count;
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const search=document.querySelector('#appUpdaterSearch');
              if(search.disabled || !search.getClientRects().length) return false;
              const find=q=>{search.value=q;search.dispatchEvent(new Event('input',{bubbles:true}));return [...document.querySelectorAll('[data-app-update-id]')].map(e=>e.dataset.appUpdateId);};
              const name=find('  eDiToR  '), packageId=find('FIXTURE.BROWSER'), unmatched=find('Grand Theft Auto V');
              const emptyMessage=document.querySelector('#appUpdaterInventory').textContent.includes('No updates match your search.');
              const restored=find('');
              return JSON.stringify(name)==='[""fixture-a""]' && JSON.stringify(packageId)==='[""fixture-b""]'
                && unmatched.length===0 && emptyMessage && restored.length===3;
            })()") != "true") throw new Exception("App Updater search must filter available results by name and package ID, trim the query and keep unavailable apps hidden.");
            if(appUpdaterSmokeMessages.Count != messagesBeforeSearch) throw new Exception("Searching app updates must not start another scan or update.");

            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const e=document.querySelector('[data-app-exclude-id=fixture-b]');e.checked=true;e.dispatchEvent(new Event('change',{bubbles:true}));
            })()");
            var exclusionRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterExclusions", messageStart);
            if (Value(exclusionRequest, "scanId") != "fixture-scan-1" || json.Serialize(ResultValue(exclusionRequest,"excludedIds")) != "[\"fixture-b\"]")
                throw new Exception("App Updater exclusion must identify the exact scanned row.");
            SendEngineResult("query", "appUpdaterExclusions", true, "Synthetic exclusion only.", AppUpdaterSmokeScan(Value(exclusionRequest,"requestId"), "fixture-scan-2", true), 0);
            await WaitV3Async("document.querySelector('[data-app-update-id=fixture-b]').disabled && document.querySelector('[data-app-exclude-id=fixture-b]').checked", 5000);
            await CaptureV3Async(directory, "v3-app-updater-scanned.png");

            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const e=document.querySelector('[data-app-update-id=fixture-a]');e.checked=true;e.dispatchEvent(new Event('change',{bubbles:true}));
              document.querySelector('#appUpdaterReview').click();
            })()");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const body=document.querySelector('#appUpdaterConfirmBody').textContent;
              return !document.querySelector('#appUpdaterConfirm').hidden && document.querySelector('#appUpdaterConfirmAccept').disabled
                && body.includes('Fixture.Editor') && body.includes('1.0') && body.includes('2.0') && !body.includes('Fixture.Browser');
            })()") != "true") throw new Exception("App Updater confirmation must show only the selected exact app and version, with separate consent.");
            await CaptureV3Async(directory, "v3-app-updater-review.png");
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterConfirmCancel').click()");
            if (appUpdaterSmokeMessages.Any(item => Value(item,"key") == "appUpdaterApply"))
                throw new Exception("Opening or cancelling update review must not start an update.");

            // Remove the synthetic exclusion and review two independent results.
            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const e=document.querySelector('[data-app-exclude-id=fixture-b]');e.checked=false;e.dispatchEvent(new Event('change',{bubbles:true}));
            })()");
            exclusionRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterExclusions", messageStart);
            SendEngineResult("query", "appUpdaterExclusions", true, "Synthetic exclusion only.", AppUpdaterSmokeScan(Value(exclusionRequest,"requestId"), "fixture-scan-3", false), 0);
            await WaitV3Async("!document.querySelector('[data-app-update-id=fixture-b]').disabled", 5000);
            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              for(const id of ['fixture-a','fixture-b']){const e=document.querySelector('[data-app-update-id='+id+']');e.checked=true;e.dispatchEvent(new Event('change',{bubbles:true}));}
              document.querySelector('#appUpdaterReview').click();
              const consent=document.querySelector('#appUpdaterConsent');consent.checked=true;consent.dispatchEvent(new Event('change',{bubbles:true}));
              document.querySelector('#appUpdaterConfirmAccept').click();
            })()");
            var applyRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterApply", messageStart);
            if (Value(applyRequest,"scanId") != "fixture-scan-3" || !ResultBoolean(applyRequest,"confirmUpdates",false)
                || json.Serialize(ResultValue(applyRequest,"selectedIds")) != "[\"fixture-a\",\"fixture-b\"]")
                throw new Exception("App Updater install request contains an unreviewed or missing selection.");
            SendOperation(100, 2, "Fixture complete: one app updated, one failed. No real apps changed.", true, false, "Review fixture results", "Synthetic native smoke verification only.");
            SendEngineResult("operationResult", "appUpdaterApply", false, "Fixture: one update failed.", new {
                requestId=Value(applyRequest,"requestId"),success=false,message="Fixture: one update failed.",
                results=new[] {
                    new {id="fixture-a",name="Fixture Editor",status="updated",message="Fixture update completed; restart required.",restartRequired=true,installedVersion="1.0",targetVersion="2.0",installedVersionAfter="2.0",verificationStatus="confirmed",verificationMessage="Fixture installed version was independently confirmed."},
                    new {id="fixture-b",name="Fixture Browser",status="failed",message="Fixture installer returned an error.",restartRequired=false,installedVersion="3.0",targetVersion="4.0",installedVersionAfter="3.0",verificationStatus="unchanged",verificationMessage="Fixture installed version did not change."}
                }
            }, 12);
            await WaitV3Async("!document.querySelector('#operationClose').disabled && document.querySelector('#appUpdaterInventory').textContent.includes('Fixture installer returned an error.')", 5000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#operationClose').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const text=document.querySelector('#appUpdaterInventory').textContent;
              return document.querySelector('#appUpdaterReview').disabled && text.includes('Updated') && text.includes('Failed') && text.includes('Restart Windows when convenient');
            })()") != "true") throw new Exception("App Updater must show per-app failures and restart needs, then require a fresh scan.");
            await CaptureV3Async(directory, "v3-app-updater-results.png");

            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterScan').click()");
            scanRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterScan", messageStart);
            SendEngineResult("query", "appUpdaterScan", true, "Fixture missing dependency.", new {
                requestId=Value(scanRequest,"requestId"),scanId="fixture-setup-scan",apps=new object[0],
                preflight=new {ready=false,message="Fixture: WinGet is missing.",setupAllowed=true,
                    setupPlan=new[] {"Install the official stable Microsoft App Installer package after validation.","Install only the required validated Microsoft dependencies; do not restore Microsoft Store UI."}}
            }, 0);
            await WaitV3Async("!document.querySelector('#appUpdaterSetup').hidden", 5000);
            if (appUpdaterSmokeMessages.Any(item => Value(item,"key") == "appUpdaterSetup"))
                throw new Exception("A missing WinGet preflight must not install dependencies automatically.");
            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterSetup').click()");
            if (await browser.CoreWebView2.ExecuteScriptAsync("!document.querySelector('#appUpdaterConfirm').hidden && document.querySelector('#appUpdaterConfirmAccept').disabled && document.querySelector('#appUpdaterConfirmBody').textContent.includes('Microsoft Store UI is not restored')") != "true")
                throw new Exception("WinGet setup requires its own visible plan and consent.");
            await CaptureV3Async(directory, "v3-app-updater-setup-review.png");
            await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
              const e=document.querySelector('#appUpdaterConsent');e.checked=true;e.dispatchEvent(new Event('change',{bubbles:true}));
              document.querySelector('#appUpdaterConfirmAccept').click();
            })()");
            var setupRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterSetup", messageStart);
            if (!ResultBoolean(setupRequest,"confirmSetup",false) || setupRequest.ContainsKey("selectedIds"))
                throw new Exception("WinGet setup approval must be separate from app update selection.");
            SendOperation(100, 2, "Fixture setup complete. No packages installed.", true, true, "Fixture setup finished", "Synthetic native smoke verification only.");
            SendEngineResult("operationResult", "appUpdaterSetup", true, "Fixture setup complete. Scan again.", new {requestId=Value(setupRequest,"requestId"),success=true,message="Fixture setup complete. Scan again.",results=new object[0]}, 0);
            await WaitV3Async("!document.querySelector('#operationClose').disabled && !document.querySelector('#appUpdaterScan').disabled", 5000);
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#operationClose').click()");
            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterLogs').click()");
            await WaitForAppUpdaterSmokePayloadAsync("appUpdaterOpenLogs", messageStart);

            // Leave a representative inventory visible for the common resolution audit.
            messageStart = appUpdaterSmokeMessages.Count;
            await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('#appUpdaterScan').click()");
            scanRequest = await WaitForAppUpdaterSmokePayloadAsync("appUpdaterScan", messageStart);
            SendEngineResult("query", "appUpdaterScan", true, "Synthetic inventory only.", AppUpdaterSmokeScan(Value(scanRequest,"requestId"), "fixture-final-scan", true), 0);
            await WaitV3Async("document.querySelectorAll('[data-app-update-id]').length===3", 5000);
            File.WriteAllText(Path.Combine(directory,"v3-app-updater-ui-passed.json"),json.Serialize(new {
                passed=true,scanRequired=true,staleResponseIgnored=true,updatesInitiallyUnselected=true,unsupportedAndUnknownBlocked=true,
                unavailableRowsHidden=true,currentRowsHidden=true,searchAfterScanVerified=true,searchDoesNotRunActions=true,
                pinsRespectedInUi=true,suiteManagedSeparately=true,exclusionRequestVerified=true,excludedAppDisabled=true,
                exactSelectionReviewed=true,cancelDoesNotInstall=true,explicitInstallConsent=true,perAppFailureVisible=true,
                restartRequirementVisible=true,completedSelectionInvalidated=true,separateSetupConsent=true,logsRouteVerified=true,
                fixtureOnly=true,appUpdatesExecuted=false,setupExecuted=false,requests=appUpdaterSmokeMessages
            }));
        }

        private async Task AuditV3LicenseLayoutAsync(string directory)
        {
            var results = new List<object>();
            string inspect = @"(() => {
              const body=document.querySelector('.license-body'),dialog=document.querySelector('.license-dialog');
              const bounds=body.getBoundingClientRect(),outer=dialog.getBoundingClientRect();
              const fields=[...body.querySelectorAll('input,button')].map(el=>({id:el.id,r:el.getBoundingClientRect()}));
              const clipped=fields.filter(({r})=>r.width>0&&(r.left<bounds.left-1||r.right>bounds.right+1)).map(({id})=>id);
              return {passed:body.scrollWidth<=body.clientWidth+1&&clipped.length===0&&outer.left>=-1&&outer.right<=innerWidth+1&&outer.top>=-1&&outer.bottom<=innerHeight+1,
                width:innerWidth,height:innerHeight,clientWidth:body.clientWidth,scrollWidth:body.scrollWidth,clipped:clipped};
            })()";
            // Include the opening frame after the normal workspace resize audit.
            foreach (int[] size in new[] { new[] {0,0}, new[] {1920,1080}, new[] {1536,864}, new[] {1280,720} })
            {
                if (size[0] != 0)
                {
                    WindowState = WindowState.Normal;
                    Width = size[0]; Height = size[1]; Left = 0; Top = 0;
                    await Task.Delay(350);
                }
                string audit = await browser.CoreWebView2.ExecuteScriptAsync(inspect);
                var result = json.Deserialize<Dictionary<string, object>>(audit);
                results.Add(result);
                File.WriteAllText(Path.Combine(directory, "v3-license-layout.json"), json.Serialize(results));
                if (!ResultBoolean(result, "passed", false)) throw new Exception("License dialog layout failed: " + audit);
            }
            WindowState = WindowState.Maximized;
            await Task.Delay(300);
        }

        private async Task AuditV3CustomerLayoutAsync(string directory, string[] screens)
        {
            var results = new List<object>();
            foreach (int[] size in new[] { new[] {1920,1080}, new[] {1536,864}, new[] {1280,720} })
            {
                WindowState = WindowState.Normal;
                Width = size[0]; Height = size[1]; Left = 0; Top = 0;
                await Task.Delay(350);
                foreach (string screen in screens)
                {
                    await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('.nav-button[data-view=\"" + screen + "\"]').click()");
                    await Task.Delay(350);
                    string audit = await browser.CoreWebView2.ExecuteScriptAsync(@"(() => {
                      const issues=[];
                      for(const el of document.querySelectorAll('.view.active *')) {
                        if(el.namespaceURI!=='http://www.w3.org/1999/xhtml'||el.closest('[hidden],svg,script,style')||!el.checkVisibility({checkOpacity:true,checkVisibilityCSS:true}))continue;
                        const text=[...el.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent.trim()).join(' ').trim();
                        if(!text)continue;
                        const r=el.getBoundingClientRect();if(!r.width||!r.height)continue;
                        for(let p=el;p&&!p.matches('.view');p=p.parentElement){
                          const c=getComputedStyle(p),b=p.getBoundingClientRect();
                          if(/auto|scroll/.test(c.overflowY))break;
                          if(/hidden|clip/.test(c.overflowY)&&(r.bottom>b.bottom+3||r.top<b.top-3)){
                            issues.push({text:text.slice(0,90),ancestor:p.className});break;
                          }
                        }
                      }
                      return issues;
                    })()");
                    results.Add(new { width=size[0], height=size[1], screen=screen, issues=json.DeserializeObject(audit) });
                    File.WriteAllText(Path.Combine(directory, "v3-customer-layout.json"), json.Serialize(results));
                    if (audit != "[]") throw new Exception("Customer layout clipped at " + size[0] + " / " + screen + ": " + audit);
                    if (screen == "home")
                        await CaptureV3Async(directory, "v3-dashboard-" + size[0] + ".png");
                    if (screen == "suite")
                    {
                        await browser.CoreWebView2.ExecuteScriptAsync("document.querySelector('[data-screen=suite] .score-copy').closest('.panel').scrollIntoView({block:'center'})");
                        await Task.Delay(200);
                        await CaptureV3Async(directory, "v3-system-scan-" + size[0] + ".png");
                    }
                }
            }
            WindowState = WindowState.Maximized;
            await Task.Delay(300);
        }

        private string V3SmokeDirectory()
        {
            int index = Array.IndexOf(arguments, "--smoke-report");
            string directory = index >= 0 && index + 1 < arguments.Length ? Path.GetFullPath(arguments[index + 1]) : Path.Combine(Path.GetTempPath(), "TaC9-V3-Smoke");
            Directory.CreateDirectory(directory);
            return directory;
        }
    }
}
