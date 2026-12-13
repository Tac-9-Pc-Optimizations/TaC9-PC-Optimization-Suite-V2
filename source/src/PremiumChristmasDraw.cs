using System;
using System.Collections.Generic;
using System.IO;
using System.Management;
using System.Net;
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
        private const int Limit = 4096;
        private static readonly Encoding Utf8 = new UTF8Encoding(false, true);

        private static bool Enabled(bool smoke)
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
            if (smoke && IsGift(gift)) return Result("smoke");
            return Resolve(Enabled(smoke), gift, ReadDeviceToken, token => Post(token, gift),
                () => Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory));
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

        private static Dictionary<string, object> Result(string status)
        {
            return new Dictionary<string, object> { { "type", "christmasGiftDraw" }, { "campaign", Campaign }, { "status", status } };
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
            if (!IsGift(selection)) return Result("unavailable");
            if (!enabled) return Result("preview");
            try
            {
                var parsed = ReadResponse(identity(), post);
                object campaign, prize, code, redeemed, gift;
                if (parsed == null || !parsed.TryGetValue("campaign", out campaign) || !Campaign.Equals(campaign) ||
                    !parsed.TryGetValue("gift", out gift) || !IsGift(gift as string) ||
                    !parsed.TryGetValue("prize", out prize) || !parsed.TryGetValue("claimCode", out code) ||
                    !parsed.TryGetValue("redeemed", out redeemed) || !(redeemed is bool) || !(code is string))
                    return Result("unavailable");
                bool free = "free-opti".Equals(prize);
                if (!free && !"discount".Equals(prize)) return Result("unavailable");
                if (!Regex.IsMatch((string)code, free ? @"\ATAC9-R2-WIN-[0-9A-F]{32}\z" : @"\ATAC9-R2-50-[0-9A-F]{32}\z"))
                    return Result("unavailable");
                var reply = Result("ok");
                reply["gift"] = gift;
                reply["prize"] = prize;
                reply["claimCode"] = code;
                reply["redeemed"] = redeemed;
                if (free)
                {
                    try { reply["winnerFile"] = SaveReceipt(desktop(), (string)code); }
                    catch (Exception) { reply["fileError"] = true; }
                }
                return reply;
            }
            catch (Exception) { return Result("unavailable"); }
        }

        internal static string Payload(string token, string gift)
        {
            var data = new Dictionary<string, object> { { "campaign", Campaign }, { "deviceToken", token }, { "action", gift == null ? "prepare" : "pick" } };
            if (gift != null) data.Add("gift",gift);
            return new JavaScriptSerializer().Serialize(data);
        }

        private static string Post(string token, string gift)
        {
            var request = (HttpWebRequest)WebRequest.Create(Endpoint);
            request.Method = "POST";
            request.ContentType = "application/json; charset=utf-8";
            request.Accept = "application/json";
            request.AllowAutoRedirect = false;
            request.UseDefaultCredentials = false;
            request.Timeout = 8000;
            request.ReadWriteTimeout = 3000;
            request.MaximumResponseHeadersLength = 16;
            byte[] payload = Utf8.GetBytes(Payload(token, gift));
            request.ContentLength = payload.Length;
            using (new Timer(_ => request.Abort(), null, 10000, Timeout.Infinite))
            {
                using (var stream = request.GetRequestStream()) stream.Write(payload, 0, payload.Length);
                using (var response = (HttpWebResponse)request.GetResponse())
                {
                    if (response.StatusCode != HttpStatusCode.OK || response.ResponseUri.AbsoluteUri != Endpoint ||
                        !String.Equals(response.ContentType.Split(';')[0].Trim(), "application/json", StringComparison.OrdinalIgnoreCase) ||
                        response.ContentLength > Limit) return null;
                    using (var stream = response.GetResponseStream())
                    using (var buffer = new MemoryStream())
                    {
                        var chunk = new byte[512];
                        int count;
                        while ((count = stream.Read(chunk, 0, chunk.Length)) > 0)
                        {
                            if (buffer.Length + count > Limit) return null;
                            buffer.Write(chunk, 0, count);
                        }
                        return Utf8.GetString(buffer.ToArray());
                    }
                }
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
