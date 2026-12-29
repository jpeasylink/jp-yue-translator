import Combine
import Foundation

// MARK: 📚 日文課程 — a course from N5 to N1 (build 35)
//
// The plan (levels, lessons, grammar points) is written into the app: pattern names are common knowledge,
// arranged so each lesson builds on the ones before. JLPT has published no official lists since 2010, so the
// levels are approximate. Each lesson's words, explanations, examples and exercises are written by the AI the
// first time the lesson is opened, then kept on the phone for good (works offline, stays the same).

struct CourseLesson: Identifiable, Hashable {
    let level: String     // "N5"
    let n: Int            // 1-based within the level
    let title: String     // Cantonese
    let theme: String     // what the words are about (Cantonese)
    let grammar: [String] // pattern names
    var id: String { "\(level)-\(n)" }
}

enum Syllabus {
    static let levels = ["N5", "N4", "N3", "N2", "N1"]
    /// 進階專題 (build 53+): topic packs after N1, written into the app; no level test
    static let packs = ["P1", "P2", "P3", "P4", "P5", "P6", "P7"]
    static var packName: [String: String] { ["P1": L("商務日文與敬語"), "P2": L("醫療・睇醫生"), "P3": L("租屋・生活手續"), "P4": L("買車・揸車"), "P5": L("餐飲・酒店"), "P6": L("日本旅遊"), "P7": L("代購・購物")] }
    static let packIcon: [String: String] = ["P1": "briefcase", "P2": "cross.case", "P3": "house", "P4": "car", "P5": "fork.knife", "P6": "airplane", "P7": "bag"]
    static func isPack(_ lv: String) -> Bool { lv.hasPrefix("P") }
    /// N5 … N1, or the pack's name
    static func name(_ lv: String) -> String { packName[lv] ?? lv }
    static var levelNote: [String: String] { [
        "N5": L("入門：平假名片假名、基本句型、日常生字"),
        "N4": L("初級：普通形、て形應用、條件、授受、敬語入門"),
        "N3": L("中級：日常同新聞常用表達、推測、限定"),
        "N2": L("中高級：商務同文章常用文法"),
        "N1": L("高級：書面語、正式場合、評論文章"),
        "P7": L("喺日本買嘢同做代購：店舖、退稅、網購同二手平台、限定品抽籤、寄貨、同供應商傾生意、退換貨、客服查詢。"),
        "P6": L("喺日本旅行：機場入境、火車新幹線、巴士的士、問路、景點門票、神社寺廟、天氣同季節活動、旅途問題。"),
        "P5": L("喺日本食飯同住酒店：訂枱、點菜、過敏、居酒屋、埋單、訂房、酒店服務、旅館同溫泉。"),
        "P4": L("喺日本買車同揸車：揀車、講價、手續、保險、驗車、入油、泊車、交通規則、意外同租車。"),
        "P3": L("喺日本生活：搵屋、簽約、搬屋、區役所、銀行、手機、倒垃圾、屋企維修同退租。"),
        "P2": L("喺日本睇醫生：預約、講症狀、檢查、藥房、睇牙、急症同住院，小朋友同婦科。"),
        "P1": L("同日本公司、供應商打交道：電話、電郵、報價、請求、道歉、開會，同埋尊敬語、謙讓語點樣用啱。"),
    ] }

