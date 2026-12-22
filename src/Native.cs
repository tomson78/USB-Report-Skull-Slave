using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace UsbReport {
    public sealed class DeviceEvent {
        public bool Arrived; public string Id; public DateTime Time; public long Stamp;
    }
    public sealed class Watcher : NativeWindow, IDisposable {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct Filter { public int Size, Type, Reserved; public Guid Guid; public short Name; }
        [DllImport("user32.dll", EntryPoint = "RegisterDeviceNotificationW", ExactSpelling = true, SetLastError = true)]
        static extern IntPtr Register(IntPtr window, ref Filter filter, int flags);
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool UnregisterDeviceNotification(IntPtr registration);
        [DllImport("user32.dll")] static extern bool IsWindowUnicode(IntPtr window);
        readonly Queue<DeviceEvent> events = new Queue<DeviceEvent>();
        IntPtr registration;
        public string Error { get; private set; }
        public Watcher() {
            try {
                CreateHandle(new CreateParams());
                Filter f = new Filter(); f.Size = Marshal.SizeOf(typeof(Filter)); f.Type = 5;
                f.Guid = new Guid("A5DCBF10-6530-11D2-901F-00C04FB951ED");
                registration = Register(Handle, ref f, 0);
                if (registration == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            } catch { if (Handle != IntPtr.Zero) DestroyHandle(); throw; }
        }
        public static string ParseId(string path) {
            if (String.IsNullOrEmpty(path) || !path.StartsWith(@"\\?\", StringComparison.Ordinal)) return null;
            int end = path.LastIndexOf("#{", StringComparison.Ordinal);
            Guid guid;
            if (end <= 4 || !Guid.TryParse(path.Substring(end + 1), out guid)) return null;
            string[] parts = path.Substring(4, end - 4).Split('#');
            if (parts.Length != 3 || !parts[0].Equals("USB", StringComparison.OrdinalIgnoreCase) ||
                parts[1].Length == 0 || parts[2].Length == 0) return null;
            if (parts[1].IndexOf("ROOT_HUB", StringComparison.OrdinalIgnoreCase) >= 0 ||
                Regex.IsMatch(parts[1], "&MI_[0-9A-F]{2}", RegexOptions.IgnoreCase)) return null;
            return String.Join(@"\", parts).ToUpperInvariant();
        }
        public static string ReadPath(IntPtr buffer, bool unicode) {
            if (buffer == IntPtr.Zero) return null;
            int size = Marshal.ReadInt32(buffer);
            if (size < 30 || size > 65536 || Marshal.ReadInt32(buffer, 4) != 5) return null;
            int bytes = size - 28;
            if (unicode && bytes % 2 != 0) return null;
            IntPtr start = IntPtr.Add(buffer, 28);
            string path = unicode ? Marshal.PtrToStringUni(start, bytes / 2) : Marshal.PtrToStringAnsi(start, bytes);
            int zero = path.IndexOf('\0');
            return zero < 0 ? null : path.Substring(0, zero);
        }
        protected override void WndProc(ref Message message) {
            try {
                long code = message.WParam.ToInt64();
                if (message.Msg == 0x219 && (code == 0x8000 || code == 0x8004) && message.LParam != IntPtr.Zero) {
                    string id = ParseId(ReadPath(message.LParam, IsWindowUnicode(Handle)));
                    if (id != null) events.Enqueue(new DeviceEvent { Arrived = code == 0x8000,
                        Id = id, Time = DateTime.Now, Stamp = System.Diagnostics.Stopwatch.GetTimestamp() });
                }
            } catch (Exception ex) { Error = "Gerätemeldung konnte nicht gelesen werden: " + ex.Message; }
            finally { base.WndProc(ref message); }
        }
        public DeviceEvent Next() { return events.Count == 0 ? null : events.Dequeue(); }
        public void Dispose() {
            if (registration != IntPtr.Zero) { UnregisterDeviceNotification(registration); registration = IntPtr.Zero; }
            if (Handle != IntPtr.Zero) DestroyHandle();
        }
    }

    public sealed class LogEntry {
        public DateTime Time;
        public string Action, Source, Port, Name, Type, VidPid, Id;
        static string Cell(string value) {
            value = value ?? "";
            // Geräte liefern untrusted Namen: Formelauswertung in Tabellenprogrammen vermeiden.
            string trimmed = value.TrimStart();
            if (trimmed.Length > 0 && "=+-@".IndexOf(trimmed[0]) >= 0) value = "'" + value;
            return "\"" + value.Replace("\"", "\"\"") + "\"";
        }
        public string Csv() {
            string[] fields = { Time.ToString("yyyy-MM-dd HH:mm:ss.fff zzz", CultureInfo.InvariantCulture),
                Action, Source, Port, Name, Type, VidPid, Id };
            return String.Join(";", Array.ConvertAll(fields, Cell));
        }
    }

    public sealed class Journal : IDisposable {
        const string Header = "\"Zeit\";\"Aktion\";\"Quelle\";\"Port\";\"Geraet\";\"Typ\";\"VidPid\";\"ID\"";
        readonly object sync = new object();
        readonly Queue<LogEntry> pending = new Queue<LogEntry>();
        readonly AutoResetEvent signal = new AutoResetEvent(false);
        readonly Thread worker;
        readonly string directory;
        readonly int retention;
        volatile bool stopping;
        bool disposed;
        string error, recovery;
        DateTime lastCleanup = DateTime.MinValue, lastCleanupAttempt = DateTime.MinValue;
        public int Pending { get { lock (sync) return pending.Count; } }
        public string Error { get { lock (sync) return error; } }
        public string Recovery { get { lock (sync) return recovery; } }
        public Journal(string directory, int retention) {
            this.directory = directory; this.retention = retention;
            Directory.CreateDirectory(directory);
            worker = new Thread(Work); worker.IsBackground = true; worker.Name = "USB CSV Writer"; worker.Start();
        }
        public void Enqueue(LogEntry entry) {
            lock (sync) {
                if (stopping) throw new InvalidOperationException("Journal wird beendet.");
                pending.Enqueue(entry);
            }
            signal.Set();
        }
        static void Append(string path, LogEntry entry) {
            using (FileStream stream = new FileStream(path, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read)) {
                bool empty = stream.Length == 0;
                if (!empty) {
                    using (StreamReader reader = new StreamReader(stream, Encoding.UTF8, true, 1024, true)) {
                        if (reader.ReadLine() != Header) throw new IOException("CSV-Spalten passen nicht: " + path);
                    }
                }
                stream.Seek(0, SeekOrigin.End);
                using (StreamWriter writer = new StreamWriter(stream, new UTF8Encoding(true), 1024, true)) {
                    if (empty) writer.WriteLine(Header);
                    writer.WriteLine(entry.Csv());
                    writer.Flush();
                }
            }
        }
        void Cleanup() {
            DateTime today = DateTime.Today;
            if (lastCleanup == today || (DateTime.Now - lastCleanupAttempt).TotalMinutes < 1) return;
            lastCleanupAttempt = DateTime.Now;
            DateTime limit = today.AddDays(1 - retention);
            foreach (string file in Directory.GetFiles(directory, "usb_*.csv")) {
                Match match = Regex.Match(Path.GetFileName(file), @"^usb_(\d{4}-\d{2}-\d{2})\.csv$");
                DateTime date;
                if (!match.Success || !DateTime.TryParseExact(match.Groups[1].Value, "yyyy-MM-dd",
                    CultureInfo.InvariantCulture, DateTimeStyles.None, out date) || date >= limit) continue;
                bool queued = false;
                lock (sync) foreach (LogEntry row in pending) if (row.Time.Date == date) { queued = true; break; }
                if (!queued) File.Delete(file);
            }
            lastCleanup = today;
        }
        void Recover() {
            List<LogEntry> rows;
            lock (sync) rows = new List<LogEntry>(pending);
            if (rows.Count == 0) return;
            string path = Path.Combine(directory, "usb_recovery_" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff") +
                "_" + Guid.NewGuid().ToString("N") + ".csv");
            using (StreamWriter writer = new StreamWriter(path, false, new UTF8Encoding(true))) {
                writer.WriteLine(Header);
                foreach (LogEntry row in rows) writer.WriteLine(row.Csv());
            }
            lock (sync) { pending.Clear(); recovery = path; }
        }
        void Work() {
            for (;;) {
                try {
                    LogEntry entry;
                    lock (sync) entry = pending.Count == 0 ? null : pending.Peek();
                    if (entry != null) {
                        Append(Path.Combine(directory, "usb_" + entry.Time.ToString("yyyy-MM-dd") + ".csv"), entry);
                        lock (sync) { pending.Dequeue(); error = null; }
                        continue;
                    }
                    if (stopping) return;
                    Cleanup();
                    lock (sync) error = null;
                } catch (Exception ex) {
                    lock (sync) error = ex.Message;
                    if (stopping) {
                        try { Recover(); } catch (Exception recoveryError) {
                            lock (sync) error += " | Rettungsdatei: " + recoveryError.Message;
                        }
                        return;
                    }
                }
                signal.WaitOne(1000);
            }
        }
        public bool Stop(int milliseconds) {
            lock (sync) stopping = true;
            if (!disposed) signal.Set();
            return worker.Join(milliseconds);
        }
        public void Dispose() {
            if (!disposed && Stop(5000)) { signal.Dispose(); disposed = true; }
        }
    }
}
