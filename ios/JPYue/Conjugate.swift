import Foundation

// MARK: 變化表 (build 71): the forms of a verb or adjective, worked out by rule on the phone (no AI)

struct Conjugation {
    /// name of the form; plain and polite, each as (written, in kana). polite nil: the form has only one
    struct Row: Identifiable {
        let id: String
        let plain: Form?, polite: Form?
    }
    struct Form { let text: String, kana: String }
    var rows: [Row] = []
    /// 尊敬語 / 謙讓語 words used in place of the verb
    var honorific: String?, humble: String?
}

enum Conjugate {
    static func table(_ e: DictEntry) -> Conjugation? {
        // the first meaning that conjugates decides
        for p in e.senses.flatMap(\.pos) {
            if let c = table(word: e.title, kana: e.reading, pos: p) { return c }
        }
        return nil
    }

    static func table(word: String, kana: String, pos: String) -> Conjugation? {
        var word = word, kana = kana, pos = pos
        if pos == "vs" { word += "する"; kana += "する"; pos = "vs-i" }
        guard let a = forms(word, pos), let b = forms(kana, pos), a.count == b.count else { return nil }
        func f(_ x: String?, _ y: String?) -> Conjugation.Form? { x.flatMap { x in y.map { Conjugation.Form(text: x, kana: $0) } } }
        var c = Conjugation(rows: zip(a, b).map { x, y in .init(id: x.0, plain: f(x.1, y.1), polite: f(x.2, y.2)) })
        if let s = special[word] ?? special[kana] { c.honorific = s.0; c.humble = s.1 }
        return c
    }

    /// (尊敬語, 謙讓語), nil: none in common use
    static let special: [String: (String?, String?)] = [
        "行く": ("いらっしゃる", "参る、伺う"), "来る": ("いらっしゃる、お越しになる", "参る"), "いる": ("いらっしゃる", "おる"), "する": ("なさる", "いたす"),
        "食べる": ("召し上がる", "いただく"), "飲む": ("召し上がる", "いただく"), "言う": ("おっしゃる", "申す、申し上げる"), "見る": ("ご覧になる", "拝見する"),
        "知る": ("ご存じだ（知っている）", "存じる"), "くれる": ("くださる", nil), "もらう": (nil, "いただく"), "あげる": (nil, "差し上げる"),
        "聞く": ("お聞きになる", "伺う、お聞きする"), "会う": ("お会いになる", "お目にかかる、お会いする"), "寝る": ("お休みになる", nil),
        "着る": ("お召しになる", nil), "死ぬ": ("お亡くなりになる", nil), "思う": ("お思いになる", "存じる"), "読む": ("お読みになる", "拝読する"),
        "見せる": ("お見せになる", "お目にかける、お見せする"), "尋ねる": ("お尋ねになる", "伺う、お尋ねする"), "訪ねる": ("お訪ねになる", "伺う、お訪ねする"),
        "帰る": ("お帰りになる", nil), "待つ": ("お待ちになる", "お待ちする"), "書く": ("お書きになる", "お書きする"), "話す": ("お話しになる", "お話しする"),
        "使う": ("お使いになる", nil), "買う": ("お買いになる", nil), "送る": ("お送りになる", "お送りする"), "借りる": ("お借りになる", "お借りする、拝借する"),
        "持つ": ("お持ちになる", "お持ちする"), "座る": ("お座りになる、お掛けになる", nil), "受ける": ("お受けになる", "お受けする"), "伝える": ("お伝えになる", "お伝えする、申し伝える")]

    /// no 可能形: they already say "can", or nobody does them on purpose
    private static let noPotential: Set<String> = ["分かる", "わかる", "できる", "出来る", "要る"]

    typealias R = (String, String?, String?)