    /// "title|theme|grammar;grammar;..."
    private static let raw: [String: [String]] = [
        "N5": [
            "自我介紹|人、國籍、職業|AはBです;AはBではありません;〜ですか（疑問句）;の（所屬）",
            "呢個係乜|身邊嘅物件|これ・それ・あれ・どれ;この・その・あの・どの;も（都係）",
            "喺邊度|地方、樓層、屋企|ここ・そこ・あそこ・どこ;〜に あります／います;〜や〜など",
            "幾點|時間、星期、日子|〜時〜分;〜から〜まで;に（時間）",
            "去邊度|交通、出街|〜へ／に 行きます;で（交通工具）;と（同人一齊）",
            "食飯|食物、飲品|を（動作對象）;〜ます／ません／ました／ませんでした;で（喺度做）",
            "形容詞|描述嘢|い形容詞;な形容詞;とても・あまり〜ない",
            "鍾意同識|興趣、技能|〜が好きです／嫌いです;〜が上手です／下手です;〜が分かります",
            "有幾多|家庭、數量|〜があります／います;數量詞（つ・人・枚・本）;だけ",
            "約人|邀請、約會|〜ませんか;〜ましょう;〜ましょうか",
            "想要|買嘢|〜がほしいです;〜たいです;〜に行きます（目的）",
            "て形|日常動作|て形嘅變法;〜てください;〜ています（進行中）",
            "可以同唔可以|規則、許可|〜てもいいです;〜てはいけません;〜て、〜（連續動作）",
            "ない形|規則、義務|ない形嘅變法;〜ないでください;〜なければなりません",
            "辭書形同た形|經驗、能力|辭書形;〜ことができます;〜たことがあります;〜たり〜たりします",
            "比較|天氣、季節|〜より〜のほうが;〜の中で〜が一番;〜でしょう",
        ],
        "N4": [
            "普通形|同朋友傾偈|普通形（丁寧形↔普通形）;〜と思います;〜と言いました",
            "名詞修飾|描述人同物|動詞句修飾名詞;〜時;〜前に／〜後で",
            "可能形|能力|可能形;〜ようになりました;〜ながら",
            "意向形|計劃|意向形（〜よう）;〜ようと思っています;〜つもりです;〜予定です",
            "如果|條件|〜たら;〜ば;〜と（自然結果）;〜なら",
            "送嘢|禮物、幫手|あげる・くれる・もらう;〜てあげる;〜てくれる;〜てもらう",
            "睇落|天氣、新聞|〜そうです（樣子）;〜そうです（聽講）;〜ようです;〜らしいです",
            "被動|公司、事件|受身形;迷惑の受身（被麻煩）",
            "使役|屋企、公司|使役形;使役受身;〜させていただけませんか",
            "敬語入門|招呼客人|尊敬語（いらっしゃる等）;謙譲語（参る等）;お〜になります;お〜します",
            "自他動詞|狀態|自動詞・他動詞;〜ています（結果狀態）;〜てあります;〜ておきます",
            "理由同目的|解釋原因|〜ので;〜のに（但係）;〜ために;〜ように",
            "做完|生活|〜てしまいます;〜ところです;〜たばかりです",
            "程度|意見|〜すぎます;〜やすい／にくい;〜し、〜し;〜かどうか",
        ],
        "N3": [
            "時間關係|日常|〜うちに;〜間／間に;〜とたん（に）;〜たびに",
            "變化同決定|成長、決定|〜ようにする;〜ことになる;〜ことにする;〜ばかり",
            "判斷|推理|〜はずだ;〜わけだ;〜わけがない;〜に違いない",
            "原因|新聞|〜おかげで;〜せいで;〜によって;〜から（起點、原料）",
            "但係|意見|〜くせに;〜ても;〜ながらも;〜にしては",
            "限定|程度|〜しか〜ない;〜ばかりでなく;〜だけでなく;〜さえ",
            "聽講|消息|〜って;〜ということだ;〜とか;〜とのことだ",
            "好似|描述|〜みたい;〜ように（好似）;〜らしい（典型）;〜っぽい",
            "立場|評價|〜として;〜にとって;〜に対して;〜について",
            "假設|條件|〜としたら;〜場合は;〜さえ〜ば;〜ないと",
            "動作狀態|動作|〜っぱなし;〜かけ;〜きる;〜ようとする",
            "強調|感受|〜ほど;〜くらい;〜ことに;〜ものだ",
            "範圍|範圍、題目|〜から〜にかけて;〜を中心に;〜に関して;〜を通じて",
            "建議|商量|〜てほしい;〜たらどうですか;〜べきだ;〜ことはない",
        ],
        "N2": [
            "時點|商務|〜際に;〜に際して;〜次第;〜以来",
            "根據|報告|〜に基づいて;〜をもとに;〜に沿って;〜に応じて",
            "讓步|議論|〜にもかかわらず;〜ものの;〜とはいえ;〜からといって",
            "限度|判斷|〜限り;〜に限らず;〜にすぎない;〜ことか",
            "必然|結論|〜ざるを得ない;〜ないわけにはいかない;〜に決まっている;〜しかない",
            "傾向|社會|〜がちだ;〜気味;〜傾向がある;〜つつある",
            "並列|描述|〜にしても〜にしても;〜やら〜やら;〜も〜ば〜も;〜といい〜といい",
            "比較基準|比較|〜に比べて;〜わりに;〜だけあって;〜にしては（N2）",
            "可能性|推測|〜かねない;〜おそれがある;〜得る;〜かねる",
            "結果|工作|〜あげく;〜末に;〜きり;〜一方だ",
            "附加|補充|〜上に;〜うえで;〜に加えて;〜ばかりか",
            "對象|社會議題|〜をめぐって;〜にかかわる;〜にかかわらず;〜を問わず",
            "感情|心情|〜てならない;〜てしょうがない;〜ずにはいられない;〜ものか",
            "書面語|文章|〜につき;〜につれて;〜に伴って;〜とともに",
        ],
        "N1": [
            "一…就|正式場合|〜や否や;〜が早いか;〜なり;〜そばから",
            "唯有|評論|〜をおいて;〜ならでは;〜に限ったことではない;〜のみならず",
            "即使|議論|〜といえども;〜であれ;〜とあって;〜ながらも（N1）",
            "連…都|文章|〜たりとも;〜すら;〜だに;〜にして",
            "不得不|判斷|〜を禁じ得ない;〜を余儀なくされる;〜ずにはおかない;〜ないではすまない",
            "極之|描述|〜極まる;〜の至り;〜の極み;〜といったらない",
            "條件|假設|〜とあれば;〜ものなら;〜ようものなら;〜なくしては",
            "值得|批評|〜に足る;〜に堪えない;〜に堪える;〜までもない",
            "樣子|描述|〜めく;〜ぶる;〜んばかり;〜ともなく",
            "視乎|文章|〜いかんで;〜いかんによらず;〜をよそに;〜を皮切りに",
            "結局|敘述|〜始末だ;〜に至る;〜ずじまい;〜に至っては",
            "書面慣用|書面|〜べく;〜べからず;〜まじき;〜んがため",
        ],
        "P1": [
            "敬語的基本|敬語三種、尊敬語同謙讓語嘅特別動詞|尊敬語の特別な動詞;謙譲語の特別な動詞;お／ご〜いただく;〜させていただく（使い方）",
            "初次見面同交換名片|自我介紹、名片、公司同職位嘅叫法|弊社・御社・貴社;社内の人を社外で呼ぶとき;〜と申します・〜でございます;よろしくお願いいたします（場面別）",
            "接聽電話|轉駁、留言、覆電話|ただいま席を外しております;〜でしょうか（丁寧な確認）;申し伝えます・お伝えいたします;恐れ入りますが",
            "商務電郵|開頭、結尾、附件、跟進|お世話になっております;〜いただけますと幸いです;〜のほどよろしくお願いいたします;取り急ぎ〜まで",
            "請求同婉拒|查詢庫存、預留、發貨、婉拒|〜ていただけないでしょうか;〜てもよろしいでしょうか;お手数ですが・恐縮ですが;〜かねます（丁寧な断り）",
            "報價同講價|報價、折扣、付款條件、交貨期|〜でしたら（条件の提示）;〜で検討いたします;〜いただけると助かります;〜は難しいかと存じます",
            "道歉同處理投訴|出錯、延誤、退換貨、賠償|申し訳ございません（程度の違い）;ご迷惑をおかけし〜;今後このようなことがないよう;〜につきましては",
            "開會同約時間|會議、意見、確認、約時間|〜と存じます;〜ではないでしょうか;ご都合はいかがでしょうか;〜ということでよろしいでしょうか",
        ],
        "P2": [
            "預約同登記|打電話預約、初診、保險證、問診票、揀科|用件の切り出し（〜たいのですが）;持ち物・手続きの確認;診療科の選び方",
            "講症狀|痛、發燒、咳、頭暈、肚痛等身體唔舒服|痛みの表し方（ズキズキ・チクチク等）;〜気味・〜っぽい（症状）;経過の伝え方（いつから・どのくらい）",
            "身體部位同受傷|身體部位、跌傷、扭傷、燒傷、割傷|けがの言い方（ぶつける・ひねる等）;〜てしまって（けがの経緯）;〜と痛い・〜ときに痛い",
            "睇醫生同檢查|診症、驗血、照X光、病名、診斷|医師の指示（〜てください・〜ないでください）;診断の言い方（〜でしょう・〜かもしれません）;〜の疑いがあります",
            "藥房同食藥|處方、藥房、食藥方法、副作用、敏感|服用の指示（食後・〜時間おき）;〜ようにしてください（生活の注意）;アレルギー・持病の伝え方",
            "睇牙同睇眼|牙痛、補牙、洗牙、近視、隱形眼鏡、眼藥水|〜がしみる・〜がうずく;〜が欠けた・〜が取れた;〜が合わない（眼鏡・薬）",
            "急症同住院|119、救護車、急症室、住院、做手術、探病|緊急時の伝え方（119番通報）;助けを求める言い方;入院・手術の説明を聞く",
            "小朋友、婦科同身體檢查|兒科、打針、懷孕、產檢、健康檢查|子どもの症状の伝え方;予約・健診の申し込み;確認したいことの聞き方（〜かどうか・〜でしょうか）",
        ],
        "P3": [
            "搵屋同睇樓|地產舖、間隔、租金、按金禮金、交通|希望条件の伝え方（〜以内・〜がいい）;〜付き・〜込み・〜別;内見の申し込み",
            "簽約同入住|租約、擔保人、擔保公司、火險、交鎖匙|契約内容の確認（〜ということでしょうか）;費用の内訳を聞く;禁止事項の言い方（〜禁止・〜不可）",
            "搬屋同水電煤|搬屋公司、開水電煤、上網、電器|使用開始・停止の申し込み;〜までに済ませる（期限）;立ち会いの日時を決める",
            "區役所手續|住民登記、在留卡、個人編號、國民健康保險、年金|窓口での用件の言い方;必要書類の確認;手続きの順番（〜てから・〜た後で）",
            "銀行同手提電話|開戶、印鑑、轉賬、提款卡、電話月費計劃|口座開設・解約の申し出;できない理由を聞く;プランの比較（〜と〜はどう違いますか）",
            "倒垃圾同鄰居|垃圾分類、收集日、噪音、管理規則|ごみ出しのルール（〜の日に出す）;苦情をやわらかく伝える;〜ないようにお願いします",
            "屋企出問題|漏水、冇熱水、壞咗、維修、管理公司|故障の伝え方（〜が出ない・〜が壊れた）;修理の依頼と日程;費用負担の確認",
            "退租同搬走|退租通知、還原、退按金、轉地址|解約の申し出（〜付けで退去したい）;原状回復と敷金の話;転出・転居の届け出",
        ],
        "P4": [
            "睇車同揀車|新車、二手車、車款、年份、里數、預算|予算と条件の伝え方（車選び）;〜より〜のほうが（比較して選ぶ）;在庫車・取り寄せの確認",
            "試車同講價|試車、配備、報價單、下訂、交車日|試乗の申し込み;見積もりの内訳を確認する;値引きの交渉（〜くらいになりませんか）",
            "手續同保險|車庫證明、登記、車牌、強制保險、自選保險|必要書類と手続きの流れ;補償内容を聞く（〜は補償されますか）;〜に加入する・〜を付ける（保険）",
            "驗車同維修|車檢、定期檢查、輪胎、機油、修車廠|点検・整備の依頼;不具合の伝え方（〜から音がする）;費用と期間の確認（〜でどのくらい）",
            "入油同泊車|油站、自助加油、停車場、咪錶、時租|セルフスタンドの言葉;駐車のルール（〜禁止・〜可）;料金の聞き方（〜分いくら）",
            "揸車同交通規則|路牌、車速限制、罰款、扣分、駕駛執照|標識の読み方（止まれ・徐行等）;違反・反則の言い方;免許の手続き（国際免許・外免切替）",
            "意外同故障|撞車、報警、保險公司、拖車、道路救援|事故直後の伝え方;警察・保険会社への連絡;ロードサービスを呼ぶ",
            "賣車同租車|收車估價、名義變更、租車、還車|買取査定の依頼;レンタカーの予約と返却;オプションと追加料金の確認",
        ],
        "P5": [
            "訂枱同入座|訂位、人數、時間、包廂、吸煙、等位|予約の電話（〜名で〜時から）;空席・待ち時間の確認;席の希望を伝える（〜席がいい）",
            "睇餐牌同點菜|套餐、單點、推介、份量、加購、飲品|おすすめを聞く（何がおすすめですか）;注文の言い方（〜を〜つ・〜で）;量と辛さの調整（少なめ・控えめ）",
            "飲食限制同過敏|過敏原、素食、清真、走某樣、成分|アレルギーを伝える（〜が食べられません）;〜抜き・〜なしでお願いします;原材料を確認する（〜は入っていますか）",
            "居酒屋同飲酒|飲放題、先付、乾杯、清酒、燒酎、最後點餐|居酒屋の決まり文句（とりあえず・お通し）;飲み放題・ラストオーダーの確認;お酒の選び方（辛口・甘口・ロック）",
            "埋單同投訴|分單、找數、服務費、上錯菜、等太耐|会計の言い方（別々・まとめて）;問題をやわらかく伝える（〜ようなんですが）;お店からのお詫びへの返事",
            "訂酒店同Check-in|房型、早餐、入住、證件、按金、行李寄存|予約内容の確認（〜で予約している〜です）;チェックイン・チェックアウトの手続き;荷物の預け・受け取り",
            "酒店服務同問題|房間設備、加床、毛巾、冷氣、嘈、轉房|備品・サービスのお願い（〜をもう一つ）;不具合の伝え方（〜がつかない・〜が出ない）;部屋の変更をお願いする",
            "旅館同溫泉|和室、浴衣、會席料理、大浴場、紋身、門禁|旅館の過ごし方（夕食・布団・門限）;温泉のマナー（〜てはいけない・〜ご遠慮ください）;仲居さんとの会話（お世話になります）",
        ],
        "P6": [
            "機場同入境|入境審查、海關、轉機、行李轉盤、免稅、手提行李|入国審査での受け答え（〜の目的で〜日間）;税関・申告の言い方（〜は持っていますか）;乗り継ぎ・搭乗の案内を聞き取る",
            "坐火車同新幹線|指定席、自由席、換乘、月台、IC卡、轉車|切符の買い方（〜まで〜枚）;乗り換えを聞く（〜へはどう行けば）;車内・駅のアナウンスを聞き取る",
            "巴士同的士|巴士站、整理券、按鈴、的士站、目的地、車資|バスの乗り方（〜で降ります）;タクシーで行き先を伝える（〜までお願いします）;料金・時間を確認する（〜くらいかかりますか）",
            "問路同旅遊資訊|觀光案內所、地圖、出口、步行、路線、優惠券|道の尋ね方（〜はどちらですか）;道案内を理解する（〜を右に曲がって）;おすすめ・情報を聞く（〜はありますか）",
            "景點同門票|入場券、預約制、營業時間、休館日、導賞、排隊|入場・チケットの確認（〜は予約が必要ですか）;〜てもいいですか・〜はご遠慮ください（ルール）;待ち時間・混雑を聞く",
            "神社同寺廟|參拜、鳥居、御守、御朱印、抽籤、香錢|参拝の作法を聞く（〜はどうすればいいですか）;お守り・御朱印を頂く（〜をお願いします）;お寺・神社の言葉（〜てはいけない場所）",
            "天氣同季節活動|天氣預報、颱風、賞花、紅葉、祭典、煙花|天気予報を聞き取る（〜でしょう・〜おそれ）;季節の行事を話す（〜の時期・見頃）;予定変更（〜のため中止・延期）",
            "旅途中出問題|失物、延誤、停駛、錯過車、退款、證明書|遺失物の届け出（〜をなくしてしまいました）;運休・遅延への対応（振替・払い戻し）;証明書をお願いする（〜をいただけますか）",
        ],
        "P7": [
            "喺店舖買嘢|尺碼、試身、顏色、存貨、調貨、包裝|サイズ・色の在庫を聞く（〜はありますか）;試着・試用のお願い（〜てみてもいいですか）;取り寄せ・取り置きを頼む",
            "付款同退稅|免稅、護照、消耗品、一般物品、付款方式、收據|免税手続きの流れ（〜を見せてください）;支払い方法を聞く・伝える（〜は使えますか）;領収書・明細のお願い（宛名・但し書き）",
            "網購同二手平台|上架、購入、交易、評價、講價、取消|フリマアプリでの取引メッセージ;値下げ・購入前の質問（〜は可能でしょうか）;取引後の連絡（発送しました・受け取りました）",
            "限定品同抽籤|抽籤販賣、整理券、限購、發售日、轉賣、補貨|抽選・発売の情報を確認する;購入制限の言い方（お一人様〜点まで）;再入荷・入荷予定を聞く",
            "寄貨同運送|速遞、運單、到付、改派、海外寄送、報關|発送の手続き（〜で送りたいんですが）;再配達・日時指定の依頼;海外発送・内容品の申告",
            "同供應商傾生意|批發、入貨、最低訂購量、報價、交期、樣辦|取引条件を聞く（卸価格・最低ロット）;見積もり・納期の交渉（〜までに可能でしょうか）;新規取引のお願い（お取引させていただけないでしょうか）",
            "退貨換貨同欠品|退貨、換貨、初期不良、瑕疵、缺貨、取消訂單|返品・交換の申し出（〜が届いたのですが）;不良・破損の伝え方（〜に傷がありました）;欠品・キャンセルへの対応",
            "客服查詢|訂單編號、查詢、庫存確認、發票、會員、積分|問い合わせの切り出し（〜についてお伺いしたいのですが）;注文内容の確認と変更;ポイント・会員サービスを聞く",
        ],
    ]

