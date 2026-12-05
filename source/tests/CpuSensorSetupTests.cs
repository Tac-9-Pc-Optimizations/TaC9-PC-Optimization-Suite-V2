using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using TaC9.PremiumSuite;
using TaC9.X3DCoreTester;

internal static class CpuSensorSetupTests
{
    private static int count;
    private static void Check(bool condition, string name) { if (!condition) throw new Exception(name); count++; }
    private static IDictionary<string, object> Support(string state, bool admin = true)
    {
        return new Dictionary<string, object> { { "state", state }, { "canInstall", state == "missing" || state == "outdated" }, { "administrator", admin } };
    }
    private static IDictionary<string, object> Installed(bool accessible = true, string version = "2.2.0", bool installed = true)
    {
        return new Dictionary<string, object> { { "driverInstalled", installed }, { "driverAccessible", accessible }, { "driverVersion", version } };
    }
    private static int Main(string[] args)
    {
        try
        {
            Run().GetAwaiter().GetResult();
            File.WriteAllText(args[0], new JavaScriptSerializer().Serialize(new { passed=true, assertions=count, installerExecuted=false, securitySettingsChanged=false }));
            Console.WriteLine("PASS: " + count + " sensor-setup assertions. Installer and consent are mocked; no driver was installed.");
            return 0;
        }
        catch (Exception error) { Console.Error.WriteLine(error); return 1; }
    }
    private static async Task Run()
    {
        foreach (string state in new[] { "missing", "outdated" })
        {
            var flow = new CpuSensorSetupFlow();
            Check(!flow.TryAutomaticPrompt(Support(state), false, true, false), "No prompt outside health");
            Check(!flow.TryAutomaticPrompt(Support(state), true, false, false), "No startup popup");
            Check(!flow.TryAutomaticPrompt(Support(state), true, true, true), "Do not interrupt an operation");
            Check(flow.TryAutomaticPrompt(Support(state), true, true, false), "Prompt when health is ready");
            Check(!flow.TryAutomaticPrompt(Support(state), true, true, false), "No repeated popup this session");
        }
        foreach (string state in new[] { "ready", "limited", "blocked", "read-failed", "restart", "elevation" })
            Check(!new CpuSensorSetupFlow().TryAutomaticPrompt(Support(state), true, true, false), "No unnecessary installation: " + state);
        Check(!new CpuSensorSetupFlow().TryAutomaticPrompt(Support("missing", false), true, true, false), "No non-admin install");
        Check(!new CpuSensorSetupFlow().TryAutomaticPrompt(null, true, true, false), "No install with unknown state");
        var manual = new CpuSensorSetupFlow();
        int installs = 0, verifications = 0;
        var declined = await manual.RunAsync(() => false, () => { installs++; return Task.FromResult(0); }, () => { verifications++; return Installed(); });
        Check(declined.Declined && !declined.Success && installs == 0 && verifications == 0 && !manual.Busy, "No consent means no install or restart");
        Check(!manual.TryAutomaticPrompt(Support("missing"), true, true, false), "Manual decline must not be followed by an automatic prompt");
        var success = await manual.RunAsync(() => true, () => { installs++; return Task.FromResult(0); }, () => { verifications++; return Installed(); });
        Check(success.Success && !success.WindowsRestart && installs == 1 && verifications == 1 && !manual.Busy, "Manual retry after decline succeeds");
        var reboot = await manual.RunAsync(() => true, () => Task.FromResult(3010), () => Installed(false));
        Check(reboot.Success && reboot.WindowsRestart, "3010 requires manual Windows restart, not app-only restart");
        foreach (int code in new[] { 1, 5, 1603, 1618, 1641 })
        {
            var result = await manual.RunAsync(() => true, () => Task.FromResult(code), () => { throw new Exception("Must not verify failed install"); });
            Check(!result.Success && result.Message.Contains(code.ToString()) && !manual.Busy, "Installer failure " + code);
        }
        foreach (var status in new[] { Installed(false), Installed(true, "2.1.0"), Installed(true, null), Installed(true, "unknown"), Installed(true, "2.2.0", false) })
        {
            var result = await manual.RunAsync(() => true, () => Task.FromResult(0), () => status);
            Check(!result.Success && !result.WindowsRestart && !manual.Busy, "Failed post-install verification does not trigger restart");
        }
        var newer = await manual.RunAsync(() => true, () => Task.FromResult(0), () => Installed(true, "2.3.0"));
        Check(newer.Success, "Accept verified newer driver");
        var signature = await manual.RunAsync(() => true, () => { throw new InvalidDataException("Signature verification failed"); }, () => { throw new Exception("Must not verify after signature failure"); });
        Check(!signature.Success && signature.Message.Contains("Signature") && !manual.Busy, "Integrity rejection stays failed");
        var verifyFailure = await manual.RunAsync(() => true, () => Task.FromResult(0), () => { throw new IOException("Verification read failed"); });
        Check(!verifyFailure.Success && !manual.Busy, "Verification exceptions do not strand busy state");
        var confirmFailure = await manual.RunAsync(() => { throw new Exception("Dialog unavailable"); }, () => { throw new Exception("Must not install"); }, () => Installed());
        Check(!confirmFailure.Success && !manual.Busy, "Consent failure never installs");
        var pending = new TaskCompletionSource<int>();
        Task<CpuSensorSetupResult> first = manual.RunAsync(() => true, () => pending.Task, () => Installed());
        Check(manual.Busy, "Flow stays busy while installer runs");
        Check(!manual.TryAutomaticPrompt(Support("missing"), true, true, false), "No popup while busy");
        var second = await manual.RunAsync(() => { throw new Exception("Duplicate prompt"); }, () => Task.FromResult(0), () => Installed());
        Check(!second.Success && manual.Busy, "Reentrant install rejected without clearing active busy state");
        pending.SetResult(0);
        Check((await first).Success && !manual.Busy, "First install completes after rejected duplicate");
        Check(new CpuSensorSetupFlow().TryAutomaticPrompt(Support("missing"), true, true, false), "New session can offer setup again");
    }
}
