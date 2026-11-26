import Foundation
import Carbon
import Carbon.HIToolbox

// キーボードレイアウトの登録・確認ツール(install.sh もレイアウトの登録・有効化に使う)
// 使い方:
//   kbtool list                          登録済みキーボードレイアウトを一覧
//   kbtool install <path> [--select]     .keylayout を登録・有効化(+選択)し検証
//   kbtool compare <inputSourceID>       本来の US(ANSI) と全キー総当たり照合
//   kbtool state                         現在のキーボードタイプ/入力ソース

func sources() -> [TISInputSource] {
    let f = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String] as CFDictionary
    return (TISCreateInputSourceList(f, true)?.takeRetainedValue() as? [TISInputSource]) ?? []
}
func str(_ s: TISInputSource, _ k: CFString) -> String {
    guard let p = TISGetInputSourceProperty(s, k) else { return "?" }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}
func flag(_ s: TISInputSource, _ k: CFString) -> Bool {
    guard let p = TISGetInputSourceProperty(s, k) else { return false }
    return (Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue() as! Bool)
}
func uchr(_ s: TISInputSource) -> Data? {
    guard let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    return (Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data)
}
func find(_ needle: String) -> TISInputSource? {
    sources().first { str($0, kTISPropertyInputSourceID).localizedCaseInsensitiveContains(needle) }
}
func tr(_ d: Data, _ kc: UInt16, _ mods: UInt32, _ kt: UInt32) -> String {
    var o = ""
    d.withUnsafeBytes { (r: UnsafeRawBufferPointer) in
        let lay = r.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
        var dead: UInt32 = 0, n = 0
        var c = [UniChar](repeating: 0, count: 8)
        let e = UCKeyTranslate(lay, kc, UInt16(kUCKeyActionDown), mods, kt,
                               UInt32(kUCKeyTranslateNoDeadKeysBit), &dead, 8, &n, &c)
        o = e == noErr ? String(utf16CodeUnits: c, count: n) : "ERR"
    }
    return o
}

let a = CommandLine.arguments
let cmd = a.count > 1 ? a[1] : "state"

switch cmd {
case "list":
    for s in sources() {
        let id = str(s, kTISPropertyInputSourceID)
        guard id.contains("keylayout") else { continue }
        let en = flag(s, kTISPropertyInputSourceIsEnabled)
        if en || id.contains("US") || id.contains("ABC") {
            print("\(en ? "有効" : "無効")\t\(id)")
        }
    }

case "state":
    print("LMGetKbdType() = \(LMGetKbdType())")
    if let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
        print("現在の入力ソース: \(str(s, kTISPropertyInputSourceID))")
    }
    if let s = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() {
        print("現在のキーボードレイアウト: \(str(s, kTISPropertyInputSourceID))")
        if let d = uchr(s) {
            print("  そのレイアウトでの keyCode27+Shift → ANSI:\(tr(d,27,UInt32(shiftKey>>8),40).debugDescription) "
                + "JIS:\(tr(d,27,UInt32(shiftKey>>8),42).debugDescription)")
        }
    }

case "install":
    guard a.count > 2 else { print("パスを指定してください"); exit(1) }
    let path = (a[2] as NSString).expandingTildeInPath
    let e = TISRegisterInputSource(URL(fileURLWithPath: path) as CFURL)
    print(e == noErr ? "登録OK" : "TISRegisterInputSource -> \(e)（登録済みなら無視可）")
    let needle = (path as NSString).lastPathComponent.replacingOccurrences(of: ".keylayout", with: "")
    guard let src = find(needle) else { print("見つかりません: \(needle)"); exit(1) }
    print("発見: \(str(src, kTISPropertyInputSourceID))  有効=\(flag(src, kTISPropertyInputSourceIsEnabled))")
    print("TISEnableInputSource -> \(TISEnableInputSource(src))")
    if a.contains("--select") { print("TISSelectInputSource -> \(TISSelectInputSource(src))") }
    Thread.sleep(forTimeInterval: 0.5)
    guard let s2 = find(needle) else { print("再確認: 入力ソースが見つかりません"); exit(1) }
    let enabled = flag(s2, kTISPropertyInputSourceIsEnabled)
    print("再確認: 有効=\(enabled)")
    if !enabled { exit(1) }

case "compare":
    let id = a.count > 2 ? a[2] : "USAnywhere"
    guard let base = sources().first(where: { str($0, kTISPropertyInputSourceID) == "com.apple.keylayout.US" }),
          let od = uchr(base) else { print("com.apple.keylayout.US が取得できません"); exit(1) }
    guard let target = find(id), let nd = uchr(target) else { print("\(id) が取得できません"); exit(1) }
    print("照合対象: \(str(target, kTISPropertyInputSourceID))")
    let modSets: [(String, UInt32)] = [
        ("無修飾", 0), ("shift", UInt32(shiftKey >> 8)), ("option", UInt32(optionKey >> 8)),
        ("shift+option", UInt32((shiftKey | optionKey) >> 8)), ("caps", UInt32(alphaLock >> 8)),
    ]
    var diffs: [String] = [], n = 0
    for (mn, m) in modSets {
        for kc in UInt16(0)...127 {
            let want = tr(od, kc, m, 40)
            for kt in [UInt32(40), 41, 42] {
                n += 1
                let got = tr(nd, kc, m, kt)
                if got != want { diffs.append("kc=\(kc) \(mn) kbdType=\(kt): 期待=\(want.debugDescription) 実際=\(got.debugDescription)") }
            }
        }
    }
    print("照合 \(n) 件 / 不一致 \(diffs.count) 件")
    for d in diffs.prefix(40) { print("  " + d) }

default:
    print("不明なコマンド: \(cmd)")
    exit(1)
}
