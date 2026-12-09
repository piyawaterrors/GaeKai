import AppKit

/// Terminal วางทับข้อความที่คลุมไว้ไม่ได้ (ข้อความที่คลุมเป็นแค่ภาพบนจอ) ข้อความที่วางจะไปต่อท้ายบรรทัดคำสั่ง
/// จึงต้องลบคำเดิมที่อยู่หน้าเคอร์เซอร์ด้วยปุ่ม Delete (Backspace) ก่อนวาง
enum TerminalApps {
    /// โปรแกรม Terminal ที่ใช้ ⌘C / ⌘V ได้ตามปกติ แต่วางทับข้อความที่คลุมไว้ไม่ได้
    /// (ไม่รวม Warp เพราะช่องพิมพ์คำสั่งของ Warp วางทับข้อความที่คลุมได้เหมือนช่องพิมพ์ทั่วไป)
    static let bundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "org.alacritty",
        "co.zeit.hyper",
    ]

    static func isFrontmost() -> Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return bundleIDs.contains(id)
    }

    /// ตัดการขึ้นบรรทัดท้ายข้อความออก (เช่น จากการคลิกสามครั้งเพื่อคลุมทั้งบรรทัด)
    /// เพราะการวางข้อความที่มีการขึ้นบรรทัดใน Terminal คือการกด Enter สั่งรันคำสั่งทันที
    /// คืนค่า nil ถ้ายังมีหลายบรรทัดอยู่ (ไม่วาง เพื่อไม่ให้คำสั่งถูกรันโดยไม่ตั้งใจ)
    static func prepareForPaste(_ text: String) -> String? {
        var scalars = Array(text.unicodeScalars)
        while let last = scalars.last, last == "\r" || last == "\n" {
            scalars.removeLast()
        }
        if scalars.contains(where: { $0 == "\r" || $0 == "\n" }) { return nil }
        var result = ""
        result.unicodeScalars.append(contentsOf: scalars)
        return result
    }

    /// จำนวนครั้งที่ต้องกด Delete เพื่อลบข้อความนี้ออกจากท้ายบรรทัดคำสั่ง
    /// zsh (shell เริ่มต้นของ macOS ซึ่งเปิด COMBINING_CHARS ไว้ใน /etc/zshrc) และ bash
    /// ลบสระบน-ล่างและวรรณยุกต์ไปพร้อมพยัญชนะข้างหน้า จึงนับเฉพาะตัวที่กินที่บนจอ
    /// ถ้านับไม่ตรงจริงๆ จะลบขาดดีกว่าลบเกิน (ไม่ไปลบคำสั่งส่วนที่ผู้ใช้ไม่ได้คลุม)
    static func deleteCount(_ text: String) -> Int {
        var count = 0
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark, .format:
                continue
            default:
                count += 1
            }
        }
        return count
    }
}