    /// in the user's language (國語: zh-titles.json, build 46); worked out again when it changes
    static var lessons: [String: [CourseLesson]] {
        let key = Me.lang.rawValue + (Me.hans ? "s" : "")
        if let c = cache, c.key == key { return c.lessons }
        var out: [String: [CourseLesson]] = [:]
        for (lv, rows) in raw {
            out[lv] = rows.enumerated().map { i, r in
                let p = r.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                return CourseLesson(level: lv, n: i + 1, title: CourseZh.label(p[0]), theme: CourseZh.label(p[1]),
                                    grammar: p[2].split(separator: ";").map { CourseZh.label(String($0)) })
            }
        }
        cache = (key, out)
        return out
    }
    nonisolated(unsafe) private static var cache: (key: String, lessons: [String: [CourseLesson]])?

    static var all: [CourseLesson] { (levels + packs).flatMap { lessons[$0] ?? [] } }
    static func lesson(_ id: String) -> CourseLesson? { all.first { $0.id == id } }
    static func next(after id: String) -> CourseLesson? {
        let a = all
        guard let i = a.firstIndex(where: { $0.id == id }), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
}

// MARK: content written by the AI, kept on the phone

/// Japanese with inline readings "学生[がくせい]", as the AI writes it
struct JaLine: Codable, Hashable {
    var ja: String = ""
    var yue: String = ""
    var text: String { Furigana.parse(ja).text }
    var rb: [[String]] { Furigana.parse(ja).pairs }
}

struct CourseWord: Codable, Hashable, Identifiable {
    var w: String          // with readings
    var pos: String = ""
    var yue: String
    var ex: JaLine = JaLine()
    var id: String { Furigana.parse(w).text }
}

struct CourseGrammar: Codable, Hashable, Identifiable {
    var p: String           // the pattern
    var meaning: String = ""
    var form: String = ""   // 接續
    var yue: String = ""    // explanation
    var mistake: String = ""
    var ex: [JaLine] = []
    var id: String { p }
}

struct QuizItem: Codable, Hashable, Identifiable {
    var kind: String = "mc"     // mc, fill, listen, read, order (put the pieces of a sentence in order)
    var q: String = ""          // may hold Japanese with readings
    var audio: String? = nil    // listen: what is read out
    var choices: [String] = []
    var answer: Int = 0
    var why: String = ""
    /// the question tests the reading itself: readings stay hidden until it is answered (build 38)
    var rq: Bool = false
    /// listening: the Cantonese meaning of what is read out, shown after answering
    var audioYue: String? = nil
    /// order: the sentence in pieces, in the right order (each piece may carry readings)
    var parts: [String] = []
    /// the grammar point it practises (as in the syllabus), if any
    var g: String? = nil
    /// set on a copy whose options were shuffled: the id of the item as written, to remember mistakes by
    var base: String? = nil
    var id: String { kind + q + (audio ?? "") + choices.joined() + parts.joined() }
    var key: String { base ?? id }

