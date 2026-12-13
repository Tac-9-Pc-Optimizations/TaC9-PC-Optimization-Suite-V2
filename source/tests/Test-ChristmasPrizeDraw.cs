using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using TaC9.PremiumSuite;

internal static class TestChristmasPrizeDraw
{
    private const string Winner = "PUBLIC_SOURCE_EXAMPLE_HOLIDAY_TICKET";
    private const string Discount = "PUBLIC_SOURCE_EXAMPLE_HOLIDAY_TICKET";
    private const string Device = "deabcdbd-cc6a-443b-966f-d87358b72439";
    private const string Machine = "d13572c1-d6bb-41fe-b987-c306a7d4e89d";
    private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    private static int checks;
    private static void Check(bool passed, string reason) { checks++; if (!passed) throw new Exception(reason); }
    private static string Raw(string kind, string code, bool redeemed)
    {
        return Json.Serialize(new { campaign = ChristmasDraw.Campaign, gift = "tartan", prize = kind, claimCode = code, redeemed });
    }
    public static int Main(string[] args)
    {
        string desktop = Path.Combine(Path.GetFullPath(args[0]), "fixture-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(desktop);
        string path = Path.Combine(desktop, "TaC-_-9s Opti Folder", "Winner Free Opti.txt");
        string token = ChristmasDraw.Token(Device, Machine);
        Func<string, Dictionary<string, object>> reply = body => ChristmasDraw.Resolve(true,"claret", () => token, key => body, () => desktop);
        Check(token.Length == 64 && token.ToLowerInvariant() == token && !token.Contains("deabcd"), "token must be scoped, lowercase, and opaque");
        Check(ChristmasDraw.Token("{" + Device.ToUpperInvariant() + "}", Machine) == token, "stable normalized UUID");
        Check(ChristmasDraw.Token(Device, null) == token, "real firmware UUID takes priority");
        Check(ChristmasDraw.Token(null, Machine) == ChristmasDraw.Token("ffffffff-ffff-ffff-ffff-ffffffffffff", Machine), "fallback for missing/invalid firmware");
        Check(ChristmasDraw.Token(null, Device) != token, "fallback UUID domain differs");
        Check(ChristmasDraw.Token("03000200-0400-0500-0006-000700080009", Machine) == ChristmasDraw.Token(null, Machine), "OEM placeholder fallback");
        Check(ChristmasDraw.Token(null, null) == null, "no identity fails closed");
        bool fallbackCalled=false;
        var probeFailure=ChristmasDraw.Resolve(true,"claret",
            ()=>ChristmasDraw.TokenFromQueries(()=>{throw new ManagementExceptionForTest();},()=>{fallbackCalled=true;return Machine;}),
            k=>{throw new Exception("Unexpected network request");},()=>desktop);
        Check("unavailable".Equals(probeFailure["status"]) && !fallbackCalled, "transient WMI failure cannot create another entrant");
        Check(ChristmasDraw.TokenFromQueries(()=>Device,()=>Machine)==token, "successful retry must use original firmware identity");
        Check(ChristmasDraw.TokenFromQueries(()=>Guid.Empty.ToString(),()=>Machine)==ChristmasDraw.Token(null,Machine), "confirmed empty firmware record may use machine identity");
        bool called = false;
        string hidden = "{\"campaign\":\"christmas-2026-round-2\",\"prepared\":true}";
        Check(ChristmasDraw.PrepareBoard(true,()=>token,k=>hidden) && !File.Exists(path), "prepare returns no prizes or receipt");
        Check(!ChristmasDraw.PrepareBoard(true,()=>token,k=>Raw("free-opti",Winner,false)) && !File.Exists(path), "prepare cannot leak or apply a winner response");
        Check(!ChristmasDraw.PrepareBoard(true,()=>token,k=>{throw new IOException();}), "interrupted prepare should leave pick available");
        Check(!ChristmasDraw.PrepareBoard(false,()=>{called=true;return token;},k=>{called=true;return hidden;}) && !called, "preview prepare never requests identity or service");
        var prepareRequest=Json.Deserialize<Dictionary<string,object>>(ChristmasDraw.Payload(token,null));
        var pickRequest=Json.Deserialize<Dictionary<string,object>>(ChristmasDraw.Payload(token,"claret"));
        Check(prepareRequest.Count==3 && "prepare".Equals(prepareRequest["action"]) && !prepareRequest.ContainsKey("gift"), "prepare request contains no choice");
        Check(pickRequest.Count==4 && "pick".Equals(pickRequest["action"]) && "claret".Equals(pickRequest["gift"]), "pick sends selected gift");
        Check("unavailable".Equals(ChristmasDraw.Resolve(true,"invalid",()=>{called=true;return token;},k=>{called=true;return null;},()=>desktop)["status"]) && !called, "invalid selection never reaches network");
        Check("unavailable".Equals(reply(hidden)["status"]) && "unavailable".Equals(reply(Raw("free-opti",Winner,false).Replace("tartan","invalid"))["status"]),
            "pick requires a validated committed gift");
        var preview = ChristmasDraw.Resolve(false,"claret", () => { called=true;return token; }, k => { called=true;return null; }, () => { called=true;return desktop; });
        Check("preview".Equals(preview["status"]) && !called && !File.Exists(path), "preview may touch neither hardware, network, nor file");
        Check("smoke".Equals(ChristmasDraw.Request(true,"claret")["status"]), "native smoke never contacts service even with production flag");
        foreach (string invalid in new[] { "{}", "{", null, Raw("free-opti","not-a-free-code",false),
            Raw("discount", "bad", false), Raw("discount", Winner, false), Raw("free-opti", Discount, false), Raw("discount","PUBLIC_SOURCE_SEASONAL_DISCOUNT_CODE",false),
            Raw("free-opti",Winner,true).Replace("christmas-2026-round-2","other-campaign"),
            Raw("free-opti",Winner,false).Replace("false","0"), new string('A',4097), "{\"error\":\"campaign_unavailable\"}" })
            Check("unavailable".Equals(reply(invalid)["status"]) && !File.Exists(path), "invalid body must not produce a draw or receipt");
        foreach (var error in new Exception[] { new IOException(), new HttpRequestException(), new OperationCanceledException() })
        {
            var failed = ChristmasDraw.Resolve(true,"claret", () => token, k => { throw error; }, () => desktop);
            Check("unavailable".Equals(failed["status"]) && (error is OperationCanceledException ? "timeout" : "connection").Equals(failed["reason"]) &&
                !failed.ContainsKey("claimCode"), "transport errors expose only a safe retry reason");
        }
        string endpoint = (string)typeof(ChristmasDraw).GetField("Endpoint", BindingFlags.NonPublic | BindingFlags.Static).GetRawConstantValue();
        foreach (int status in new[] { 302, 400, 408, 429, 500, 503, 504 })
        {
            using (var response = new HttpResponseMessage((HttpStatusCode)status) { RequestMessage = new HttpRequestMessage(HttpMethod.Post, endpoint) })
            {
                var failed = ChristmasDraw.Resolve(true,"claret", () => token, k => ChristmasDraw.ReadReply(response, CancellationToken.None), () => desktop);
                string reason = status == 408 || status == 504 ? "timeout" : status == 429 ? "busy" : status >= 500 ? "service" : "verification";
                Check("unavailable".Equals(failed["status"]) && reason.Equals(failed["reason"]) && !failed.ContainsKey("claimCode"),
                    "a non-successful HTTP response cannot award a ticket");
            }
        }
        foreach (var body in new[] { Raw("discount", Discount, false), new string('x',4097) })
        {
            using (var response = new HttpResponseMessage(HttpStatusCode.OK) { RequestMessage = new HttpRequestMessage(HttpMethod.Post, endpoint),
                Content = new StringContent(body, Encoding.UTF8, "application/json") })
            {
                var result = ChristmasDraw.Resolve(true,"claret", () => token, k => ChristmasDraw.ReadReply(response, CancellationToken.None), () => desktop);
                Check((body.Length > 4096 ? "unavailable" : "ok").Equals(result["status"]), "HTTP receipts remain size bounded");
            }
        }
        Check("discount".Equals(reply(Raw("discount",Discount,false))["prize"]) && !Directory.Exists(Path.GetDirectoryName(path)), "discount does not create winner directory or file");
        Check((bool)reply(Raw("discount",Discount,true))["redeemed"],"used discount lookups return the original ticket");
        var won = Raw("free-opti",Winner,false);
        var replies=Enumerable.Range(0,12).Select(i=>Task.Run(()=>reply(won))).ToArray();
        Task.WaitAll(replies);
        Check(replies.All(t=>t.Result.ContainsKey("winnerFile") && (string)t.Result["winnerFile"] == path), "concurrent writes must all return same complete receipt");
        Check(replies.All(t=>"tartan".Equals(t.Result["gift"])), "honor first committed choice when two windows choose different gifts");
        string receipt=File.ReadAllText(path);
        Check(receipt.Contains(Winner) && receipt.Contains("TaC9 OS Level 3 Opti") && receipt.Contains("https://discord.gg/3nrUffpVzt"), "receipt details");
        Check(!receipt.Contains(Device) && !receipt.Contains(token) && !receipt.Contains(Machine), "receipt contains no identity");
        var modified=File.GetLastWriteTimeUtc(path);reply(won);
        Check(modified==File.GetLastWriteTimeUtc(path) && File.ReadAllText(path)==receipt, "idempotent reopen");
        File.Delete(path);reply(won);Check(File.ReadAllText(path)==receipt,"recreate missing winner receipt");
        var redeemed=reply(Raw("free-opti",Winner,true));Check((bool)redeemed["redeemed"] && File.ReadAllText(path)==receipt,"one durable receipt independent of redemption");
        var failedFile=ChristmasDraw.Resolve(true,"claret",()=>token,k=>won,()=>Path.Combine(desktop,"missing-desktop"));
        Check("free-opti".Equals(failedFile["prize"]) && Winner.Equals(failedFile["claimCode"]) &&
            (bool)failedFile["fileError"] && !failedFile.ContainsKey("winnerFile"), "a file error must preserve the confirmed prize");
        string retired=receipt.Replace(ChristmasDraw.Campaign,"christmas-2026").Replace("TAC9-R2-WIN-","TAC9-GIFT-");
        File.WriteAllText(path,retired);
        reply(won);
        string archived=Path.Combine(Path.GetDirectoryName(path),"Winner Free Opti (VOID - Christmas Round 1).txt");
        Check(File.ReadAllText(archived)==retired && File.ReadAllText(path)==receipt,"archive the exact retired receipt and save the new win");
        ChristmasDraw.ArchiveRetiredReceipt(desktop);
        Check(File.ReadAllText(path)==receipt,"the current receipt survives subsequent prepares");
        File.Delete(archived);
        File.WriteAllText(path,"Personal notes");
        Check((bool)reply(won)["fileError"] && File.ReadAllText(path)=="Personal notes","unrelated user file preserved");
        File.Delete(path);reply(won);
        Check(Directory.GetFiles(Path.GetDirectoryName(path)).Length==1,"all temporary receipts cleaned");
        Console.WriteLine(Json.Serialize(new { passed=true, checks, path, liveRequests=0 }));
        return 0;
    }
    private sealed class ManagementExceptionForTest : Exception {}
}
