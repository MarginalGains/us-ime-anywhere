import Foundation
import Carbon
import Carbon.HIToolbox

// ログイン直後は ~/Library/Keyboard Layouts のカスタムレイアウトがまだ TIS に
// 登録されていないことがあり、選択がフォールバックしてしまう。
// 見つかるまで一定時間リトライしてから選択する。

let targetID = "org.unknown.keylayout.USAnywhere"

func idOf(_ s: TISInputSource) -> String {
    guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "" }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}
func find() -> TISInputSource? {
    let all = (TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource]) ?? []
    return all.first { idOf($0) == targetID }
}
func current() -> String {
    guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "" }
    return idOf(s)
}

let deadline = Date().addingTimeInterval(60)
while Date() < deadline {
    if let t = find() {
        if current() == targetID {
            FileHandle.standardOutput.write("already selected\n".data(using: .utf8)!)
            exit(0)
        }
        let e = TISSelectInputSource(t)
        Thread.sleep(forTimeInterval: 0.5)
        if current() == targetID {
            FileHandle.standardOutput.write("selected (\(e))\n".data(using: .utf8)!)
            exit(0)
        }
    }
    Thread.sleep(forTimeInterval: 2.0)
}
FileHandle.standardError.write("timeout: \(targetID) を選択できませんでした\n".data(using: .utf8)!)
exit(1)
