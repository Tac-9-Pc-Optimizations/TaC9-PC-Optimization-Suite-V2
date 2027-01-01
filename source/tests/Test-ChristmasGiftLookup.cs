using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using TaC9.PremiumSuite;

// Compile alongside PremiumChristmasDraw.cs with System.Management, System.Net.Http and System.Web.Extensions.
internal static class TestChristmasGiftLookup
{
    private const string Campaign = "christmas-2026-round-2";
    private const string Endpoint = "https://example.invalid/tac9/configure-locally";
    private const string Winner = "PUBLIC_SOURCE_EXAMPLE_HOLIDAY_TICKET";
    private const string Discount = "PUBLIC_SOURCE_EXAMPLE_HOLIDAY_TICKET";
    private static readonly string Token = ChristmasDraw.Token("deabcdbd-cc6a-443b-966f-d87358b72439", null);
    private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    private static int checks;

    private static void Check(bool passed, string reason)
    {
        checks++;
        if (!passed) throw new Exception(reason);
    }

    private static Dictionary<string, object> Simulate(string body, int status = 200, string uri = Endpoint,
        string mediaType = "application/json", Exception failure = null)
    {
        int attempts = 0;
        string sentUri = null, sentPayload = null;
        var result = ChristmasDraw.ResolveLookup(false, () => Token, (endpoint, payload) =>
        {
            attempts++;
            sentUri = endpoint;
            sentPayload = payload;
            if (failure != null) throw failure;
            using (var request = new HttpRequestMessage(HttpMethod.Post, uri))
            using (var response = new HttpResponseMessage((HttpStatusCode)status)
                { RequestMessage = request, Content = new StringContent(body, Encoding.UTF8, mediaType) })
                return ChristmasDraw.ReadReply(response, CancellationToken.None, endpoint);
        });
        Check(attempts == 1 && sentUri == Endpoint, "One request to lookup only, even on failure");
        var sent = Json.Deserialize<Dictionary<string, object>>(sentPayload);
        Check(sent.Count == 3 && "lookup".Equals(sent["action"]) && Campaign.Equals(sent["campaign"]) &&
            Token.Equals(sent["deviceToken"]), "Original scoped identity and no gift choice");
        Check("christmasGiftLookup".Equals(result["type"]) && Campaign.Equals(result["campaign"]),
            "Dedicated lookup reply with the verified campaign");
        return result;
    }

    private static void Unavailable(Dictionary<string, object> result, string reason)
    {
        Check(result.Count == 4 && "unavailable".Equals(result["status"]) && reason.Equals(result["reason"]),
            "Only a safe retry reason may be returned for " + reason);
    }

    public static int Main()
    {
#if TAC9_CHRISTMAS_PRIZE_DRAW && !TAC9_LOCAL_TEST
        Check(ChristmasDraw.Enabled(false), "Explicit draw build retains the original draw");
#else
        Check(!ChristmasDraw.Enabled(false), "Inactive and LocalTest builds cannot draw");
#endif
        Check(!ChristmasDraw.Enabled(true), "Smoke runs cannot draw");
        int calls = 0;
        Func<string, string, string> noPost = (uri, payload) => { calls++; return null; };
        Unavailable(ChristmasDraw.ResolveLookup(true, () => { calls++; return Token; }, noPost), "service");
        Unavailable(ChristmasDraw.ResolveLookup(false, () => null, noPost), "verification");
        Unavailable(ChristmasDraw.ResolveLookup(false, () => "invalid", noPost), "verification");
        Unavailable(ChristmasDraw.ResolveLookup(false, () => { throw new InvalidOperationException(); }, noPost), "verification");
        Check(calls == 0, "Smoke skips identity, and failed identity never posts");

        foreach (bool redeemed in new[] { true, false })
        foreach (string code in new[] { Winner, Discount })
        {
            string prize = code == Winner ? "free-opti" : "discount";
            var reply = Simulate(Json.Serialize(new { campaign = Campaign, prize, claimCode = code, redeemed }));
            Check(reply.Count == 6 && "ok".Equals(reply["status"]) && prize.Equals(reply["prize"]) &&
                code.Equals(reply["claimCode"]) && redeemed.Equals(reply["redeemed"]),
                "Return original ticket without identity, gift choice, or receipt fields");
        }

        string missing = Json.Serialize(new { campaign = Campaign, found = false });
        var none = Simulate(missing);
        Check(none.Count == 3 && "missing".Equals(none["status"]), "Only explicit, verified absence is missing");
        string valid = Json.Serialize(new { campaign = Campaign, prize = "discount", claimCode = Discount, redeemed = false });
        foreach (string invalid in new[] {
            "", "{", "null", "{}", new string(' ', 4096) + valid, valid.Replace(Campaign, "christmas-2026"),
            valid.Replace(Discount, Winner), valid.Replace(Discount, Discount.ToLowerInvariant()), valid.Replace(Discount, Discount + "0"),
            valid.Replace("discount", "free-opti"), valid.Replace("discount", "unknown"), valid.Replace("false", "0"),
            valid.Replace("false", "\"false\""), valid.Replace("}", ",\"gift\":\"tartan\"}"),
            valid.Replace("}", ",\"found\":false}"), missing.Replace("false", "\"false\""), missing.Replace("false", "true"),
            missing.Replace(Campaign, "wrong"), missing.Replace("found", "prepared"), missing.Replace("}", ",\"other\":true}")
        }) Unavailable(Simulate(invalid), "verification");
        Unavailable(Simulate(valid, uri: Endpoint.Replace("-lookup", "-draw")), "verification");
        Unavailable(Simulate(valid, mediaType: "text/plain"), "verification");
        foreach (int status in new[] { 201, 302, 400, 404, 408, 429, 500, 503, 504 })
            Unavailable(Simulate(missing, status), status == 408 || status == 504 ? "timeout" :
                status == 429 ? "busy" : status >= 500 ? "service" : "verification");
        Unavailable(Simulate(valid, failure: new IOException()), "connection");
        Unavailable(Simulate(valid, failure: new HttpRequestException()), "connection");
        Unavailable(Simulate(valid, failure: new OperationCanceledException()), "timeout");
        Console.WriteLine(Json.Serialize(new { passed = true, checks, liveRequests = 0 }));
        return 0;
    }
}
