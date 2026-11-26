import Carbon
import Foundation

// ============================================================================
// gen-keylayout.swift
//
// US (Anywhere) キーボードレイアウト(.keylayout)を生成する。
//   使い方: gen-keylayout <出力パス>
//
// この Mac にある標準の com.apple.keylayout.US を実行時に読み、kbdType=40(ANSI) 固定で
// UCKeyTranslate した結果を書き出す。<layouts> は 1 エントリだけにして全キーボードタイプ
// (0〜127)を同じ mapSet に向けるので、イベントが JIS(93) を名乗っても US として解決される。
// Apple のレイアウトデータそのものは同梱せず、利用者の Mac 上で生成する。
//
// 修飾キーの全組み合わせ(shift/option/control/command/caps の 2^5=32通り)を
// modifierMap に明示的に列挙する(7通りだけだと caps+shift・command+option などが
// 無修飾にフォールバックしてしまうため)。dead key にも対応する。
//
// 生成手順:
//   1. keyCode 0...127 × 修飾32通り を kbdType=40(ANSI) で UCKeyTranslate し
//      「生の出力表」(Plain文字列 / DeadKeyトリガー / 出力なし)を作る
//   2. 32通りのうち生の出力表が完全一致するものをグループ化し、1つの keyMap に集約する
//      (実測: 32通りは8グループ程度まで自然に集約される。command が絡むと
//       dead key が無効化される・control が絡むと制御文字になる等の理由で
//       複数の組み合わせが同じ表になるため)
//   3. 「無修飾」または「shiftのみ」を含むグループには、
//      dead key 合成アクション(2打鍵目 なし/shift)を適用する。
//      それ以外のグループは生の表をそのまま使う(合成は行わない)。
//   4. dead key トリガー自体は32通り全部を対象に検出する。
// ============================================================================

// MARK: - 定数

let outputKeyboardID = "-419920"
let outputKeyboardName = "US (Anywhere)"
let outputGroup = "126"
let outputMaxout = "4"

/// 通常キー表生成・dead key 検出に使う kbdType。要件により 40(ANSI) 固定。
let sourceKbdType: UInt32 = 40

// MARK: - 修飾32通りの定義

/// 個々の修飾キーのビット(UCKeyTranslateのmodifierKeyStateとしてそのまま渡せる値)と
/// modifierMapに書き出すトークン名。
/// 順序は要件に合わせて shift/option/control/command/caps。
struct ModBit {
    let bit: UInt32
    let token: String
}

let modBits: [ModBit] = [
    ModBit(bit: UInt32(shiftKey) >> 8, token: "anyShift"),
    ModBit(bit: UInt32(optionKey) >> 8, token: "anyOption"),
    ModBit(bit: UInt32(controlKey) >> 8, token: "anyControl"),
    ModBit(bit: UInt32(cmdKey) >> 8, token: "command"),
    ModBit(bit: UInt32(alphaLock) >> 8, token: "caps"),
]

struct ModCombo {
    let index: Int // 0...31 (ビットマスク。bit0=shift,bit1=option,bit2=control,bit3=command,bit4=caps)
    let bits: UInt32 // UCKeyTranslateに渡すmodifierKeyState
    let keysAttr: String // <modifier keys="..."/> に書く文字列("" もありうる)
}

let combos: [ModCombo] = (0..<32).map { i in
    var bits: UInt32 = 0
    var tokens: [String] = []
    for (j, m) in modBits.enumerated() {
        if (i >> j) & 1 == 1 {
            bits |= m.bit
            tokens.append(m.token)
        }
    }
    return ModCombo(index: i, bits: bits, keysAttr: tokens.joined(separator: " "))
}

/// 2打鍵目の合成対象を調べる際の「基準となる」修飾。combos[0]=無修飾, combos[1]=shiftのみ。
/// (bit0=shiftをLSBに割り当てているため、この2つは常にindex 0 と 1 になる)
let secondKeyModIndices = [0, 1]

// MARK: - UCKeyTranslate ラッパー

func ucTranslate(
    layoutPtr: UnsafePointer<UCKeyboardLayout>,
    keyCode: Int,
    modifierKeyState: UInt32,
    kbdType: UInt32,
    noDeadKeys: Bool,
    deadKeyStateIn: UInt32
) -> (output: String, deadKeyStateOut: UInt32) {
    var deadKeyState: UInt32 = deadKeyStateIn
    var actualLength = 0
    var chars = [UniChar](repeating: 0, count: 16)
    let noDeadKeysBit: UInt32 = 1 << UInt32(kUCKeyTranslateNoDeadKeysBit)
    let options: UInt32 = noDeadKeys ? noDeadKeysBit : 0

    let status = chars.withUnsafeMutableBufferPointer { buf -> OSStatus in
        UCKeyTranslate(
            layoutPtr,
            UInt16(keyCode),
            UInt16(kUCKeyActionDown),
            modifierKeyState,
            kbdType,
            options,
            &deadKeyState,
            buf.count,
            &actualLength,
            buf.baseAddress!
        )
    }
    if status != noErr {
        return ("", 0)
    }
    let str = actualLength > 0 ? String(decoding: chars.prefix(actualLength), as: UTF16.self) : ""
    return (str, deadKeyState)
}