    /// a copy with the options in a new random order (build 40)
    func shuffled() -> QuizItem {
        var c = self
        c.base = id
        if kind != "order", choices.count > 1, choices.indices.contains(answer) {
            let perm = Array(choices.indices).shuffled()
            c.choices = perm.map { choices[$0] }
            c.answer = perm.firstIndex(of: answer) ?? answer
        }
        return c
    }
}

/// which questions a practice session asks (build 40)
enum Practice {
    /// n items, at random without repeats; one answered wrong before is likelier to come up
    static func draw(_ items: [QuizItem], n: Int, misses: (QuizItem) -> Int) -> [QuizItem] {
        // weighted sampling without replacement: keep the n largest u^(1/w)
        items.map { q -> (Double, QuizItem) in
            let w = 1.0 + 3.0 * Double(min(misses(q), 3))
            return (pow(Double.random(in: 0.0001...1), 1 / w), q)
        }
        .sorted { $0.0 > $1.0 }.prefix(n).map { $0.1 }
    }
}

struct LessonContent: Codable, Hashable {
    var vocab: [CourseWord] = []
    var grammar: [CourseGrammar] = []
    var quiz: [QuizItem] = []
    /// 延伸生字 (build 41): more words on the lesson's theme towards the level's full scope, with their own practice
    var extra: [CourseWord] = []
    var extraQuiz: [QuizItem] = []
}

struct LevelTest: Codable, Hashable {
    var passage: String = ""    // a short text for the reading questions, with readings
    var items: [QuizItem] = []
}

/// a card to review: one word or grammar point
struct SRSCard: Codable, Hashable, Identifiable {
    var id: String              // "w:学生" / "g:AはBです" / "d:1358280" (saved from the dictionary, build 71) / "s:<uuid>" (StuckCards)
    var lesson: String
    var front: String           // Japanese with readings, or the pattern
    var back: String            // Cantonese meaning
    var extra: String = ""      // an example with readings
    var ease = 2.5
    var interval = 0.0          // days
    var reps = 0
    var due = Date()
}

struct CourseProgress: Codable {
    var done: [String: Int] = [:]       // lesson id → best quiz score (%)
    var tests: [String: Int] = [:]      // level → best level-test score (%)
    var last: String? = nil             // last lesson opened
    var start = "N5"                    // level chosen to start at
}

// MARK: storage (Application Support/course: in iPhone backups, nothing deleted by the app)

enum CourseStore {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("course")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func read<T: Decodable>(_ name: String, _ t: T.Type) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(t, from: d)
    }
    static func write<T: Encodable>(_ v: T, _ name: String) {
        if let d = try? JSONEncoder().encode(v) { try? d.write(to: dir.appendingPathComponent(name), options: .atomic) }
    }
}

