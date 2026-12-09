import AppKit
import Carbon

/// ขั้นตอนหลัก: คัดลอกข้อความที่คลุมไว้ (Cmd+C) → แปลงภาษา → วางทับ (Cmd+V) → สลับแป้นพิมพ์ → คืนค่าคลิปบอร์ด
@MainActor
enum TextSwapper {
    private static let keyReleaseTimeout: TimeInterval = 2.0
    private static let copyTimeout: TimeInterval = 0.7
    private static let pasteSettleNanoseconds: UInt64 = 400_000_000

    /// คืนค่า true ถ้าแปลงและวางทับแล้ว
    static func convertSelection(settings: AppSettings) async -> Bool {
        // รอให้ผู้ใช้ปล่อยปุ่มคีย์ลัดก่อน ไม่อย่างนั้นโปรแกรมปลายทางอาจเห็นเป็น Cmd+Shift+C
        await waitForKeysReleased(settings.hotkey)

        let backup = settings.restoreClipboard ? Clipboard.capture() : nil

        // Terminal วางทับข้อความที่คลุมไว้ไม่ได้ ต้องลบคำเดิมเองก่อนวาง (ดู TerminalApps)
        let terminal = TerminalApps.isFrontmost()

        let changeCount = Clipboard.changeCount
        postShortcut(kVK_ANSI_C)

        guard let copied = await waitForCopiedText(since: changeCount) else {
            return false // ไม่มีข้อความที่คลุมไว้ คลิปบอร์ดไม่ถูกแตะ
        }

        guard let selected = terminal ? TerminalApps.prepareForPaste(copied) : copied,
              !Clipboard.isWholeLineCopy() else {
            Clipboard.restore(backup)
            return false
        }

        let converted = KeyboardLayouts.converterForEnabledLayouts().fix(selected)
        if converted == selected {
            Clipboard.restore(backup)
            return false
        }

        guard Clipboard.setText(converted) else { return false }
        if terminal {
            postKey(kVK_Delete, times: TerminalApps.deleteCount(selected))
        }
        postShortcut(kVK_ANSI_V)

        if settings.switchKeyboardLayout {
            // เคอร์เซอร์อยู่ท้ายข้อความที่วาง จึงสลับเป็นภาษาของคำท้ายสุด ให้พิมพ์ต่อได้ทันที
            switch LayoutConverter.languageAtEnd(converted) {
            case .thai: KeyboardLayouts.select(.thai)
            case .english: KeyboardLayouts.select(.english)
            case .none: break
            }
        }

        if settings.restoreClipboard {
            // โปรแกรมปลายทางอ่านคลิปบอร์ดแบบไม่พร้อมกัน ต้องรอให้วางเสร็จก่อนคืนค่า
            try? await Task.sleep(nanoseconds: pasteSettleNanoseconds)
            Clipboard.restore(backup)
        }
        return true
    }

    private static func waitForKeysReleased(_ hotkey: Hotkey) async {
        var held: CGEventFlags = []
        if hotkey.modifiers.contains(.control) { held.insert(.maskControl) }
        if hotkey.modifiers.contains(.option) { held.insert(.maskAlternate) }
        if hotkey.modifiers.contains(.shift) { held.insert(.maskShift) }
        if hotkey.modifiers.contains(.command) { held.insert(.maskCommand) }

        let deadline = Date().addingTimeInterval(keyReleaseTimeout)
        while Date() < deadline {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            let keyDown = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(hotkey.keyCode))
            if flags.intersection(held).isEmpty && !keyDown { return }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
        // ผู้ใช้ยังกดค้างอยู่ ก็ทำต่อได้ เพราะ postShortcut กำหนดปุ่มกดร่วมของ Cmd+C / Cmd+V เองทุกครั้ง
    }

    private static func waitForCopiedText(since changeCount: Int) async -> String? {
        let deadline = Date().addingTimeInterval(copyTimeout)
        while Clipboard.changeCount == changeCount {
            if Date() >= deadline { return nil }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }

        // โปรแกรมต้นทางอาจยังเขียนข้อมูลรูปแบบอื่นลงคลิปบอร์ดไม่เสร็จ
        try? await Task.sleep(nanoseconds: 40_000_000)
        return Clipboard.text() ?? ""
    }

    /// จำลองการกดปุ่มเดียวซ้ำหลายครั้ง โดยไม่มีปุ่มกดร่วม
    private static func postKey(_ keyCode: Int, times: Int) {
        guard times > 0 else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<times {
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: keyDown)
                event?.flags = []
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    /// จำลองการกด Cmd + ปุ่ม (ต้องได้สิทธิ์ Accessibility ก่อน ไม่อย่างนั้นระบบจะทิ้ง event นี้ไปเฉยๆ)
    private static func postShortcut(_ keyCode: Int) {
        let source = CGEventSource(stateID: .hidSystemState)
        let command = CGKeyCode(kVK_Command)
        let events = [
            CGEvent(keyboardEventSource: source, virtualKey: command, keyDown: true),
            CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
            CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false),
            CGEvent(keyboardEventSource: source, virtualKey: command, keyDown: false),
        ]
        for (i, event) in events.enumerated() {
            // กำหนดปุ่มกดร่วมเองทุกครั้ง ไม่ให้ปุ่มที่ผู้ใช้ยังกดค้าง (เช่น Shift) ปนเข้าไป
            event?.flags = i < 3 ? .maskCommand : []
            event?.post(tap: .cghidEventTap)
        }
    }
}
