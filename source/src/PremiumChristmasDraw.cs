using System;
using System.Collections.Generic;
using System.IO;
using System.Management;
using System.Net;
using System.Net.Http;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace TaC9.PremiumSuite
{
    internal static class ChristmasDraw
    {
        internal const string Campaign = "christmas-2026-round-2";
        private const string Endpoint = "https://example.invalid/tac9/configure-locally";
        private const string LookupEndpoint = "https://example.invalid/tac9/configure-locally";
        private const string DrawType = "christmasGiftDraw";
        private const string LookupType = "christmasGiftLookup";
        private const int Limit = 4096;
        private static readonly Encoding Utf8 = new UTF8Encoding(false, true);
        private static readonly Lazy<HttpClient> GiftClient = new Lazy<HttpClient>(CreateGiftClient);

        internal static bool Enabled(bool smoke)
        {
#if TAC9_CHRISTMAS_PRIZE_DRAW && !TAC9_LOCAL_TEST
            return !smoke;
#else
            return false;
#endif
        }

        internal static bool IsGift(string gift) { return gift == "claret" || gift == "evergreen" || gift == "tartan"; }

        internal static Dictionary<string, object> Request(bool smoke, string gift)
        {
            if (smoke && IsGift(gift)) return Result(DrawType, "smoke");
            return Resolve(Enabled(smoke), gift, ReadDeviceToken, token => Post(token, gift),
                () => Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory));
        }

        internal static Dictionary<string, object> Lookup(bool smoke)
        {
            return ResolveLookup(smoke, ReadDeviceToken, PostJson);
        }

        internal static Dictionary<string, object> ResolveLookup(bool smoke, Func<string> identity, Func<string, string, string> post)
        {
            // Ticket recovery remains available after the draw closes. It only reads an existing result.
            if (smoke) return Unavailable(LookupType, "service");
            return ReadTicket(LookupType, identity, token => post(LookupEndpoint,
                new JavaScriptSerializer().Serialize(new { action = "lookup", campaign = Campaign, deviceToken = token })));
        }

        internal static void Prepare(bool smoke)
        {
            if (!Enabled(smoke)) return;
            ArchiveRetiredReceipt(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory));
            PrepareBoard(true, ReadDeviceToken, token => Post(token, null));
        }

        internal static bool PrepareBoard(bool enabled, Func<string> identity, Func<string, string> post)
        {
            if (!enabled) return false;
            try
            {
                var parsed = ReadResponse(identity(), post);
                object campaign, prepared;
                return parsed != null && parsed.Count == 2 && parsed.TryGetValue("campaign", out campaign) && Campaign.Equals(campaign) &&
                    parsed.TryGetValue("prepared", out prepared) && true.Equals(prepared);
            }
            catch (Exception) { return false; }
        }

        private static Dictionary<string, object> Result(string type, string status)
        {
            return new Dictionary<string, object> { { "type", type }, { "campaign", Campaign }, { "status", status } };
        }

        private static Dictionary<string, object> Unavailable(string type, string reason)
        {
            var result = Result(type, "unavailable");
            result["reason"] = reason;
            return result;
        }

        private static Dictionary<string, object> ReadResponse(string token, Func<string,string> post)
        {
            if (token == null || !Regex.IsMatch(token, @"\A[0-9a-f]{64}\z")) return null;
            string response = post(token);
            if (String.IsNullOrEmpty(response) || Utf8.GetByteCount(response) > Limit) return null;
            return new JavaScriptSerializer { MaxJsonLength = Limit, RecursionLimit = 3 }
                .Deserialize<Dictionary<string, object>>(response);
        }

        internal static Dictionary<string, object> Resolve(bool enabled, string selection, Func<string> identity,
            Func<string, string> post, Func<string> desktop)
        {
            if (!IsGift(selection)) return Unavailable(DrawType, "verification");
            if (!enabled) return Result(DrawType, "preview");
            var reply = ReadTicket(DrawType, identity, post);
            if ("ok".Equals(reply["status"]) && "free-opti".Equals(reply["prize"]))
            {
                try { reply["winnerFile"] = SaveReceipt(desktop(), (string)reply["claimCode"]); }
                catch (Exception) { reply["fileError"] = true; }
            }
            return reply;
        }

        private static Dictionary<string, object> ReadTicket(string type, Func<string> identity, Func<string, string> post)
        {
            try
            {
                var parsed = ReadResponse(identity(), post);
                object campaign, prize, code, redeemed, gift = null;
                if (parsed == null || !parsed.TryGetValue("campaign", out campaign) || !Campaign.Equals(campaign))
                    return Unavailable(type, "verification");
                if (type == LookupType)
                {
                    object found;
                    if (parsed.Count == 2 && parsed.TryGetValue("found", out found) && false.Equals(found))
                        return Result(type, "missing");
                    if (parsed.Count != 4) return Unavailable(type, "verification");
                }
                else if (!parsed.TryGetValue("gift", out gift) || !IsGift(gift as string))
                    return Unavailable(type, "verification");
                if (!parsed.TryGetValue("prize", out prize) || !parsed.TryGetValue("claimCode", out code) ||
                    !parsed.TryGetValue("redeemed", out redeemed) || !(redeemed is bool) || !(code is string))
                    return Unavailable(type, "verification");
                bool free = "free-opti".Equals(prize);
                if (!free && !"discount".Equals(prize)) return Unavailable(type, "verification");
                if (!Regex.IsMatch((string)code, free ? @"\ATAC9-R2-WIN-[0-9A-F]{32}\z" : @"\ATAC9-R2-50-[0-9A-F]{32}\z"))
                    return Unavailable(type, "verification");
                var reply = Result(type, "ok");
                if (type == DrawType) reply["gift"] = gift;
                reply["prize"] = prize;
                reply["claimCode"] = code;
                reply["redeemed"] = redeemed;
                return reply;
            }
            catch (GiftServiceException error) { return Unavailable(type, error.Reason); }
            catch (OperationCanceledException) { return Unavailable(type, "timeout"); }
            catch (HttpRequestException) { return Unavailable(type, "connection"); }
            catch (IOException) { return Unavailable(type, "connection"); }
            catch (Exception) { return Unavailable(type, "verification"); }
        }

        internal static string Payload(string token, string gift)
        {
            var data = new Dictionary<string, object> { { "campaign", Campaign }, { "deviceToken", token }, { "action", gift == null ? "prepare" : "pick" } };
            if (gift != null) data.Add("gift",gift);
            return new JavaScriptSerializer().Serialize(data);
        }

        private sealed class GiftServiceException : Exception
        {
            internal readonly string Reason;
            internal GiftServiceException(string reason) { Reason = reason; }
        }

        private static HttpClient CreateGiftClient()
        {
            var handler = new HttpClientHandler {
                AllowAutoRedirect = false, UseDefaultCredentials = false, UseCookies = false,
                MaxResponseHeadersLength = 16
            };
            // The legacy Framework host defaults to SSL3/TLS 1.0 even on Windows 11.
            // Scope modern Schannel negotiation to this client and retain OS certificate checks.
            const SslProtocols tls13 = (SslProtocols)12288;
            try { handler.SslProtocols = SslProtocols.Tls12 | tls13; }
            catch (NotSupportedException) { handler.SslProtocols = SslProtocols.Tls12; }
            catch (ArgumentException) { handler.SslProtocols = SslProtocols.Tls12; }
            return new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
        }

        private static string Post(string token, string gift)
        {
            return PostJson(Endpoint, Payload(token, gift));
        }

        private static string PostJson(string endpoint, string payload)
        {
            using (var request = new HttpRequestMessage(HttpMethod.Post, endpoint))
            using (var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(10)))
            {
                request.Headers.Accept.ParseAdd("application/json");
                request.Content = new StringContent(payload, Utf8, "application/json");
                try
                {
                    using (var response = GiftClient.Value.SendAsync(request, HttpCompletionOption.ResponseHeadersRead,
                        deadline.Token).GetAwaiter().GetResult())
                        return ReadReply(response, deadline.Token, endpoint);
                }
                catch (Exception) { deadline.Token.ThrowIfCancellationRequested(); throw; }
            }
        }

        internal static string ReadReply(HttpResponseMessage response, CancellationToken cancellation, string expectedEndpoint = Endpoint)
        {
            int status = (int)response.StatusCode;
            if (status == 429) throw new GiftServiceException("busy");
            if (status == 408 || status == 504) throw new GiftServiceException("timeout");
            if (status >= 500) throw new GiftServiceException("service");
            if (response.StatusCode != HttpStatusCode.OK || response.RequestMessage.RequestUri.AbsoluteUri != expectedEndpoint ||
                response.Content == null || response.Content.Headers.ContentType == null ||
                !String.Equals(response.Content.Headers.ContentType.MediaType, "application/json", StringComparison.OrdinalIgnoreCase) ||
                response.Content.Headers.ContentLength > Limit) return null;
            using (var stream = response.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
            using (cancellation.Register(stream.Dispose))
            using (var buffer = new MemoryStream())
            {
                var chunk = new byte[512];
                int count;
                while ((count = stream.Read(chunk, 0, chunk.Length)) > 0)
                {
                    if (buffer.Length + count > Limit) return null;
                    buffer.Write(chunk, 0, count);
                }
                cancellation.ThrowIfCancellationRequested();
                return Utf8.GetString(buffer.ToArray());
            }
        }

        internal static string Token(string firmwareUuid, string machineGuid)
        {
            Guid id;
            bool primary = ValidGuid(firmwareUuid, out id);
            if (!primary && !ValidGuid(machineGuid, out id)) return null;
            string scoped = "TaC9/gift/" + Campaign + "/" + (primary ? "smbios/" : "windows/") + id.ToString("D");
            using (var hash = SHA256.Create())
                return BitConverter.ToString(hash.ComputeHash(Utf8.GetBytes(scoped))).Replace("-", "").ToLowerInvariant();
        }

        private static bool ValidGuid(string value, out Guid id)
        {
            if (!Guid.TryParse(value, out id) || id == Guid.Empty) return false;
            string digits = id.ToString("N");
            return digits.Trim(digits[0]).Length > 0 && digits != "03000200040005000006000700080009" &&
                digits != "00020003000400050006000700080009";
        }

        private static string ReadDeviceToken()
        {
            return TokenFromQueries(ReadFirmwareUuid, ReadMachineGuid);
        }

        internal static string TokenFromQueries(Func<string> readFirmware, Func<string> readMachine)
        {
            // A failed probe needs a retry, otherwise a temporary WMI outage would
            // let the same PC draw once with its OS identity and again with its firmware.
            var primary = Token(readFirmware(), null);
            return primary ?? Token(null, readMachine());
        }

        private static string ReadFirmwareUuid()
        {
            var options = new EnumerationOptions { Timeout = TimeSpan.FromSeconds(2) };
            using (var search = new ManagementObjectSearcher("root\\CIMV2", "SELECT UUID FROM Win32_ComputerSystemProduct", options))
            using (var rows = search.Get())
                foreach (ManagementObject row in rows)
                    using (row) return row["UUID"] as string;
            throw new InvalidOperationException("Windows did not return a firmware record.");
        }

        private static string ReadMachineGuid()
        {
            using (var local = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
            using (var key = local.OpenSubKey(@"SOFTWARE\Microsoft\Cryptography", false))
                return key == null ? null : key.GetValue("MachineGuid") as string;
        }

        private static bool MatchesReceipt(string path, string text)
        {
            try
            {
                var info = new FileInfo(path);
                return info.Exists && info.Length <= 4096 && File.ReadAllText(path, Utf8) == text;
            }
            catch (IOException) { return false; }
        }

        private static string ReceiptText(string code, string campaign)
        {
            return String.Join("\r\n", new[] {
                "TaC9 Christmas Giveaway 2026", "", "Prize: One free TaC9 OS Level 3 Opti",
                "Claim code: " + code, "Campaign: " + campaign, "",
                "To check or redeem this prize, open a private Discord support ticket and include this code.",
                "TaC9 Discord: https://discord.gg/3nrUffpVzt", ""
            });
        }

        internal static void ArchiveRetiredReceipt(string desktop)
        {
            if (String.IsNullOrWhiteSpace(desktop) || !Path.IsPathRooted(desktop)) return;
            try
            {
                string folder = Path.Combine(desktop, "TaC-_-9s Opti Folder");
                if (!Directory.Exists(folder) || (File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) return;
                string original = Path.Combine(folder, "Winner Free Opti.txt");
                var info = new FileInfo(original);
                if (!info.Exists || (info.Attributes & FileAttributes.ReparsePoint) != 0 || info.Length > 4096) return;
                string content = File.ReadAllText(original, Utf8);
                var code = Regex.Match(content, @"TAC9-GIFT-[0-9A-F]{32}");
                if (!code.Success || content != ReceiptText(code.Value, "christmas-2026")) return;
                string archive = Path.Combine(folder, "Winner Free Opti (VOID - Christmas Round 1).txt");
                if (File.Exists(archive))
                    archive = Path.Combine(folder, "Winner Free Opti (VOID - Christmas Round 1 " + Guid.NewGuid().ToString("N") + ").txt");
                File.Move(original, archive);
            }
            catch (IOException) { /* A locked receipt stays available for the next attempt. */ }
            catch (UnauthorizedAccessException) { /* The active round can still return the code in the Suite. */ }
        }

        private static string SaveReceipt(string desktop, string code)
        {
            if (String.IsNullOrWhiteSpace(desktop) || !Path.IsPathRooted(desktop) || !Directory.Exists(desktop))
                throw new DirectoryNotFoundException("Desktop is unavailable.");
            string folder = Path.Combine(desktop, "TaC-_-9s Opti Folder");
            Directory.CreateDirectory(folder);
            string file = Path.Combine(folder, "Winner Free Opti.txt");
            ArchiveRetiredReceipt(desktop);
            string text = ReceiptText(code, Campaign);
            if (MatchesReceipt(file, text)) return file;
            string temporary = Path.Combine(folder, Path.GetRandomFileName());
            bool created = false;
            try
            {
                using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    created = true;
                    var bytes = Utf8.GetBytes(text);
                    stream.Write(bytes, 0, bytes.Length);
                    stream.Flush(true);
                }
                File.Move(temporary, file);
            }
            catch (IOException) { if (!MatchesReceipt(file, text)) throw; }
            finally { if (created && File.Exists(temporary)) File.Delete(temporary); }
            return file;
        }
    }
}