// MARK: - US レイアウトデータ取得

let usInputSourceList: [TISInputSource] = {
    let filter = [kTISPropertyInputSourceID: "com.apple.keylayout.US" as CFString] as CFDictionary
    guard let listRef = TISCreateInputSourceList(filter, true) else {
        fatalError("TISCreateInputSourceList が nil を返した")
    }
    guard let list = listRef.takeRetainedValue() as? [TISInputSource] else {
        fatalError("TISInputSource 配列へのキャストに失敗した")
    }
    return list
}()

func loadUSLayoutData() -> UnsafePointer<UCKeyboardLayout> {
    guard let source = usInputSourceList.first else {
        fatalError("com.apple.keylayout.US が見つからない")
    }
    guard let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
        fatalError("kTISPropertyUnicodeKeyLayoutData の取得に失敗した")
    }
    let data = Unmanaged<CFData>.fromOpaque(rawPtr).takeUnretainedValue()
    guard let bytePtr = CFDataGetBytePtr(data) else {
        fatalError("CFDataGetBytePtr が nil を返した")
    }
    return UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)
}

// MARK: - XML エスケープ

/// & < > " および制御文字を数値文字参照(&#x00XX;)に変換する。
/// 名前付き実体(&amp; など)は macOS の keylayout パーサが展開しないため使わない。
func xmlEscape(_ s: String) -> String {
    var result = ""
    result.reserveCapacity(s.count)
    for scalar in s.unicodeScalars {
        switch scalar {
        case "&":
            result += "&#x0026;"
        case "<":
            result += "&#x003C;"
        case ">":
            result += "&#x003E;"
        case "\"":
            result += "&#x0022;"
        default:
            if scalar.value < 0x20 || scalar.value == 0x7F {
                result += String(format: "&#x%04X;", scalar.value)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
    }
    return result
}

// MARK: - 1. 通常キー表 + dead key 検出(32通り全部)

enum KeyEntry {
    case none
    case plain(String)
    case deadTrigger(UInt32) // 生の deadKeyState
}

let layoutPtr = loadUSLayoutData()

var table: [[KeyEntry]] = Array(repeating: Array(repeating: .none, count: combos.count), count: 128)

for keyCode in 0..<128 {
    for combo in combos {
        let (out, deadState) = ucTranslate(
            layoutPtr: layoutPtr,
            keyCode: keyCode,
            modifierKeyState: combo.bits,
            kbdType: sourceKbdType,
            noDeadKeys: false,
            deadKeyStateIn: 0
        )
        if !out.isEmpty {
            table[keyCode][combo.index] = .plain(out)
        } else if deadState != 0 {
            table[keyCode][combo.index] = .deadTrigger(deadState)
        } else {
            table[keyCode][combo.index] = .none
        }
    }
}

// MARK: - 2. dead key 状態の列挙(32通り全部から)

var rawStateOrder: [UInt32] = []
var seenRaw = Set<UInt32>()
for keyCode in 0..<128 {
    for combo in combos {
        if case .deadTrigger(let raw) = table[keyCode][combo.index] {
            if !seenRaw.contains(raw) {
                seenRaw.insert(raw)
                rawStateOrder.append(raw)
            }
        }
    }
}

// terminator (dead key単独で確定したときに出る文字)を取得。
// 「無関係なキー」としてスペース(keyCode 49)を使う。
let spaceKeyCode = 49
var terminators: [UInt32: String] = [:]
for raw in rawStateOrder {
    let (term, _) = ucTranslate(
        layoutPtr: layoutPtr,
        keyCode: spaceKeyCode,
        modifierKeyState: 0,
        kbdType: sourceKbdType,
        noDeadKeys: false,
        deadKeyStateIn: raw
    )
    terminators[raw] = term
}

let knownAccentNames: [String: String] = [
    "`": "s_grave",
    "\u{00B4}": "s_acute",
    "^": "s_circumflex",
    "\u{02C6}": "s_circumflex",
    "~": "s_tilde",
    "\u{02DC}": "s_tilde",
    "\u{00A8}": "s_diaeresis",
]

var stateNames: [UInt32: String] = [:]
for raw in rawStateOrder {
    let term = terminators[raw] ?? ""
    if let known = knownAccentNames[term] {
        stateNames[raw] = known
    } else {
        stateNames[raw] = "s_dead_\(raw)"
    }
}

FileHandle.standardError.write("検出した dead key 状態数: \(rawStateOrder.count)\n".data(using: .utf8)!)
for raw in rawStateOrder {
    FileHandle.standardError.write("  raw=\(raw) name=\(stateNames[raw]!) terminator=\(terminators[raw] ?? "")\n".data(using: .utf8)!)
}

// MARK: - 3. 2打鍵目の合成結果表(基準は無修飾/shiftのみの2通り)

var secondKeyTable: [UInt32: [[String?]]] = [:]
for raw in rawStateOrder {
    var perKey: [[String?]] = Array(repeating: [nil, nil], count: 128)
    for keyCode in 0..<128 {
        for modIdx in secondKeyModIndices {
            let combo = combos[modIdx]
            let (out, deadOut) = ucTranslate(
                layoutPtr: layoutPtr,
                keyCode: keyCode,
                modifierKeyState: combo.bits,
                kbdType: sourceKbdType,
                noDeadKeys: false,
                deadKeyStateIn: raw
            )
            if !out.isEmpty {
                perKey[keyCode][modIdx] = out
            } else {
                _ = deadOut // ネストしたdead keyへの遷移はデフォルトフォールバックに任せる
            }
        }
    }
    secondKeyTable[raw] = perKey
}

// MARK: - 4. 合成対象キーのアクション決定(無修飾/shiftのみについて)

var combiningActionID: [Int: [Int: String]] = [:]
var combiningActionsXML: [String: String] = [:]

for keyCode in 0..<128 {
    for modIdx in secondKeyModIndices {
        if case .deadTrigger = table[keyCode][modIdx] {
            continue // このキー自体がdead keyトリガーの場合はトリガーのactionを優先
        }
        var baseOutput: String = ""
        if case .plain(let s) = table[keyCode][modIdx] {
            baseOutput = s
        }

        var whens: [(state: String, output: String)] = []
        for raw in rawStateOrder {
            guard let composed = secondKeyTable[raw]?[keyCode][modIdx] else { continue }
            let term = terminators[raw] ?? ""
            let fallback = term + baseOutput
            if composed != fallback {
                whens.append((stateNames[raw]!, composed))
            }
        }

        if whens.isEmpty {
            continue
        }

        let modName = modIdx == 0 ? "none" : "shift"
        let actionID = "act_key\(keyCode)_\(modName)"
        var body = "            <when state=\"none\" output=\"\(xmlEscape(baseOutput))\"/>\n"
        for w in whens {
            body += "            <when state=\"\(w.state)\" output=\"\(xmlEscape(w.output))\"/>\n"
        }
        combiningActionsXML[actionID] = body
        if combiningActionID[keyCode] == nil { combiningActionID[keyCode] = [:] }
        combiningActionID[keyCode]![modIdx] = actionID
    }
}

// MARK: - 5. dead key トリガー用アクション

var triggerActionID: [UInt32: String] = [:]
for raw in rawStateOrder {
    triggerActionID[raw] = "act_dead_\(stateNames[raw]!)"
}

// MARK: - 6. 32通りを「生の出力表」が完全一致するものでグループ化する

/// キーごとの生エントリを衝突しない文字列トークンに変換する(グループ化の署名生成用)。
func cellToken(_ e: KeyEntry) -> String {
    switch e {
    case .none:
        return "N"
    case .plain(let s):
        return "P" + s.unicodeScalars.map { String($0.value) }.joined(separator: ",")
    case .deadTrigger(let raw):
        return "D\(raw)"
    }
}

func signature(for comboIndex: Int) -> String {
    var parts: [String] = []
    parts.reserveCapacity(128)
    for keyCode in 0..<128 {
        parts.append(cellToken(table[keyCode][comboIndex]))
    }
    return parts.joined(separator: "|")
}

var groupOfCombo: [Int: Int] = [:]
var groupMembers: [Int: [Int]] = [:]
var signatureToGroup: [String: Int] = [:]
var nextGroupID = 0

for combo in combos {
    let sig = signature(for: combo.index)
    if let gid = signatureToGroup[sig] {
        groupOfCombo[combo.index] = gid
        groupMembers[gid]!.append(combo.index)
    } else {
        let gid = nextGroupID
        nextGroupID += 1
        signatureToGroup[sig] = gid
        groupOfCombo[combo.index] = gid
        groupMembers[gid] = [combo.index]
    }
}

let groupCount = nextGroupID
FileHandle.standardError.write("32通り -> \(groupCount) グループに集約\n".data(using: .utf8)!)
for gid in 0..<groupCount {
    let members = groupMembers[gid]!.sorted()
    let names = members.map { combos[$0].keysAttr.isEmpty ? "none" : combos[$0].keysAttr }
    FileHandle.standardError.write("  keyMap[\(gid)]: \(names)\n".data(using: .utf8)!)
}

// グループの「合成フレーバー」: 無修飾(index0)を含むならnone、shiftのみ(index1)を含むならshift、
// どちらも含まないならplain(生の表をそのまま使う)。
enum Flavor { case none_, shift, plain }

func flavor(for gid: Int) -> Flavor {
    let members = groupMembers[gid]!
    if members.contains(0) { return .none_ }
    if members.contains(1) { return .shift }
    return .plain
}

// MARK: - 7. XML 組み立て

func actionIDForCell(keyCode: Int, groupID: Int) -> String? {
    let rep = groupMembers[groupID]!.min()! // グループ内はどれも同じ生表なので代表1つでよい
    if case .deadTrigger(let raw) = table[keyCode][rep] {
        return triggerActionID[raw]
    }
    switch flavor(for: groupID) {
    case .none_:
        return combiningActionID[keyCode]?[0]
    case .shift:
        return combiningActionID[keyCode]?[1]
    case .plain:
        return nil
    }
}

func plainOutput(keyCode: Int, groupID: Int) -> String? {
    let rep = groupMembers[groupID]!.min()!
    if case .plain(let s) = table[keyCode][rep] {
        return s
    }
    return nil
}

var xml = ""
xml += "<?xml version=\"1.1\" encoding=\"UTF-8\"?>\n"
xml += "<!DOCTYPE keyboard SYSTEM \"file://localhost/System/Library/DTDs/KeyboardLayout.dtd\">\n"
xml += "<keyboard group=\"\(outputGroup)\" id=\"\(outputKeyboardID)\" name=\"\(xmlEscape(outputKeyboardName))\" maxout=\"\(outputMaxout)\">\n"
xml += "    <layouts>\n"
xml += "        <layout first=\"0\" last=\"127\" modifiers=\"commonModifiers\" mapSet=\"ANSI\"/>\n"
xml += "    </layouts>\n"

// modifierMap: 32通り全部を明示的に列挙する(フォールバック頼みにしない)
let defaultGroupID = groupOfCombo[0]! // 無修飾のグループ
xml += "    <modifierMap id=\"commonModifiers\" defaultIndex=\"\(defaultGroupID)\">\n"
for gid in 0..<groupCount {
    xml += "        <keyMapSelect mapIndex=\"\(gid)\">\n"
    for comboIndex in groupMembers[gid]!.sorted() {
        xml += "            <modifier keys=\"\(combos[comboIndex].keysAttr)\"/>\n"
    }
    xml += "        </keyMapSelect>\n"
}
xml += "    </modifierMap>\n"

xml += "    <keyMapSet id=\"ANSI\">\n"
for gid in 0..<groupCount {
    xml += "        <keyMap index=\"\(gid)\">\n"
    for keyCode in 0..<128 {
        if let actionID = actionIDForCell(keyCode: keyCode, groupID: gid) {
            xml += "            <key code=\"\(keyCode)\" action=\"\(actionID)\"/>\n"
        } else if let out = plainOutput(keyCode: keyCode, groupID: gid) {
            xml += "            <key code=\"\(keyCode)\" output=\"\(xmlEscape(out))\"/>\n"
        }
        // .none の場合は key 要素を出さない
    }
    xml += "        </keyMap>\n"
}
xml += "    </keyMapSet>\n"

// actions
xml += "    <actions>\n"
for raw in rawStateOrder {
    let id = triggerActionID[raw]!
    xml += "        <action id=\"\(id)\">\n"
    xml += "            <when state=\"none\" next=\"\(stateNames[raw]!)\"/>\n"
    xml += "        </action>\n"
}
for (id, body) in combiningActionsXML.sorted(by: { $0.key < $1.key }) {
    xml += "        <action id=\"\(id)\">\n"
    xml += body
    xml += "        </action>\n"
}
xml += "    </actions>\n"

// terminators
xml += "    <terminators>\n"
for raw in rawStateOrder {
    xml += "        <when state=\"\(stateNames[raw]!)\" output=\"\(xmlEscape(terminators[raw] ?? ""))\"/>\n"
}
xml += "    </terminators>\n"

xml += "</keyboard>\n"

// MARK: - 出力

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "./USAnywhere.keylayout"

try! xml.write(toFile: outputPath, atomically: true, encoding: .utf8)
FileHandle.standardError.write("書き出し完了: \(outputPath)\n".data(using: .utf8)!)
