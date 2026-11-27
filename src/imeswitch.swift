import Cocoa
import Carbon
import Carbon.HIToolbox

// 入力ソース切り替えの常駐アプリ。二系統ある。
//
//  A. グローバルホットキー (Carbon)          … 権限不要。.app バンドル + NSApplication が必須。
//  B. 右コマンド単独押しの検出 (CGEventTap)  … アクセシビリティ権限が必要。
//
// B が要るのは、右コマンドが修飾キーで Carbon のホットキーにできないため。
// リモート(Jump Desktop)からは右コマンドがそのまま届くので、
// 「単独で押して離したか」の判定をリモート側で行える。ローカルの Karabiner で
// to_if_alone を使うより確実（判定が実際の修飾キー状態のある場所で行われる）。
//
// Jump Desktop 経由ではキーが二重に処理されることがある(実測 1〜4割、11〜38ms間隔)。
// トグルは往復して元に戻るため、150ms 以内の 2 回目は捨てる。

// 切り替え先の入力ソース ID。既定は ことえり / US (Anywhere)。
// IMESwitch だけを使う場合は LaunchAgent から --roman com.apple.keylayout.ABC などを渡す。
//   imeswitch [--japanese <inputSourceID>] [--roman <inputSourceID>]
func argValue(_ name: String, _ fallback: String) -> String {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return fallback }
    return a[i + 1]
}
let googleHiraganaID = "com.google.inputmethod.Japanese.base"
let japanese = argValue("--japanese", "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese")
let roman    = argValue("--roman", "org.unknown.keylayout.USAnywhere")

let debounce = 0.15
let aloneTimeout = 1.0          // これより長く押していたら「単独押し」とみなさない
var lastToggle = Date.distantPast

func idOf(_ s: TISInputSource) -> String {
    guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "" }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}
func log(_ m: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    print("[\(f.string(from: Date()))] \(m)"); fflush(stdout)
}
func currentID() -> String {
    guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "" }
    return idOf(s)
}
func inputSource(_ id: String) -> TISInputSource? {
    let all = (TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource]) ?? []
    return all.first { idOf($0) == id }
}
func selectSource(_ id: String) {
    guard let s = inputSource(id) else { log("見つからない: \(id)"); return }
    log("切替 → \(id) (\(TISSelectInputSource(s)))")
}
var pendingJapaneseSelection: DispatchWorkItem?

func setTo(_ id: String) {
    pendingJapaneseSelection?.cancel()
    pendingJapaneseSelection = nil

    // バックグラウンドの TISSelectInputSource だけだと、Google 日本語入力が
    // 前面の入力欄で有効にならないことがある。各入力欄に届く「かな」で先に起動する。
    if id == japanese && japanese == googleHiraganaID {
        guard inputSource(id) != nil else {
            log("見つからない: \(id)")
            return
        }
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_JIS_Kana), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_JIS_Kana), keyDown: false) else {
            log("かなキーを送信できない — 入力ソースのみ選択")
            selectSource(id)
            return
        }
        down.flags = []
        up.flags = []
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        log("かなキーを送信")
        let selection = DispatchWorkItem {
            pendingJapaneseSelection = nil
            selectSource(japanese)
        }
        pendingJapaneseSelection = selection
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60), execute: selection)
        return
    }

    if currentID() == id { log("既に \(id) — 何もしない"); return }
    selectSource(id)
}
func toggle(_ via: String) {
    let since = Date().timeIntervalSince(lastToggle)
    if since < debounce {
        log(String(format: "[%@] 重複とみなして無視 (前のトグルから %.0f ms)", via, since * 1000))
        return
    }
    lastToggle = Date()
    log("[\(via)] トグル")
    setTo(currentID() == japanese ? roman : japanese)
}

// ---- A. Carbon グローバルホットキー（権限不要）----

let hotkeyHandler: EventHandlerUPP = { (_, event, _) -> OSStatus in
    var hk = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
    switch hk.id {
    case 1: setTo(japanese)
    case 2: setTo(roman)
    default: toggle("ホットキー")
    }
    return noErr
}

// ---- B. CGEventTap で右コマンド単独押しを検出（要アクセシビリティ権限）----

var rightCmdDown = false
var sawOther = false
var downAt = Date.distantPast
var tapRef: CFMachPort?

let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    switch type {
    case .flagsChanged:
        let kc = event.getIntegerValueField(.keyboardEventKeycode)
        if kc == Int64(kVK_RightCommand) {
            if event.flags.contains(.maskCommand) {
                rightCmdDown = true; sawOther = false; downAt = Date()
            } else {
                if rightCmdDown, !sawOther, Date().timeIntervalSince(downAt) < aloneTimeout {
                    toggle("右コマンド単独")
                }
                rightCmdDown = false
            }
        } else {
            sawOther = true       // 他の修飾キーが絡んだら単独押しではない
        }
    case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
        sawOther = true
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        if let t = tapRef { CGEvent.tapEnable(tap: t, enable: true); log("イベントタップを再有効化") }
    default: break
    }
    return Unmanaged.passUnretained(event)   // listenOnly なので素通し
}

func startTap() {
    let trusted = AXIsProcessTrustedWithOptions(
        [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    guard trusted else {
        log("アクセシビリティ未許可 — 右コマンド単独押しは無効。ホットキーのみ動作")
        log("  システム設定 → プライバシーとセキュリティ → アクセシビリティ に")
        log("  \(Bundle.main.bundlePath) を追加して有効にし、このエージェントを再起動する")
        return
    }
    let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
             | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
             | (1 << CGEventType.otherMouseDown.rawValue) | (1 << CGEventType.scrollWheel.rawValue)
    guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                      options: .listenOnly, eventsOfInterest: CGEventMask(mask),
                                      callback: tapCallback, userInfo: nil) else {
        log("イベントタップを作れなかった"); return
    }
    tapRef = tap
    CFRunLoopAddSource(CFRunLoopGetCurrent(),
                       CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    log("右コマンド単独押しの検出を開始")
}

// ---- 起動 ----

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
InstallEventHandler(GetApplicationEventTarget(), hotkeyHandler, 1, &spec, nil, nil)

func reg(_ key: Int, _ mods: Int, _ id: UInt32, _ label: String) {
    var ref: EventHotKeyRef?
    let hk = EventHotKeyID(signature: OSType(0x55534157), id: id)   // 'USAW'
    let e = RegisterEventHotKey(UInt32(key), UInt32(mods), hk, GetApplicationEventTarget(), 0, &ref)
    log("登録 \(label): \(e == noErr ? "OK" : "失敗 (\(e))")")
}
reg(kVK_ANSI_T, controlKey | optionKey,          3, "Ctrl+Option+T → トグル")
reg(kVK_ANSI_T, controlKey | optionKey | cmdKey, 4, "Cmd+Ctrl+Option+T → トグル(保険)")
reg(kVK_ANSI_J, controlKey | optionKey,          1, "Ctrl+Option+J → 日本語")
reg(kVK_ANSI_E, controlKey | optionKey,          2, "Ctrl+Option+E → 英数")
startTap()
log("待機開始 (デバウンス \(Int(debounce * 1000))ms, 日本語=\(japanese), 英数=\(roman))")
app.run()