    static func forms(_ w: String, _ pos: String) -> [R]? {
        guard let last = w.last else { return nil }
        let s = String(w.dropLast())
        if pos == "adj-i" || pos == "adj-ix" {
            guard last == "い" else { return nil }
            // いい conjugates as よい
            let t = pos == "adj-ix" && w.hasSuffix("いい") ? String(w.dropLast(2)) + "よ" : s
            return [("現在式", w, w + "です"), ("否定", t + "くない", t + "くないです"), ("過去式", t + "かった", t + "かったです"), ("過去否定", t + "くなかった", t + "くなかったです"),
                    ("て形", t + "くて", nil), ("副詞（〜く）", t + "く", nil), ("假定（ば）", t + "ければ", nil), ("假定（たら）", t + "かったら", nil)]
        }
        if pos == "adj-na" {
            return [("現在式", w + "だ", w + "です"), ("否定", w + "じゃない", w + "ではありません"), ("過去式", w + "だった", w + "でした"), ("過去否定", w + "じゃなかった", w + "ではありませんでした"),
                    ("て形", w + "で", nil), ("修飾名詞（〜な）", w + "な", nil), ("副詞（〜に）", w + "に", nil), ("假定（なら）", w + "なら", nil)]
        }
        /// a: before ない, i: before ます, t: て form, ba, vol: 意向, imp: 命令, pot/pas/cau: 可能, 受身, 使役
        func verb(nai: String, i: String, te: String, ba: String, vol: String?, imp: String?, pot: String?, pas: String?, cau: String?) -> [R] {
            let ta = String(te.dropLast()) + (te.hasSuffix("で") ? "だ" : "た")
            func ru(_ x: String?) -> String? { x.map { String($0.dropLast()) + "ます" } }
            let past = String(nai.dropLast()) + "かった"
            var r: [R] = [("辭書形／ます形", w, i + "ます"), ("否定（ない形）", nai, i + "ません"), ("過去（た形）", ta, i + "ました"), ("過去否定", past, i + "ませんでした"),
                          ("て形", te, nil), ("正在／狀態（ている）", te + "いる", te + "います")]
            if vol != nil { r.append(("想做（たい）", i + "たい", i + "たいです")) }
            if let pot { r.append(("可能形", pot, ru(pot))) }
            if let vol { r.append(("意向形", vol, i + "ましょう")) }
            r += [("假定（ば）", ba, nil), ("假定（たら）", ta + "ら", nil)]
            if let imp { r.append(("命令形", imp, i + "なさい")) }
            if vol != nil { r.append(("禁止形", w + "な", te + "はいけません")) }
            if let pas { r.append(("受身形（被動）", pas, ru(pas))) }
            if let cau {
                r.append(("使役形", cau, ru(cau)))
                r.append(("使役受身形", String(cau.dropLast()) + "られる", String(cau.dropLast()) + "られます"))
            }
            return r
        }
        if pos.hasPrefix("v1") {
            guard last == "る" else { return nil }
            let can = !noPotential.contains(w)
            return verb(nai: s + "ない", i: s, te: s + "て", ba: s + "れば", vol: can ? s + "よう" : nil, imp: pos == "v1-s" ? s : can ? s + "ろ" : nil,
                        pot: can ? s + "られる" : nil, pas: can ? s + "られる" : nil, cau: can ? s + "させる" : nil)
        }
        if pos == "vk" {
            guard w.hasSuffix("来る") || w.hasSuffix("くる") else { return nil }
            // 来 is read こ, き or く: only the kana changes
            let kanji = w.hasSuffix("来る"), h = String(w.dropLast(2))
            let ko = h + (kanji ? "来" : "こ"), ki = h + (kanji ? "来" : "き"), ku = h + (kanji ? "来" : "く")
            return verb(nai: ko + "ない", i: ki, te: ki + "て", ba: ku + "れば", vol: ko + "よう", imp: ko + "い", pot: ko + "られる", pas: ko + "られる", cau: ko + "させる")
        }
        if pos == "vs-i" {
            guard w.hasSuffix("する") else { return nil }
            let h = String(w.dropLast(2))
            return verb(nai: h + "しない", i: h + "し", te: h + "して", ba: h + "すれば", vol: h + "しよう", imp: h + "しろ", pot: h + "できる", pas: h + "される", cau: h + "させる")
        }
        // 愛する: like す-verbs in ない, 受身, 使役
        if pos == "vs-s" {
            guard w.hasSuffix("する") else { return nil }
            let h = String(w.dropLast(2))
            return verb(nai: h + "さない", i: h + "し", te: h + "して", ba: h + "すれば", vol: h + "そう", imp: h + "せ", pot: h + "せる", pas: h + "される", cau: h + "させる")
        }
        guard pos.hasPrefix("v5"), let g = rows[last] else { return nil }
        if pos == "v5r-i" {
            // ある: ない, and no form for doing it on purpose
            guard w.hasSuffix("ある") || w.hasSuffix("有る") || w.hasSuffix("在る") else { return nil }
            return verb(nai: String(w.dropLast(2)) + "ない", i: s + "り", te: s + "って", ba: s + "れば", vol: nil, imp: nil, pot: nil, pas: nil, cau: nil)
        }
        let te = pos == "v5k-s" ? s + "って" : pos == "v5u-s" ? w + "て" : s + g.te
        let can = !noPotential.contains(w)
        if pos == "v5aru" {
            return verb(nai: s + "らない", i: s + "い", te: s + "って", ba: s + "れば", vol: nil, imp: s + "い", pot: nil, pas: nil, cau: nil)
        }
        return verb(nai: s + g.a + "ない", i: s + g.i, te: te, ba: s + g.e + "ば", vol: can ? s + g.o + "う" : nil, imp: can ? s + g.e : nil,
                    pot: can ? s + g.e + "る" : nil, pas: can ? s + g.a + "れる" : nil, cau: can ? s + g.a + "せる" : nil)
    }

    private static let rows: [Character: (a: String, i: String, e: String, o: String, te: String)] = [
        "う": ("わ", "い", "え", "お", "って"), "く": ("か", "き", "け", "こ", "いて"), "ぐ": ("が", "ぎ", "げ", "ご", "いで"), "す": ("さ", "し", "せ", "そ", "して"),
        "つ": ("た", "ち", "て", "と", "って"), "ぬ": ("な", "に", "ね", "の", "んで"), "ぶ": ("ば", "び", "べ", "ぼ", "んで"), "む": ("ま", "み", "め", "も", "んで"),
        "る": ("ら", "り", "れ", "ろ", "って")]
}
