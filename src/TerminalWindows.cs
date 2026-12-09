using System;
using System.Collections.Generic;
using System.Text;

namespace GaeKai
{
    internal enum TerminalKind
    {
        None,          // ไม่ใช่ Terminal
        WindowsShell,  // cmd, PowerShell
        UnixShell      // bash (Git Bash, WSL, ssh)
    }

    /// <summary>
    /// ตรวจว่าหน้าต่างที่ใช้อยู่เป็น Terminal หรือไม่
    /// ใน Terminal ปุ่ม Ctrl + C คือหยุดคำสั่งที่กำลังรัน (ถ้าไม่ได้คลุมข้อความ) จึงต้องคัดลอกด้วย Ctrl + Insert
    /// และวางด้วย Shift + Insert แทน ซึ่งทุกโปรแกรมในรายการนี้ใช้ได้ และไม่หยุดคำสั่งแม้ไม่ได้คลุมข้อความ
    /// </summary>
    internal static class TerminalWindows
    {
        private static readonly HashSet<string> TerminalClasses = new HashSet<string>(StringComparer.Ordinal)
        {
            "CASCADIA_HOSTING_WINDOW_CLASS", // Windows Terminal
            "ConsoleWindowClass",            // Command Prompt / PowerShell แบบหน้าต่างเดิม (conhost)
            "mintty",                        // Git Bash, MSYS2, Cygwin
            "VirtualConsoleClass",           // ConEmu, Cmder
        };

        // ชื่อหน้าต่างที่บอกว่าเป็น bash / WSL / ssh (ใช้ readline ซึ่งลบสระบน-ล่างไปพร้อมพยัญชนะ)
        private static readonly string[] UnixShellTitles = { "MINGW", "MSYS", "bash", "wsl", "ubuntu", "debian" };

        /// <summary>ชนิดของ Terminal ที่หน้าต่างที่ใช้อยู่เป็น หรือ None ถ้าไม่ใช่ Terminal</summary>
        public static TerminalKind Foreground()
        {
            IntPtr window = NativeMethods.GetForegroundWindow();
            if (window == IntPtr.Zero) return TerminalKind.None;

            StringBuilder name = new StringBuilder(256);
            if (NativeMethods.GetClassName(window, name, name.Capacity) == 0) return TerminalKind.None;
            string windowClass = name.ToString();
            if (!TerminalClasses.Contains(windowClass)) return TerminalKind.None;
            if (windowClass == "mintty") return TerminalKind.UnixShell;

            StringBuilder title = new StringBuilder(512);
            NativeMethods.GetWindowText(window, title, title.Capacity);
            return LooksLikeUnixShell(title.ToString()) ? TerminalKind.UnixShell : TerminalKind.WindowsShell;
        }

        internal static bool LooksLikeUnixShell(string title)
        {
            if (string.IsNullOrEmpty(title)) return false;
            foreach (string word in UnixShellTitles)
            {
                if (title.IndexOf(word, StringComparison.OrdinalIgnoreCase) >= 0) return true;
            }
            // ชื่อแบบ "user@host: ~/dir" ของ bash ใน WSL หรือ ssh
            int at = title.IndexOf('@');
            return at > 0 && title.IndexOf(':', at) > at;
        }

        /// <summary>
        /// จำนวนครั้งที่ต้องกด Backspace เพื่อลบข้อความนี้ออกจากท้ายบรรทัดคำสั่ง
        /// cmd และ PowerShell ลบทีละตัว (สระบน-ล่าง วรรณยุกต์ ก็นับเป็นหนึ่งตัว)
        /// ส่วน bash ลบสระบน-ล่างและวรรณยุกต์ไปพร้อมพยัญชนะข้างหน้า จึงนับเฉพาะตัวที่กินที่บนจอ
        /// ถ้านับไม่ตรงจริงๆ จะลบขาดดีกว่าลบเกิน (ไม่ไปลบคำสั่งส่วนที่ผู้ใช้ไม่ได้คลุม)
        /// </summary>
        public static int BackspaceCount(string text, TerminalKind kind)
        {
            if (string.IsNullOrEmpty(text)) return 0;
            if (kind != TerminalKind.UnixShell) return text.Length;

            int count = 0;
            for (int i = 0; i < text.Length; i++)
            {
                if (char.IsLowSurrogate(text[i])) continue; // อักขระที่ใช้สองหน่วย (เช่น emoji) นับครั้งเดียว
                System.Globalization.UnicodeCategory category = char.GetUnicodeCategory(text, i);
                if (category == System.Globalization.UnicodeCategory.NonSpacingMark ||
                    category == System.Globalization.UnicodeCategory.EnclosingMark ||
                    category == System.Globalization.UnicodeCategory.Format)
                {
                    continue;
                }
                count++;
            }
            return count;
        }

        /// <summary>
        /// เตรียมข้อความที่จะวางใน Terminal: ตัดการขึ้นบรรทัดท้ายข้อความออก (เช่น จากการคลิกสามครั้งเพื่อคลุมทั้งบรรทัด)
        /// เพราะการวางข้อความที่มีการขึ้นบรรทัดใน Terminal คือการกด Enter สั่งรันคำสั่งทันที
        /// คืนค่า null ถ้ายังมีหลายบรรทัดอยู่ (ไม่วาง เพื่อไม่ให้คำสั่งถูกรันโดยไม่ตั้งใจ)
        /// </summary>
        public static string PrepareForPaste(string text)
        {
            if (text == null) return null;
            string trimmed = text.TrimEnd('\r', '\n');
            return trimmed.IndexOf('\r') >= 0 || trimmed.IndexOf('\n') >= 0 ? null : trimmed;
        }
    }
}