// MARK: what the AI is asked

enum CoursePrompt {
    static let teacher = """
    You are an experienced Japanese teacher writing a course for Hong Kong Cantonese speakers, from JLPT N5 to N1.
    All explanations and meanings must be colloquial Hong Kong Cantonese in Traditional Chinese (係、唔、咗、嘅、喺、佢、啲), not Mandarin.
    Write everything yourself; do not copy any textbook.
    """

    static func lesson(_ l: CourseLesson, earlier: [String]) -> String {
        let known = earlier.suffix(400).joined(separator: "、")
        return teacher + """

        Write lesson \(l.level)-\(l.n) 「\(l.title)」. Level: about JLPT \(l.level). Vocabulary theme: \(l.theme).
        Grammar points, in this order: \(l.grammar.joined(separator: " / "))
        Words the learner has already met (do not teach them again; you may use them in examples): \(known.isEmpty ? "none yet" : known)

        1. "vocab": 15 useful \(l.level)-level words for the theme that are not in the list above. For each: "w" the word,
           "pos" part of speech in Cantonese (名詞、動詞（五段）、い形容詞…), "yue" the Cantonese meaning,
           "ex" one short example sentence at this level {"ja": "...", "yue": "..."}.
        2. "grammar": one entry per grammar point above, in order. For each: "p" the pattern, "meaning" a short Cantonese meaning,
           "form" how it attaches (接續, e.g. 動詞て形＋ください), "yue" a clear explanation in Cantonese (2–4 sentences,
           compare with Cantonese where it helps), "mistake" a common mistake Cantonese speakers make and the fix,
           "ex" 3 example sentences {"ja", "yue"} from simple to natural everyday use.
        3. "quiz": 8 questions on this lesson's words and grammar:
           3 × "mc" (choose the right word or meaning), 3 × "fill" (a Japanese sentence with ＿＿ for the missing grammar
           or word; choices are what goes in the gap), 2 × "listen" ("audio" is a short Japanese sentence that is read out,
           "q" asks what it means; choices in Cantonese). Each: "q", 4 "choices", "answer" the 0-based index of the right
           choice (vary its position), "why" a one-sentence Cantonese explanation.

        Keep to \(l.level) vocabulary and grammar in examples (earlier levels are fine).
        In every "w", "ex.ja", grammar "ex.ja", "q" and "audio" field, \(Furigana.inlineRule)
        "choices" are plain text without readings.
        Reply with ONLY a JSON object:
        {"vocab":[{"w":"","pos":"","yue":"","ex":{"ja":"","yue":""}}],"grammar":[{"p":"","meaning":"","form":"","yue":"","mistake":"","ex":[{"ja":"","yue":""}]}],"quiz":[{"kind":"mc","q":"","audio":null,"choices":["","","",""],"answer":0,"why":""}]}
        """
    }

    static func moreWords(_ l: CourseLesson, earlier: [String]) -> String {
        teacher + """

        More vocabulary for lesson \(l.level)-\(l.n) 「\(l.title)」, theme: \(l.theme), level about JLPT \(l.level).
        Words already taught (do not repeat): \(earlier.suffix(500).joined(separator: "、"))
        Give 15 more useful \(l.level)-level words, each with "w", "pos" (Cantonese), "yue", "ex" {"ja","yue"}.
        In every "w" and "ex.ja" field, \(Furigana.inlineRule)
        Reply with ONLY a JSON object: {"vocab":[{"w":"","pos":"","yue":"","ex":{"ja":"","yue":""}}]}
        """
    }

    static func test(level: String, grammar: [String], words: [String]) -> String {
        teacher + """

        Write an end-of-level mock test for about JLPT \(level), using this level's grammar: \(grammar.joined(separator: " / "))
        and words such as: \(words.shuffled().prefix(150).joined(separator: "、"))
        "passage": a short \(level)-level Japanese text (\(level == "N5" || level == "N4" ? "4–6 sentences" : "8–12 sentences")).
        "items": 20 questions: 6 × "mc" vocabulary, 6 × "fill" grammar (sentence with ＿＿), 4 × "read" about the passage
        (questions in Cantonese), 4 × "listen" ("audio" a Japanese sentence or short exchange read out; question and choices in Cantonese).
        Each: "kind", "q", "audio" (null unless listen), 4 "choices", "answer" (0-based, vary it), "why" (Cantonese).
        In "passage", "q" and "audio", \(Furigana.inlineRule) "choices" are plain text.
        Reply with ONLY a JSON object: {"passage":"","items":[{"kind":"mc","q":"","audio":null,"choices":["","","",""],"answer":0,"why":""}]}
        """
    }

    static func decode<T: Decodable>(_ raw: String, _ t: T.Type) throws -> T {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}") else { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
        do { return try JSONDecoder().decode(t, from: Data(raw[a...b].utf8)) }
        catch { throw ClaudeError.http(L("AI 回覆格式唔啱，再試一次")) }
    }

    static func ask(_ prompt: String, stub: String) async throws -> String {
        #if DEBUG
        if ProcessInfo.processInfo.environment["COURSE_STUB"] == "1" {
            try? await Task.sleep(nanoseconds: 500_000_000)
            return stub
        }
        #endif
        return try await Claude.stream(prompt, model: UserDefaults.standard.str(K.model, "claude-opus-5-5"), effort: "low", onText: { _ in })
    }

    #if DEBUG
    static let stubLesson = #"""
    {"vocab":[{"w":"学生[がくせい]","pos":"名詞","yue":"學生","ex":{"ja":"私[わたし]は学生[がくせい]です。","yue":"我係學生。"}},
    {"w":"先生[せんせい]","pos":"名詞","yue":"老師","ex":{"ja":"田中[たなか]さんは先生[せんせい]です。","yue":"田中先生係老師。"}},
    {"w":"会社員[かいしゃいん]","pos":"名詞","yue":"公司職員","ex":{"ja":"父[ちち]は会社員[かいしゃいん]です。","yue":"我爸爸係打工仔。"}}],
    "grammar":[{"p":"AはBです","meaning":"A係B","form":"名詞＋は＋名詞＋です","yue":"「は」標示講緊嘅主題，「です」放喺句尾，令句子有禮貌。同廣東話「A係B」一樣，但「係」放咗喺最尾。","mistake":"唔好將「は」讀成 ha，做助詞要讀 wa。","ex":[{"ja":"私[わたし]は学生[がくせい]です。","yue":"我係學生。"},{"ja":"これは本[ほん]です。","yue":"呢個係書。"},{"ja":"林[はやし]さんは香港人[ほんこんじん]です。","yue":"林生係香港人。"}]},
    {"p":"AはBではありません","meaning":"A唔係B","form":"名詞＋ではありません","yue":"否定「です」嘅講法。口語可以講「じゃありません」。","mistake":"唔好講「Bですではありません」，直接將「です」換做「ではありません」。","ex":[{"ja":"私[わたし]は先生[せんせい]ではありません。","yue":"我唔係老師。"},{"ja":"これはペンじゃありません。","yue":"呢枝唔係筆。"},{"ja":"彼[かれ]は日本人[にほんじん]ではありません。","yue":"佢唔係日本人。"}]}],
    "quiz":[{"kind":"mc","q":"「学生[がくせい]」係咩意思？","audio":null,"choices":["老師","學生","醫生","公司職員"],"answer":1,"why":"学生＝學生。"},
    {"kind":"fill","q":"私[わたし]＿＿学生[がくせい]です。","audio":null,"choices":["を","に","は","で"],"answer":2,"why":"主題用「は」。"},
    {"kind":"listen","q":"佢講咩？","audio":"私[わたし]は先生[せんせい]ではありません。","choices":["我係老師","我唔係老師","我係學生","我唔係學生"],"answer":1,"why":"ではありません＝唔係。"}]}
    """#
    static let stubTest = #"""
    {"passage":"私[わたし]はリンです。香港[ほんこん]から来[き]ました。学生[がくせい]です。毎朝[まいあさ]七時[しちじ]に起[お]きます。","items":[
    {"kind":"read","q":"リンさんは毎朝[まいあさ]何時[なんじ]に起[お]きますか？","audio":null,"choices":["六點","七點","八點","九點"],"answer":1,"why":"七時に起きます。"},
    {"kind":"fill","q":"これ＿＿本[ほん]です。","audio":null,"choices":["は","を","に","で"],"answer":0,"why":"主題用は。"},
    {"kind":"listen","q":"佢講咩？","audio":"明日[あした]学校[がっこう]へ行[い]きます。","choices":["聽日去學校","今日去學校","聽日返屋企","尋日去學校"],"answer":0,"why":"明日＝聽日。"}]}
    """#
    #endif
}

// MARK: spaced repetition (SM-2)

enum SRS {
    /// grade: 0 唔記得, 3 勉強記得, 5 好易
    static func review(_ c: inout SRSCard, grade: Int, now: Date = Date()) {
        if grade < 3 {
            c.reps = 0
            c.interval = 0
            c.due = now.addingTimeInterval(10 * 60)   // again in 10 minutes
        } else {
            c.reps += 1
            c.interval = c.reps == 1 ? 1 : c.reps == 2 ? 6 : (c.interval * c.ease).rounded()
            c.due = now.addingTimeInterval(c.interval * 86400)
        }
        let q = Double(grade)
        c.ease = max(1.3, c.ease + (0.1 - (5 - q) * (0.08 + (5 - q) * 0.02)))
    }
}

// MARK: the model behind the page

@MainActor
final class CourseModel: ObservableObject {
    @Published var progress = CourseStore.read("progress.json", CourseProgress.self) ?? CourseProgress()
    @Published var cards: [SRSCard] = CourseStore.read("srs.json", [SRSCard].self) ?? []
    /// a word saved from the dictionary went into srs.json while this model was open
    private var saved: AnyCancellable?
    init() {
        saved = NotificationCenter.default.publisher(for: DictSaved.changed).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.cards = CourseStore.read("srs.json", [SRSCard].self) ?? [] }
        }
    }
    /// lessons read so far (not published: filled while views read them)
    private var contents: [String: LessonContent] = [:]
    private var tests: [String: LevelTest] = [:]
    @Published var busy: String? = nil
    @Published var msg = ""

    /// the lessons and tests written into the app (build 36): shown at once, offline, and always ahead of
    /// anything the AI wrote earlier for the same lesson
    /// levels whose bundled files are finished and checked (files of a level still being written are left alone)
    static let released: Set<String> = ["N5", "N4", "N3", "N2", "N1", "P1", "P2", "P3", "P4", "P5", "P6", "P7"]

    static func bundled<T: Decodable>(_ name: String, _ t: T.Type) -> T? {
        guard released.contains(where: { name.contains("-\($0)") }), let u = Bundle.main.url(forResource: name, withExtension: "json"),
              let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(t, from: CourseZh.localize(d, name))
    }
    static func isBundled(_ id: String) -> Bool { released.contains(String(id.prefix(2))) && Bundle.main.url(forResource: "course-\(id)", withExtension: "json") != nil }

    func content(_ id: String) -> LessonContent? {
        if let c = contents[id] { return c }
        var c: LessonContent
        if let b = Self.bundled("course-\(id)", LessonContent.self) {
            c = b
            // words the AI added on request (＋ 多 15 個生字) come after the lesson's own
            if let more = CourseStore.read("extra-\(id).json", [CourseWord].self) {
                c.vocab += more.filter { w in !c.vocab.contains { $0.id == w.id } }
            }
        } else if let a = CourseStore.read("lesson-\(id).json", LessonContent.self) {
            c = a
        } else { return nil }
        contents[id] = c
        return c
    }

    func test(_ level: String) -> LevelTest? {
        if let t = tests[level] { return t }
        // the test written into the app comes first; one the AI made is shown right after it was asked for
        if let t = Self.bundled("course-test-\(level)", LevelTest.self) ?? CourseStore.read("test-\(level).json", LevelTest.self) {
            tests[level] = t; return t
        }
        return nil
    }

    /// every word already taught in lessons before this one (so the AI teaches new ones)
    func earlierWords(before id: String?) -> [String] {
        var out: [String] = []
        for l in Syllabus.all {
            if l.id == id { break }
            if let c = content(l.id) { out += c.vocab.map(\.id) }
        }
        return out
    }

    func open(_ l: CourseLesson) {
        progress.last = l.id
        saveProgress()
    }

    /// a lesson's words and grammar join the review cards when its quiz is done
    func learnt(_ l: CourseLesson) {
        if let c = content(l.id) { addCards(l, c) }
    }
    /// the 延伸生字 join the review cards once their practice is done (not all at once on opening the lesson)
    func learntExtra(_ l: CourseLesson) {
        guard let c = content(l.id) else { return }
        var have = Set(cards.map(\.id))
        for w in c.extra where !have.contains("w:" + w.id) {
            cards.append(SRSCard(id: "w:" + w.id, lesson: l.id, front: w.w, back: w.yue + (w.pos.isEmpty ? "" : "（\(w.pos)）"), extra: w.ex.ja))
            have.insert("w:" + w.id)
        }
        saveCards()
    }

    func generate(_ l: CourseLesson) async {
        guard busy == nil else { return }
        busy = l.id; msg = ""
        defer { busy = nil }
        do {
            let raw = try await CoursePrompt.ask(CoursePrompt.lesson(l, earlier: earlierWords(before: l.id)), stub: CoursePrompt.stubLessonOrEmpty)
            var c = try CoursePrompt.decode(raw, LessonContent.self)
            c.quiz = c.quiz.filter { $0.choices.count >= 2 && $0.answer >= 0 && $0.answer < $0.choices.count }
            guard !c.vocab.isEmpty, !c.grammar.isEmpty else { throw ClaudeError.http(L("AI 寫唔齊呢課，再試一次")) }
            objectWillChange.send()
            contents[l.id] = c
            CourseStore.write(c, "lesson-\(l.id).json")
            addCards(l, c)
        } catch { msg = L("整唔到呢課：\(error.localizedDescription)") }
    }

    func moreWords(_ l: CourseLesson) async {
        guard busy == nil, var c = content(l.id) else { return }
        busy = l.id + "+"; msg = ""
        defer { busy = nil }
        do {
            let all = earlierWords(before: nil)
            let raw = try await CoursePrompt.ask(CoursePrompt.moreWords(l, earlier: all), stub: CoursePrompt.stubLessonOrEmpty)
            let more = try CoursePrompt.decode(raw, LessonContent.self).vocab.filter { w in !c.vocab.contains { $0.id == w.id } }
            c.vocab += more
            objectWillChange.send()
            contents[l.id] = c
            if Self.isBundled(l.id) {
                let old = CourseStore.read("extra-\(l.id).json", [CourseWord].self) ?? []
                CourseStore.write(old + more, "extra-\(l.id).json")
            } else {
                CourseStore.write(c, "lesson-\(l.id).json")
            }
            addCards(l, c)
        } catch { msg = L("加唔到生字：\(error.localizedDescription)") }
    }

    func makeTest(_ level: String) async {
        guard busy == nil else { return }
        busy = "test-" + level; msg = ""
        defer { busy = nil }
        do {
            let ls = Syllabus.lessons[level] ?? []
            let words = ls.compactMap { content($0.id) }.flatMap { $0.vocab.map(\.id) }
            let raw = try await CoursePrompt.ask(CoursePrompt.test(level: level, grammar: ls.flatMap(\.grammar), words: words), stub: CoursePrompt.stubTestOrEmpty)
            var t = try CoursePrompt.decode(raw, LevelTest.self)
            t.items = t.items.filter { $0.choices.count >= 2 && $0.answer >= 0 && $0.answer < $0.choices.count }
            guard !t.items.isEmpty else { throw ClaudeError.http(L("AI 寫唔齊測驗，再試一次")) }
            objectWillChange.send()
            tests[level] = t
            CourseStore.write(t, "test-\(level).json")
        } catch { msg = L("整唔到測驗：\(error.localizedDescription)") }
    }

    /// a new test replaces the old one only when asked; the old file is kept with the date
    func newTest(_ level: String) async {
        let f = CourseStore.dir.appendingPathComponent("test-\(level).json")
        if FileManager.default.fileExists(atPath: f.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            try? FileManager.default.moveItem(at: f, to: CourseStore.dir.appendingPathComponent("test-\(level)-\(stamp).json"))
        }
        tests[level] = nil
        await makeTest(level)
        if tests[level] == nil { objectWillChange.send() }
    }

    // MARK: mistakes, to ask those again (build 40). scope: lesson id or "test-N5"; value: times wrong, less one per right answer
    private(set) var misses: [String: Int] = CourseStore.read("misses.json", [String: Int].self) ?? [:]
    func missCount(_ scope: String, _ q: QuizItem) -> Int { misses[scope + "|" + q.key] ?? 0 }
    func record(_ scope: String, _ q: QuizItem, right: Bool) {
        let k = scope + "|" + q.key
        let n = (misses[k] ?? 0) + (right ? -1 : 1)
        misses[k] = n > 0 ? n : nil
        CourseStore.write(misses, "misses.json")
    }

    func finishQuiz(_ id: String, score: Int) {
        progress.done[id] = max(progress.done[id] ?? 0, score)
        saveProgress()
    }

    func finishTest(_ level: String, score: Int) {
        progress.tests[level] = max(progress.tests[level] ?? 0, score)
        saveProgress()
    }

    func levelDone(_ level: String) -> Double {
        let ls = Syllabus.lessons[level] ?? []
        guard !ls.isEmpty else { return 0 }
        return Double(ls.filter { progress.done[$0.id] != nil }.count) / Double(ls.count)
    }

    /// the lesson to carry on with: the last opened if not finished, else the next one not done from the chosen level
    var continueLesson: CourseLesson? {
        if let l = progress.last, progress.done[l] == nil, let x = Syllabus.lesson(l) { return x }
        let from = Syllabus.levels.firstIndex(of: progress.start) ?? 0
        let order = Syllabus.levels[from...].flatMap { Syllabus.lessons[$0] ?? [] }
        return order.first { progress.done[$0.id] == nil }
    }

    // MARK: review cards

    /// the back of a review card in the user's language (cards keep the Cantonese they were made with)
    func back(_ card: SRSCard) -> String {
        guard Me.lang.chinese, let c = content(card.lesson) else { return card.back }
        let id = String(card.id.dropFirst(2))
        if card.id.hasPrefix("w:"), let w = (c.vocab + c.extra).first(where: { $0.id == id }) {
            return w.yue + (w.pos.isEmpty ? "" : "（\(w.pos)）")
        }
        if card.id.hasPrefix("g:"), let g = c.grammar.first(where: { $0.p == id }) {
            return g.meaning + (g.form.isEmpty ? "" : "\n" + L("接續：") + g.form)
        }
        return card.back
    }

    func addCards(_ l: CourseLesson, _ c: LessonContent) {
        var have = Set(cards.map(\.id))
        for w in c.vocab where !have.contains("w:" + w.id) {
            cards.append(SRSCard(id: "w:" + w.id, lesson: l.id, front: w.w, back: w.yue + (w.pos.isEmpty ? "" : "（\(w.pos)）"), extra: w.ex.ja))
            have.insert("w:" + w.id)
        }
        for g in c.grammar where !have.contains("g:" + g.p) {
            cards.append(SRSCard(id: "g:" + g.p, lesson: l.id, front: g.p, back: g.meaning + (g.form.isEmpty ? "" : "\n接續：\(g.form)"), extra: g.ex.first?.ja ?? ""))
            have.insert("g:" + g.p)
        }
        saveCards()
    }

    var dueCards: [SRSCard] { cards.filter { $0.due <= Date() }.sorted { $0.due < $1.due } }

    func grade(_ id: String, _ g: Int) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        SRS.review(&cards[i], grade: g)
        saveCards()
    }

    func saveProgress() { CourseStore.write(progress, "progress.json") }
    func saveCards() { CourseStore.write(cards, "srs.json") }
}

extension CoursePrompt {
    static var stubLessonOrEmpty: String {
        #if DEBUG
        return stubLesson
        #else
        return ""
        #endif
    }
    static var stubTestOrEmpty: String {
        #if DEBUG
        return stubTest
        #else
        return ""
        #endif
    }
}

// MARK: lenient reading of what the AI wrote: a missing field is left empty instead of failing the lesson

extension KeyedDecodingContainer {
    func v<T: Decodable>(_ k: Key, _ d: T) -> T { ((try? decodeIfPresent(T.self, forKey: k)) ?? nil) ?? d }
}

extension JaLine {
    enum CodingKeys: String, CodingKey { case ja, yue }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        ja = c.v(.ja, ""); yue = c.v(.yue, "")
    }
}

extension CourseWord {
    enum CodingKeys: String, CodingKey { case w, pos, yue, ex }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        w = c.v(.w, ""); pos = c.v(.pos, ""); yue = c.v(.yue, ""); ex = c.v(.ex, JaLine())
    }
}

extension CourseGrammar {
    enum CodingKeys: String, CodingKey { case p, meaning, form, yue, mistake, ex }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        p = c.v(.p, ""); meaning = c.v(.meaning, ""); form = c.v(.form, ""); yue = c.v(.yue, "")
        mistake = c.v(.mistake, ""); ex = c.v(.ex, [])
    }
}

extension QuizItem {
    enum CodingKeys: String, CodingKey { case kind, q, audio, choices, answer, why, rq, audioYue, parts, g }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        kind = c.v(.kind, "mc"); q = c.v(.q, ""); audio = c.v(.audio, nil as String?)
        choices = c.v(.choices, []); answer = c.v(.answer, -1); why = c.v(.why, ""); rq = c.v(.rq, false); audioYue = c.v(.audioYue, nil as String?)
        parts = c.v(.parts, []); g = c.v(.g, nil as String?)
    }
}

extension LessonContent {
    enum CodingKeys: String, CodingKey { case vocab, grammar, quiz, extra, extraQuiz }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        vocab = c.v(.vocab, [CourseWord]()).filter { !$0.w.isEmpty && !$0.yue.isEmpty }
        grammar = c.v(.grammar, [CourseGrammar]()).filter { !$0.p.isEmpty }
        quiz = c.v(.quiz, [])
        extra = c.v(.extra, [CourseWord]()).filter { !$0.w.isEmpty && !$0.yue.isEmpty }
        extraQuiz = c.v(.extraQuiz, [])
    }
}

extension LevelTest {
    enum CodingKeys: String, CodingKey { case passage, items }
    init(from dec: Decoder) throws {
        let c = try dec.container(keyedBy: CodingKeys.self)
        passage = c.v(.passage, ""); items = c.v(.items, [])
    }
}


/// 國語 version of the bundled course (build 46): every file has a map {Cantonese: 國語} (zh-<file>.json, made with
/// tools/zh_course.py); strings under the Chinese keys are swapped when the user's language is 國語. Japanese is never
/// touched. 簡體 is made on the device, leaving Japanese words (those with kana or readings) as they are.
enum CourseZh {
    static let keys: Set<String> = ["yue", "pos", "meaning", "mistake", "form", "audioYue", "choices", "q", "why"]

    static func map(_ name: String) -> [String: String]? {
        guard let u = Bundle.main.url(forResource: "zh-" + name, withExtension: "json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: d)
    }
    nonisolated(unsafe) private static var titles: [String: String]? = nil

    /// lesson titles, themes and grammar labels
    static func label(_ s: String) -> String {
        guard Me.lang.chinese else { return s }
        if Me.lang == .zh {
            if titles == nil { titles = map("titles") ?? [:] }
            return script(titles?[s] ?? s)
        }
        return script(s)
    }

    /// a level whose every lesson and test has its 國語 map
    static func levelDone(_ level: String) -> Bool {
        let n = Syllabus.lessons[level]?.count ?? 0
        guard n > 0 else { return false }
        return (1...n).allSatisfy { Bundle.main.url(forResource: "zh-course-\(level)-\($0)", withExtension: "json") != nil }
            && (Syllabus.isPack(level) || Bundle.main.url(forResource: "zh-course-test-\(level)", withExtension: "json") != nil)
    }

    static func localize(_ data: Data, _ name: String) -> Data {
        let lang = Me.lang
        guard lang.chinese, lang == .zh || Me.hans else { return data }
        let m = lang == .zh ? (map(name) ?? [:]) : [:]
        guard lang != .zh || !m.isEmpty || Me.hans, let root = try? JSONSerialization.jsonObject(with: data) else { return data }
        // the file's Japanese, so a Japanese word quoted in an explanation (「午後」) is not made 簡體
        var ja = ""
        func collect(_ x: Any, _ key: String?) {
            if let d = x as? [String: Any] { d.forEach { collect($0.value, $0.key) } }
            else if let a = x as? [Any] { a.forEach { collect($0, key) } }
            else if let s = x as? String, let k = key, ["w", "ja", "audio", "parts", "passage"].contains(k) { ja += s + "\n" }
        }
        if Me.hans { collect(root, nil); ja = Furigana.parse(ja).text }
        func tr(_ s: String) -> String { script(m[s] ?? s, japanese: ja) }
        func walk(_ x: Any, _ key: String?) -> Any {
            if let d = x as? [String: Any] { return Dictionary(uniqueKeysWithValues: d.map { ($0.key, walk($0.value, $0.key)) }) }
            if let a = x as? [Any] { return a.map { walk($0, key) } }
            if let s = x as? String, let k = key, keys.contains(k) { return tr(s) }
            return x
        }
        return (try? JSONSerialization.data(withJSONObject: walk(root, nil))) ?? data
    }

    /// 簡體 for the Chinese, keeping Japanese words (any run holding kana or a reading in []) as written
    static func script(_ s: String, japanese: String = "") -> String {
        guard Me.hans else { return s }
        if !japanese.isEmpty {
            // 「…」 holding only kanji that are in the lesson's Japanese: keep as written
            let q = try! NSRegularExpression(pattern: "「([\\p{Han}々]+)」")
            let ns = s as NSString
            var out = "", last = 0
            for m in q.matches(in: s, range: NSRange(location: 0, length: ns.length)) where japanese.contains(ns.substring(with: m.range(at: 1))) {
                out += script(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                out += ns.substring(with: m.range)
                last = m.range.location + m.range.length
            }
            if last > 0 { return out + script(ns.substring(from: last)) }
        }
        let ja = try! NSRegularExpression(pattern: "[\\p{Han}々ヶ]*(?:\\[[ぁ-ゖー]+\\]|[ぁ-ゖァ-ヺー〜～])[\\p{Han}々ヶぁ-ゖァ-ヺー\\[\\]〜～]*")
        let ns = s as NSString
        var out = "", last = 0
        for m in ja.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += Strs.script(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            out += ns.substring(with: m.range)
            last = m.range.location + m.range.length
        }
        return out + Strs.script(ns.substring(from: last))
    }
}
