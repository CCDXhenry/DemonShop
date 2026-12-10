"""Build DemonShop localization table CSV and Studio sync script."""
import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CSV_PATH = ROOT / "GameLocalizationTables" / "GameLocalizationTable.csv"
LUAU_PATH = ROOT / "Tools" / "Gameplay" / "sync-localization-table.luau"

LANGUAGES = [
    "ar", "de", "es", "fr", "id", "it", "ja", "ko",
    "pl", "pt", "ru", "th", "tr", "vi", "zh-hans", "zh-hant"
]

# (Key, Source, Context, Example, {lang: translation})
ENTRIES = [
    # --- 1. Parameterized Texts (8) ---
    (
        "Processing.TakePotion", "TAKE THE POTION TO THE SUMMONING SIGIL  (+{1} COINS)", "", "",
        {
            "zh-hans": "将药水带往召唤法阵  (+{1} 金币)", "zh-hant": "將藥水帶往召喚法陣  (+{1} 金幣)",
            "zh-cn": "将药水带往召唤法阵  (+{1} 金币)", "zh-tw": "將藥水帶往召喚法陣  (+{1} 金幣)",
            "ja": "ポーションを召喚陣に運ぶ (+{1} コイン)", "ko": "포션을 소환진으로 가져가세요 (+{1} 코인)",
            "es": "LLEVA LA POCIÓN AL CÍRCULO DE INVOCACIÓN (+{1} MONEDAS)",
            "fr": "APPORTEZ LA POTION AU CERCLE D'INVOCATION (+{1} PIÈCES)",
            "de": "BRINGE DEN TRANK ZUM BESCHWÖRUNGSKREIS (+{1} MÜNZEN)",
            "it": "PORTA LA POZIONE AL CIRCOLO DI EVOCAZIONE (+{1} MONETE)",
            "pt": "LEVE A POÇÃO PARA O CÍRCULO DE INVOCAÇÃO (+{1} MOEDAS)",
            "ru": "ОТНЕСИТЕ ЗЕЛЬЕ К КРУГУ ПРИЗЫВА (+{1} МОНЕТ)",
            "pl": "ZANIEŚ MIKSTURĘ DO KRĘGU PRZYWOŁANIA (+{1} MONET)",
            "tr": "İKSİRİ ÇAĞIRMA ÇEMBERİNE GÖTÜR (+{1} JETON)",
            "vi": "MANG THUỐC ĐẾN VÒNG TRÒN TRIỆU HỒI (+{1} XU)",
            "th": "นำยาพิษไปที่วงเวทอัญเชิญ (+{1} เหรียญ)",
            "id": "BAWA RAMUAN KE LINGKARAN PEMANGGILAN (+{1} KOIN)",
            "ar": "احمل الجرعة إلى دائرة الاستدعاء (+{1} عملة)"
        }
    ),
    (
        "Processing.StunNpc", "STUN A WHITE NPC WITH {1} CLUB HITS", "", "",
        {
            "zh-hans": "用木棒击打白色NPC {1} 次以将其击晕", "zh-hant": "用木棒擊打白色NPC {1} 次以將其擊暈",
            "zh-cn": "用木棒击打白色NPC {1} 次以将其击晕", "zh-tw": "用木棒擊打白色NPC {1} 次以將其擊暈",
            "ja": "棍棒で白いNPCを{1}回攻撃して気絶させる", "ko": "몽둥이로 흰색 NPC를 {1}번 때려 기절시키세요",
            "es": "ATURDE A UN NPC BLANCO CON {1} GOLPES DE GARROTE",
            "fr": "ASSOMMEZ UN PNJ BLANC AVEC {1} COUPS DE MASSUE",
            "de": "BETÄUBE EINEN WEISSEN NPC MIT {1} KEULENSCHLÄGEN",
            "it": "STORDISCI UN PNG BIANCO CON {1} COLPI DI CLAVA",
            "pt": "ATORDIA UM NPC BRANCO COM {1} GOLPES DE CLAVA",
            "ru": "ОГЛУШИТЕ БЕЛОГО NPC {1} УДАРАМИ ДУБИНКИ",
            "pl": "OGŁUSZ BIAŁEGO NPC {1} UDERZENIAMI PAŁKĄ",
            "tr": "BEYAZ NPC'Yİ {1} SOPA DARBESİYLE BAYILT",
            "vi": "LÀM CHOÁNG NPC TRẮNG VỚI {1} ĐÒN ĐÁNH BẰNG GẬY",
            "th": "ทำให้ NPC สีขาวสตันด้วยการตีไม้กระบอง {1} ครั้ง",
            "id": "LUMPUSKAN NPC PUTIH DENGAN {1} PUKULAN PENTUNGAN",
            "ar": "اصعق شخصية غير قابلة للعب بيضاء بـ {1} ضربات هراوة"
        }
    ),
    (
        "Processing.OfferPotion", "OFFER POTION  (+{1} COINS)", "", "",
        {
            "zh-hans": "提交药水  (+{1} 金币)", "zh-hant": "提交藥水  (+{1} 金幣)",
            "zh-cn": "提交药水  (+{1} 金币)", "zh-tw": "提交藥水  (+{1} 金幣)",
            "ja": "ポーションを捧げる (+{1} コイン)", "ko": "포션 바치기 (+{1} 코인)",
            "es": "OFRECER POCIÓN (+{1} MONEDAS)", "fr": "OFFRIR LA POTION (+{1} PIÈCES)",
            "de": "TRANK OPFERN (+{1} MÜNZEN)", "it": "OFFRI LA POZIONE (+{1} MONETE)",
            "pt": "OFERECER POÇÃO (+{1} MOEDAS)", "ru": "ПОЖЕРТВОВАТЬ ЗЕЛЬЕ (+{1} МОНЕТ)",
            "pl": "OFIARUJ MIKSTURĘ (+{1} MONET)", "tr": "İKSİR SUN (+{1} JETON)",
            "vi": "DÂNG THUỐC (+{1} XU)", "th": "ถวายยาพิษ (+{1} เหรียญ)",
            "id": "PERSEMBAHKAN RAMUAN (+{1} KOIN)", "ar": "تقديم الجرعة (+{1} عملة)"
        }
    ),
    (
        "Processing.Coins", "COINS  {1}", "", "",
        {
            "zh-hans": "金币  {1}", "zh-hant": "金幣  {1}",
            "zh-cn": "金币  {1}", "zh-tw": "金幣  {1}",
            "ja": "コイン {1}", "ko": "코인 {1}", "es": "MONEDAS {1}", "fr": "PIÈCES {1}",
            "de": "MÜNZEN {1}", "it": "MONETE {1}", "pt": "MOEDAS {1}", "ru": "МОНЕТЫ {1}",
            "pl": "MONETY {1}", "tr": "JETON {1}", "vi": "XU {1}", "th": "เหรียญ {1}",
            "id": "KOIN {1}", "ar": "عملات {1}"
        }
    ),
    (
        "Processing.Stock", "POOL {1}/{2}  |  POTIONS {3}/{4}", "", "",
        {
            "zh-hans": "存放池 {1}/{2}  |  药水 {3}/{4}", "zh-hant": "存放池 {1}/{2}  |  藥水 {3}/{4}",
            "zh-cn": "存放池 {1}/{2}  |  药水 {3}/{4}", "zh-tw": "存放池 {1}/{2}  |  藥水 {3}/{4}",
            "ja": "プール {1}/{2} | ポーション {3}/{4}", "ko": "보관소 {1}/{2} | 포션 {3}/{4}",
            "es": "POZO {1}/{2} | POCIONES {3}/{4}", "fr": "BASSIN {1}/{2} | POTIONS {3}/{4}",
            "de": "BECKEN {1}/{2} | TRÄNKE {3}/{4}", "it": "VASCA {1}/{2} | POZIONI {3}/{4}",
            "pt": "POÇO {1}/{2} | POÇÕES {3}/{4}", "ru": "ПУЛ {1}/{2} | ЗЕЛЬЯ {3}/{4}",
            "pl": "ZBIORNIK {1}/{2} | MIKSTURY {3}/{4}", "tr": "HAVUZ {1}/{2} | İKSİRLER {3}/{4}",
            "vi": "HỒ CHỨA {1}/{2} | THUỐC {3}/{4}", "th": "บ่อเก็บ {1}/{2} | ยา {3}/{4}",
            "id": "KOLAM {1}/{2} | RAMUAN {3}/{4}", "ar": "المستودع {1}/{2} | الجرعات {3}/{4}"
        }
    ),
    (
        "Processing.AltarCountdown", "ALTAR {1}s  |  POTIONS {2}/{3}", "", "",
        {
            "zh-hans": "祭坛 {1}秒  |  药水 {2}/{3}", "zh-hant": "祭壇 {1}秒  |  藥水 {2}/{3}",
            "zh-cn": "祭坛 {1}秒  |  药水 {2}/{3}", "zh-tw": "祭壇 {1}秒  |  藥水 {2}/{3}",
            "ja": "祭壇 {1}秒 | ポーション {2}/{3}", "ko": "제단 {1}초 | 포션 {2}/{3}",
            "es": "ALTAR {1}s | POCIONES {2}/{3}", "fr": "AUTEL {1}s | POTIONS {2}/{3}",
            "de": "ALTAR {1}s | TRÄNKE {2}/{3}", "it": "ALTARE {1}s | POZIONI {2}/{3}",
            "pt": "ALTAR {1}s | POÇÕES {2}/{3}", "ru": "АЛТАРЬ {1}с | ЗЕЛЬЯ {2}/{3}",
            "pl": "OŁTARZ {1}s | MIKSTURY {2}/{3}", "tr": "SUNAK {1}sn | İKSİRLER {2}/{3}",
            "vi": "BÀN THỜ {1}giây | THUỐC {2}/{3}", "th": "แท่นบูชา {1}วินาที | ยา {2}/{3}",
            "id": "ALTAR {1}d | RAMUAN {2}/{3}", "ar": "المذبح {1}ث | الجرعات {2}/{3}"
        }
    ),
    (
        "Processing.HitCount", "HIT {1} / {2}", "", "",
        {
            "zh-hans": "击打 {1} / {2}", "zh-hant": "擊打 {1} / {2}",
            "zh-cn": "击打 {1} / {2}", "zh-tw": "擊打 {1} / {2}",
            "ja": "攻撃 {1} / {2}", "ko": "타격 {1} / {2}", "es": "GOLPES {1} / {2}",
            "fr": "COUPS {1} / {2}", "de": "TREFFER {1} / {2}", "it": "COLPI {1} / {2}",
            "pt": "GOLPES {1} / {2}", "ru": "УДАР {1} / {2}", "pl": "UDERZENIA {1} / {2}",
            "tr": "DARBE {1} / {2}", "vi": "ĐÁNH {1} / {2}", "th": "การโจมตี {1} / {2}",
            "id": "PUKULAN {1} / {2}", "ar": "ضربات {1} / {2}"
        }
    ),
    (
        "Processing.CoinsAwarded", "+{1} COINS", "", "",
        {
            "zh-hans": "+{1} 金币", "zh-hant": "+{1} 金幣",
            "zh-cn": "+{1} 金币", "zh-tw": "+{1} 金幣",
            "ja": "+{1} コイン", "ko": "+{1} 코인", "es": "+{1} MONEDAS", "fr": "+{1} PIÈCES",
            "de": "+{1} MÜNZEN", "it": "+{1} MONETE", "pt": "+{1} MOEDAS", "ru": "+{1} МОНЕТ",
            "pl": "+{1} MONET", "tr": "+{1} JETON", "vi": "+{1} XU", "th": "+{1} เหรียญ",
            "id": "+{1} KOIN", "ar": "+{1} عملة"
        }
    ),

    # --- 2. Prompts (9) ---
    (
        "", "PICK UP", "", "",
        {
            "zh-hans": "拾取", "zh-hant": "拾取", "zh-cn": "拾取", "zh-tw": "拾取",
            "ja": "拾う", "ko": "줍기", "es": "RECOGER", "fr": "RAMASSER",
            "de": "AUFHEBEN", "it": "RACCOGLI", "pt": "PEGAR", "ru": "ПОДОБРАТЬ",
            "pl": "PODNIEŚ", "tr": "TOPLA", "vi": "NHẶT LÊN", "th": "เก็บ",
            "id": "AMBIL", "ar": "التقاط"
        }
    ),
    (
        "", "HOLDING POOL", "", "",
        {
            "zh-hans": "存放池", "zh-hant": "存放池", "zh-cn": "存放池", "zh-tw": "存放池",
            "ja": "保管プール", "ko": "보관소", "es": "POZO DE CONTENCIÓN", "fr": "BASSIN DE RÉTENTION",
            "de": "AUFFANGBECKEN", "it": "VASCA DI CONTENIMENTO", "pt": "POÇO DE CONTENÇÃO", "ru": "ПУЛ ХРАНЕНИЯ",
            "pl": "ZBIORNIK PRZECHOWYWANIA", "tr": "TUTMA HAVUZU", "vi": "HỒ CHỨA", "th": "บ่อกักเก็บ",
            "id": "KOLAM PENAMPUNGAN", "ar": "حوض الاحتجاز"
        }
    ),
    (
        "", "RUNE TABLE", "", "",
        {
            "zh-hans": "符文工作台", "zh-hant": "符文工作台", "zh-cn": "符文工作台", "zh-tw": "符文工作台",
            "ja": "ルーン作業台", "ko": "룬 작업대", "es": "MESA DE RUNAS", "fr": "TABLE DE RUNES",
            "de": "RUNENTISCH", "it": "TAVOLO DELLE RUNE", "pt": "MESA DE RUNAS", "ru": "РУНИЧЕСКИЙ СТОЛ",
            "pl": "STÓŁ RUNICZNY", "tr": "RÜN MASASI", "vi": "BÀN PHÙ VĂN", "th": "โต๊ะรูน",
            "id": "MEJA RUNE", "ar": "طاولة الرون"
        }
    ),
    (
        "", "CONVERSION ALTAR", "", "",
        {
            "zh-hans": "转化祭坛", "zh-hant": "轉化祭壇", "zh-cn": "转化祭坛", "zh-tw": "轉化祭壇",
            "ja": "変換の祭壇", "ko": "변환 제단", "es": "ALTAR DE CONVERSIÓN", "fr": "AUTEL DE CONVERSION",
            "de": "UMWANDLUNGSALTAR", "it": "ALTARE DI CONVERSIONE", "pt": "ALTAR DE CONVERSÃO", "ru": "АЛТАРЬ ПРЕОБРАЗОВАНИЯ",
            "pl": "OŁTARZ KONWERSJI", "tr": "DÖNÜŞÜM SUNAĞI", "vi": "BÀN THỜ CHUYỂN HÓA", "th": "แท่นบูชาแปลงสภาพ",
            "id": "ALTAR KONVERSI", "ar": "مذبح التحويل"
        }
    ),
    (
        "", "POTION SHELF", "", "",
        {
            "zh-hans": "药水架", "zh-hant": "藥水架", "zh-cn": "药水架", "zh-tw": "藥水架",
            "ja": "ポーション棚", "ko": "포션 선반", "es": "ESTANTE DE POCIONES", "fr": "ÉTAGÈRE À POTIONS",
            "de": "TRANKREGAL", "it": "SCAFFALE DELLE POZIONI", "pt": "PRATELEIRA DE POÇÕES", "ru": "ПОЛКА ДЛЯ ЗЕЛИЙ",
            "pl": "PÓŁKA NA MIKSTURY", "tr": "İKSİR RAFI", "vi": "GIÁ THUỐC", "th": "ชั้นวางยา",
            "id": "RAK RAMUAN", "ar": "رف الجرعات"
        }
    ),
    (
        "", "SUMMONING SIGIL", "", "",
        {
            "zh-hans": "召唤法阵", "zh-hant": "召喚法陣", "zh-cn": "召唤法阵", "zh-tw": "召喚法陣",
            "ja": "召喚陣", "ko": "소환진", "es": "CÍRCULO DE INVOCACIÓN", "fr": "CERCLE D'INVOCATION",
            "de": "BESCHWÖRUNGSSIEGEL", "it": "SIGILLO DI EVOCAZIONE", "pt": "SÍMBOLO DE INVOCAÇÃO", "ru": "СИГИЛ ПРИЗЫВА",
            "pl": "SYMBOL PRZYWOŁANIA", "tr": "ÇAĞIRMA MÜHRÜ", "vi": "VÒNG PHÙ HIỆU TRIỆU HỒI", "th": "สัญลักษณ์อัญเชิญ",
            "id": "SEGEL PEMANGGILAN", "ar": "ختم الاستدعاء"
        }
    ),
    (
        "", "BODY", "", "",
        {
            "zh-hans": "躯体", "zh-hant": "軀體", "zh-cn": "躯体", "zh-tw": "軀體",
            "ja": "体", "ko": "신체", "es": "CUERPO", "fr": "CORPS",
            "de": "KÖRPER", "it": "CORPO", "pt": "CORPO", "ru": "ТЕЛО",
            "pl": "CIAŁO", "tr": "GÖVDE", "vi": "THÂN THỂ", "th": "ร่าง",
            "id": "TUBUH", "ar": "جسد"
        }
    ),
    (
        "", "POTION", "", "",
        {
            "zh-hans": "灵魂药水", "zh-hant": "靈魂藥水", "zh-cn": "灵魂药水", "zh-tw": "靈魂藥水",
            "ja": "ポーション", "ko": "포션", "es": "POCIÓN", "fr": "POTION",
            "de": "TRANK", "it": "POZIONE", "pt": "POÇÃO", "ru": "ЗЕЛЬЕ",
            "pl": "MIKSTURA", "tr": "İKSİR", "vi": "THUỐC", "th": "ยาพิษ",
            "id": "RAMUAN", "ar": "جرعة"
        }
    ),
    (
        "", "OFFER POTION", "", "",
        {
            "zh-hans": "献祭药水", "zh-hant": "獻祭藥水", "zh-cn": "献祭药水", "zh-tw": "獻祭藥水",
            "ja": "ポーションを捧げる", "ko": "포션 바치기", "es": "OFRECER POCIÓN", "fr": "OFFRIR LA POTION",
            "de": "TRANK OPFERN", "it": "OFFRI LA POZIONE", "pt": "OFERECER POÇÃO", "ru": "ПОЖЕРТВОВАТЬ ЗЕЛЬЕ",
            "pl": "OFIARUJ MIKSTURĘ", "tr": "İKSİR SUN", "vi": "DÂNG THUỐC", "th": "ถวายยา",
            "id": "PERSEMBAHKAN RAMUAN", "ar": "تقديم الجرعة"
        }
    ),

    # --- 3. Guidance (6 without args) ---
    (
        "", "TAKE THE RUNE BODY TO THE CONVERSION ALTAR", "", "",
        {
            "zh-hans": "将符文躯体带往转化祭坛", "zh-hant": "將符文軀體帶往轉化祭壇",
            "zh-cn": "将符文躯体带往转化祭坛", "zh-tw": "將符文軀體帶往轉化祭壇",
            "ja": "ルーンの体を変換の祭壇へ運ぶ", "ko": "룬 신체를 변환 제단으로 가져가세요",
            "es": "LLEVA EL CUERPO RÚNICO AL ALTAR DE CONVERSIÓN",
            "fr": "APPORTEZ LE CORPS RUNIQUE À L'AUTEL DE CONVERSION",
            "de": "BRINGE DEN RUNENKÖRPER ZUM UMWANDLUNGSALTAR",
            "it": "PORTA IL CORPO RUNICO ALL'ALTARE DI CONVERSIONE",
            "pt": "LEVE O CORPO RÚNICO AO ALTAR DE CONVERSÃO",
            "ru": "ОТНЕСИТЕ РУНИЧЕСКОЕ ТЕЛО К АЛТАРЮ ПРЕОБРАЗОВАНИЯ",
            "pl": "ZANIEŚ CIAŁO RUNICZNE DO OŁTARZA KONWERSJI",
            "tr": "RÜNLÜ GÖVDESİNİ DÖNÜŞÜM SUNAĞINA GÖTÜR",
            "vi": "MANG THÂN THỂ PHÙ VĂN ĐẾN BÀN THỜ CHUYỂN HÓA",
            "th": "นำร่างรูนไปที่แท่นบูชาแปลงสภาพ",
            "id": "BAWA TUBUH RUNE KE ALTAR KONVERSI",
            "ar": "احمل جسد الرون إلى مذبح التحويل"
        }
    ),
    (
        "", "TAKE THE BODY DOWNSTAIRS TO THE RUNE TABLE OR HOLDING POOL", "", "",
        {
            "zh-hans": "将躯体带往楼下的符文工作台或存放池", "zh-hant": "將軀體帶往樓下的符文工作台或存放池",
            "zh-cn": "将躯体带往楼下的符文工作台或存放池", "zh-tw": "將軀體帶往樓下的符文工作台或存放池",
            "ja": "体を階下のルーン作業台または保管プールへ運ぶ", "ko": "신체를 아래층 룬 작업대나 보관소로 가져가세요",
            "es": "LLEVA EL CUERPO ABAJO A LA MESA DE RUNAS O AL POZO",
            "fr": "APPORTEZ LE CORPS EN BAS À LA TABLE DE RUNES OU AU BASSIN",
            "de": "BRINGE DEN KÖRPER NACH UNTEN ZUM RUNENTISCH ODER BECKEN",
            "it": "PORTA IL CORPO DI SOTTO AL TAVOLO DELLE RUNE O ALLA VASCA",
            "pt": "LEVE O CORPO PARA BAIXO ATÉ A MESA DE RUNAS OU POÇO",
            "ru": "СПУСТИТЕ ТЕЛО ВНИЗ К РУНИЧЕСКОМУ СТОЛУ ИЛИ ПУЛУ",
            "pl": "ZANIEŚ CIAŁO NA DÓŁ DO STOŁU RUNICZNEGO LUB ZBIORNIKA",
            "tr": "GÖVDEYİ AŞAĞIYA, RÜN MASASINA VEYA HAVUZA GÖTÜR",
            "vi": "MANG THÂN THỂ XUỐNG DƯỚI BÀN PHÙ VĂN HOẶC HỒ CHỨA",
            "th": "นำร่างลงไปข้างล่างที่โต๊ะรูนหรือบ่อกักเก็บ",
            "id": "BAWA TUBUH KE LANTAI BAWAH KE MEJA RUNE ATAU KOLAM",
            "ar": "انزل بالجسد إلى طاولة الرون أو حوض الاحتجاز"
        }
    ),
    (
        "", "A POTION IS READY - COLLECT IT FROM THE SHELF", "", "",
        {
            "zh-hans": "药水已炼制完成 - 请从药水架领取", "zh-hant": "藥水已煉製完成 - 請從藥水架領取",
            "zh-cn": "药水已炼制完成 - 请从药水架领取", "zh-tw": "藥水已煉製完成 - 請從藥水架領取",
            "ja": "ポーションが完成しました - 棚から回収してください",
            "ko": "포션이 준비되었습니다 - 선반에서 수령하세요",
            "es": "UNA POCIÓN ESTÁ LISTA - RECOGE DEL ESTANTE",
            "fr": "UNE POTION EST PRÊTE - RÉCUPÉREZ-LA SUR L'ÉTAGÈRE",
            "de": "EIN TRANK IST BEREIT - NIMM IHN AUS DEM REGAL",
            "it": "UNA POZIONE È PRONTA - RITIRALA DALLO SCAFFALE",
            "pt": "UMA POÇÃO ESTÁ PRONTA - RECOLHA DA PRATELEIRA",
            "ru": "ЗЕЛЬЕ ГОТОВО - ЗАБЕРИТЕ ЕГО С ПОЛКИ",
            "pl": "MIKSTURA JEST GOTOWA - ODBIERZ JĄ Z PÓŁKI",
            "tr": "BİR İKSİR HAZIR - RAFTAN AL",
            "vi": "THUỐC ĐÃ SẴN SÀNG - HÃY LẤY TỪ GIÁ",
            "th": "ยามีความพร้อมแล้ว - เก็บจากชั้นวาง",
            "id": "RAMUAN SIAP - AMBIL DARI RAK",
            "ar": "الجرعة جاهزة - خذها من الرف"
        }
    ),
    (
        "", "THE ALTAR IS WORKING - CHECK THE COUNTDOWN", "", "",
        {
            "zh-hans": "祭坛转化中 - 请留意倒计时", "zh-hant": "祭壇轉化中 - 請留意倒計時",
            "zh-cn": "祭坛转化中 - 请留意倒计时", "zh-tw": "祭壇轉化中 - 請留意倒計時",
            "ja": "祭壇が稼働中 - カウントダウンを確認してください",
            "ko": "제단이 작동 중입니다 - 카운트다운을 확인하세요",
            "es": "EL ALTAR ESTÁ FUNCIONANDO - MIRA LA CUENTA REGRESIVA",
            "fr": "L'AUTEL FONCTIONNE - VÉRIFIEZ LE COMPTE À REBOURS",
            "de": "DER ALTAR ARBEITET - PRÜFE DEN COUNTDOWN",
            "it": "L'ALTARE È IN FUNZIONE - CONTROLLA IL CONTO ALLA ROVESCIA",
            "pt": "O ALTAR ESTÁ FUNCIONANDO - VEJA A CONTAGEM REGRESSIVA",
            "ru": "АЛТАРЬ РАБОТАЕТ - СЛЕДИТЕ ЗА ТАЙМЕРОМ",
            "pl": "OŁTARZ PRACUJE - SPRAWDŹ ODLICZANIE",
            "tr": "SUNAK ÇALIŞIYOR - GERİ SAYIMI KONTROL ET",
            "vi": "BÀN THỜ ĐANG HOẠT ĐỘNG - XEM ĐẾM NGƯỢC",
            "th": "แท่นบูชากำลังทำงาน - ตรวจสอบเวลานับถอยหลัง",
            "id": "ALTAR SEDANG BEKERJA - LIHAT HITUNG MUNDUR",
            "ar": "المذبح يعمل - تحقق من العد التنازلي"
        }
    ),
    (
        "", "RETURN TO THE RUNE TABLE TO CONTINUE OR COLLECT THE BODY", "", "",
        {
            "zh-hans": "返回符文工作台以继续绘制或取走躯体", "zh-hant": "返回符文工作台以繼續繪製或取走軀體",
            "zh-cn": "返回符文工作台以继续绘制或取走躯体", "zh-tw": "返回符文工作台以繼續繪製或取走軀體",
            "ja": "ルーン作業台に戻って描画を続けるか体を回収してください",
            "ko": "룬 작업대로 돌아가 그리기를 계속하거나 신체를 회수하세요",
            "es": "REGRESA A LA MESA DE RUNAS PARA CONTINUAR O RECOGER EL CUERPO",
            "fr": "RETOURNEZ À LA TABLE DE RUNES POUR CONTINUER OU RAMASSER LE CORPS",
            "de": "KEHRE ZUM RUNENTISCH ZURÜCK, UM WEITERZUMALEN ODER DEN KÖRPER ZU HOLEN",
            "it": "TORNA AL TAVOLO DELLE RUNE PER CONTINUARE O PRENDERE IL CORPO",
            "pt": "RETORNE À MESA DE RUNAS PARA CONTINUAR OU PEGAR O CORPO",
            "ru": "ВЕРНИТЕСЬ К РУНИЧЕСКОМУ СТОЛУ ДЛЯ ПРОДОЛЖЕНИЯ ИЛИ ЗАБОРА ТЕЛА",
            "pl": "WRÓĆ DO STOŁU RUNICZNEGO, ABY KONTYNUOWAĆ LUB ODEBRAĆ CIAŁO",
            "tr": "DEVAM ETMEK VEYA GÖVDEYİ ALMAK İÇİN RÜN MASASINA DÖN",
            "vi": "QUAY LẠI BÀN PHÙ VĂN ĐỂ TIẾP TỤC HOẶC LẤY THÂN THỂ",
            "th": "กลับไปที่โต๊ะรูนเพื่อวาดต่อหรือเก็บร่าง",
            "id": "KEMBALI KE MEJA RUNE UNTUK MELANJUTKAN ATAU MENGAMBIL TUBUH",
            "ar": "عد إلى طاولة الرون للمتابعة أو استلام الجسد"
        }
    ),
    (
        "", "THE RUNE TABLE CAN FETCH A BODY FROM THE SHARED POOL", "", "",
        {
            "zh-hans": "可直接在工作台取出共享池中的躯体", "zh-hant": "可直接在工作台取出共享池中的軀體",
            "zh-cn": "可直接在工作台取出共享池中的躯体", "zh-tw": "可直接在工作台取出共享池中的軀體",
            "ja": "共有プールからルーン作業台に体を呼び出せます",
            "ko": "룬 작업대에서 공유 보관소의 신체를 꺼낼 수 있습니다",
            "es": "LA MESA DE RUNAS PUEDE TOMAR UN CUERPO DEL POZO COMPARTIDO",
            "fr": "LA TABLE DE RUNES PEUT RÉCUPÉRER UN CORPS DANS LE BASSIN PARTAGÉ",
            "de": "DER RUNENTISCH KANN EINEN KÖRPER AUS DEM GEMEINSAMEN BECKEN HOLEN",
            "it": "IL TAVOLO DELLE RUNE PUÒ PRELEVARE UN CORPO DALLA VASCA CONDIVISA",
            "pt": "A MESA DE RUNAS PODE PEGAR UM CORPO DO POÇO COMPARTILHADO",
            "ru": "РУНИЧЕСКИЙ СТОЛ МОЖЕТ ВЗЯТЬ ТЕЛО ИЗ ОБЩЕГО ПУЛА",
            "pl": "STÓŁ RUNICZNY MOŻE POBRAĆ CIAŁO ZE WSPÓLNEGO ZBIORNIKA",
            "tr": "RÜN MASASI ORTAK HAVUZDAN BİR GÖVDE ÇEKEBİLİR",
            "vi": "BÀN PHÙ VĂN CÓ THỂ LẤY THÂN THỂ TỪ HỒ DÙNG CHUNG",
            "th": "โต๊ะรูนสามารถดึงร่างจากบ่อส่วนกลางได้",
            "id": "MEJA RUNE DAPAT MENGAMBIL TUBUH DARI KOLAM BERSAMA",
            "ar": "يمكن لطاولة الرون جلب جسد من الحوض المشترك"
        }
    ),

    # --- 4. Interactions (22 without args) ---
    (
        "", "POOL ACCEPTS UNFINISHED BODIES ONLY", "", "",
        {
            "zh-hans": "存放池仅接收未完成的躯体", "zh-hant": "存放池僅接收未完成的軀體",
            "zh-cn": "存放池仅接收未完成的躯体", "zh-tw": "存放池僅接收未完成的軀體",
            "ja": "プールは未完成の体のみ受け入れます", "ko": "보관소에는 미완성된 신체만 넣을 수 있습니다",
            "es": "EL POZO SOLO ACEPTA CUERPOS INCOMPLETOS", "fr": "LE BASSIN N'ACCEPTE QUE LES CORPS INACHEVÉS",
            "de": "DAS BECKEN NIMMT NUR UNFERTIGE KÖRPER AN", "it": "LA VASCA ACCETTA SOLO CORPI INCOMPLETI",
            "pt": "O POÇO SÓ ACEITA CORPOS INCOMPLETOS", "ru": "В ПУЛ ПРИНИМАЮТСЯ ТОЛЬКО НЕЗАВЕРШЕННЫЕ ТЕЛА",
            "pl": "ZBIORNIK PRZYJMUJE TYLKO NIEDOKOŃCZONE CIAŁA", "tr": "HAVUZ YALNIZCA TAMAMLANMAMIŞ GÖVDELERİ KABUL EDER",
            "vi": "HỒ CHỈ CHẤP NHẬN THÂN THỂ CHƯA HOÀN THÀNH", "th": "บ่อกักเก็บรับเฉพาะร่างที่ยังไม่เสร็จเท่านั้น",
            "id": "KOLAM HANYA MENERIMA TUBUH YANG BELUM SELESAI", "ar": "يقبل الحوض الأجساد غير المكتملة فقط"
        }
    ),
    (
        "", "STORE UNFINISHED BODY", "", "",
        {
            "zh-hans": "存放未完成躯体", "zh-hant": "存放未完成軀體", "zh-cn": "存放未完成躯体", "zh-tw": "存放未完成軀體",
            "ja": "未完成の体を保管", "ko": "미완성 신체 보관", "es": "GUARDAR CUERPO INCOMPLETO",
            "fr": "STOCKER LE CORPS INACHEVÉ", "de": "UNFERTIGEN KÖRPER LAGERN", "it": "CONSERVA IL CORPO INCOMPLETO",
            "pt": "GUARDAR CORPO INCOMPLETO", "ru": "СОХРАНИТЬ НЕЗАВЕРШЕННОЕ ТЕЛО", "pl": "PRZECHOWAJ NIEDOKOŃCZONE CIAŁO",
            "tr": "TAMAMLANMAMIŞ GÖVDEYİ SAKLA", "vi": "LƯU TRỮ THÂN THỂ CHƯA HOÀN THÀNH", "th": "จัดเก็บร่างที่ยังไม่เสร็จ",
            "id": "SIMPAN TUBUH BELUM SELESAI", "ar": "تخزين جسد غير مكتمل"
        }
    ),
    (
        "", "TAKE FIRST SHARED BODY", "", "",
        {
            "zh-hans": "取出第一个共享躯体", "zh-hant": "取出第一個共享軀體", "zh-cn": "取出第一个共享躯体", "zh-tw": "取出第一個共享軀體",
            "ja": "最初の共有体を取り出す", "ko": "첫 번째 공유 신체 가져오기", "es": "TOMAR EL PRIMER CUERPO COMPARTIDO",
            "fr": "PRENDRE LE PREMIER CORPS PARTAGÉ", "de": "ERSTEN GEMEINSAMEN KÖRPER NEHMEN", "it": "PRENDI IL PRIMO CORPO CONDIVISO",
            "pt": "PEGAR O PRIMEIRO CORPO COMPARTILHADO", "ru": "ВЗЯТЬ ПЕРВОЕ ОБЩЕЕ ТЕЛО", "pl": "WEŹ PIERWSZE WSPÓLNE CIAŁO",
            "tr": "İLK ORTAK GÖVDEYİ AL", "vi": "LẤY THÂN THỂ DÙNG CHUNG ĐẦU TIÊN", "th": "หยิบร่างส่วนกลางร่างแรก",
            "id": "AMBIL TUBUH BERSAMA PERTAMA", "ar": "خذ أول جسد مشترك"
        }
    ),
    (
        "", "POOL EMPTY - BRING A BODY", "", "",
        {
            "zh-hans": "存放池为空 - 请先带来躯体", "zh-hant": "存放池為空 - 請先帶來軀體",
            "zh-cn": "存放池为空 - 请先带来躯体", "zh-tw": "存放池為空 - 請先帶來軀體",
            "ja": "プールが空です - 体を持ってきてください", "ko": "보관소가 비어 있습니다 - 신체를 가져오세요",
            "es": "POZO VACÍO - TRAE UN CUERPO", "fr": "BASSIN VIDE - APPORTEZ UN CORPS",
            "de": "BECKEN LEER - BRINGE EINEN KÖRPER", "it": "VASCA VUOTA - PORTA UN CORPO",
            "pt": "POÇO VAZIO - TRAGA UM CORPO", "ru": "ПУЛ ПУСТ - ПРИНЕСИТЕ ТЕЛО",
            "pl": "ZBIORNIK PUSTY - PRZYNIEŚ CIAŁO", "tr": "HAVUZ BOŞ - BİR GÖVDE GETİR",
            "vi": "HỒ RỖNG - HÃY MANG THÂN THỂ ĐẾN", "th": "บ่อว่างเปล่า - โปรดนำร่างมา",
            "id": "KOLAM KOSONG - BAWA TUBUH", "ar": "الحوض فارغ - احضر جسدا"
        }
    ),
    (
        "", "TABLE IN USE - ANOTHER PLAYER IS PAINTING", "", "",
        {
            "zh-hans": "工作台使用中 - 其他玩家正在绘制", "zh-hant": "工作台使用中 - 其他玩家正在繪製",
            "zh-cn": "工作台使用中 - 其他玩家正在绘制", "zh-tw": "工作台使用中 - 其他玩家正在繪製",
            "ja": "作業台は使用中 - 他のプレイヤーが描画しています",
            "ko": "작업대 사용 중 - 다른 플레이어가 그리는 중입니다",
            "es": "MESA EN USO - OTRO JUGADOR ESTÁ PINTANDO",
            "fr": "TABLE OCCUPÉE - UN AUTRE JOUEUR EST EN TRAIN DE PEINDRE",
            "de": "TISCH BESETZT - EIN ANDERER SPIELER MALT",
            "it": "TAVOLO OCCUPATO - UN ALTRO GIOCATORE STA DIPINGENDO",
            "pt": "MESA EM USO - OUTRO JOGADOR ESTÁ PINTANDO",
            "ru": "СТОЛ ЗАНЯТ - ДРУГОЙ ИГРОК РИСУЕТ",
            "pl": "STÓŁ ZAJĘTY - INNY GRACZ MALUJE",
            "tr": "MASA KULLANIMDA - BAŞKA BİR OYUNCU ÇİZİYOR",
            "vi": "BÀN ĐANG ĐƯỢC DÙNG - NGƯỜI CHƠI KHÁC ĐANG VẼ",
            "th": "โต๊ะกำลังใช้งาน - ผู้เล่นอื่นกำลังวาดอยู่",
            "id": "MEJA SEDANG DIGUNAKAN - PEMAIN LAIN SEDANG MELUKIS",
            "ar": "الطاولة مشغولة - لاعب آخر يقوم بالرسم"
        }
    ),
    (
        "", "TABLE OCCUPIED - PUT DOWN YOUR ITEM FIRST", "", "",
        {
            "zh-hans": "工作台已被占用 - 请先放下手中物品", "zh-hant": "工作台已被佔用 - 請先放下手中物品",
            "zh-cn": "工作台已被占用 - 请先放下手中物品", "zh-tw": "工作台已被佔用 - 請先放下手中物品",
            "ja": "作業台は埋まっています - 先にアイテムを置いてください",
            "ko": "작업대가 차 있습니다 - 먼저 들고 있는 물건을 내려놓으세요",
            "es": "MESA OCUPADA - DEJA TU OBJETO PRIMERO",
            "fr": "TABLE OCCUPÉE - DÉPOSEZ D'ABORD VOTRE OBJET",
            "de": "TISCH BESETZT - LEGE ZUERST DEINEN GEGENSTAND AB",
            "it": "TAVOLO OCCUPATO - POSA PRIMA IL TUO OGGETTO",
            "pt": "MESA OCUPADA - LARGUE SEU ITEM PRIMEIRO",
            "ru": "СТОЛ ЗАНЯТ - СНАЧАЛА ПОЛОЖИТЕ ПРЕДМЕТ",
            "pl": "STÓŁ ZAJĘTY - NAJPIERW ODŁÓŻ PRZEDMIOT",
            "tr": "MASA DOLU - ÖNCE EŞYANI BIRAK",
            "vi": "BÀN ĐÃ ĐẦY - HÃY ĐẶT VẬT PHẨM XUỐNG TRƯỚC",
            "th": "โต๊ะไม่ว่าง - วางไอเทมลงก่อน",
            "id": "MEJA PENUH - LETAKKAN BARANGMU DAHULU",
            "ar": "الطاولة ممتلئة - ضع العنصر أولا"
        }
    ),
    (
        "", "PLACE BODY ON RUNE TABLE", "", "",
        {
            "zh-hans": "将躯体放置在符文工作台", "zh-hant": "將軀體放置在符文工作台",
            "zh-cn": "将躯体放置在符文工作台", "zh-tw": "將軀體放置在符文工作台",
            "ja": "体をルーン作業台に置く", "ko": "룬 작업대에 신체 놓기",
            "es": "COLOCA EL CUERPO EN LA MESA DE RUNAS", "fr": "PLACER LE CORPS SUR LA TABLE DE RUNES",
            "de": "PLATZIERE DEN KÖRPER AUF DEM RUNENTISCH", "it": "POSIZIONA IL CORPO SUL TAVOLO DELLE RUNE",
            "pt": "COLOQUE O CORPO NA MESA DE RUNAS", "ru": "ПОЛОЖИТЕ ТЕЛО НА РУНИЧЕСКИЙ СТОЛ",
            "pl": "POŁÓŻ CIAŁO NA STOLE RUNICZNYM", "tr": "GÖVDEYİ RÜN MASASINA YERLEŞTİR",
            "vi": "ĐẶT THÂN THỂ LÊN BÀN PHÙ VĂN", "th": "วางร่างลงบนโต๊ะรูน",
            "id": "LETAKKAN TUBUH DI MEJA RUNE", "ar": "ضع الجسد على طاولة الرون"
        }
    ),
    (
        "", "TABLE NEEDS AN UNFINISHED BODY", "", "",
        {
            "zh-hans": "工作台需要放置未完成的躯体", "zh-hant": "工作台需要放置未完成的軀體",
            "zh-cn": "工作台需要放置未完成的躯体", "zh-tw": "工作台需要放置未完成的軀體",
            "ja": "作業台には未完成の体が必要です", "ko": "작업대에는 미완성 신체가 필요합니다",
            "es": "LA MESA NECESITA UN CUERPO INCOMPLETO", "fr": "LA TABLE A BESOIN D'UN CORPS INACHEVÉ",
            "de": "DER TISCH BRAUCHT EINEN UNFERTIGEN KÖRPER", "it": "IL TAVOLO RICHIEDE UN CORPO INCOMPLETO",
            "pt": "A MESA PRECISA DE UM CORPO INCOMPLETO", "ru": "ДЛЯ СТОЛА ТРЕБУЕТСЯ НЕЗАВЕРШЕННОЕ ТЕЛО",
            "pl": "STÓŁ WYMAGA NIEDOKOŃCZONEGO CIAŁA", "tr": "MASAYA TAMAMLANMAMIŞ BİR GÖVDE LAZIM",
            "vi": "BÀN CẦN THÂN THỂ CHƯA HOÀN THÀNH", "th": "โต๊ะต้องการร่างที่ยังไม่เสร็จ",
            "id": "MEJA MEMBUTUHKAN TUBUH BELUM SELESAI", "ar": "تحتاج الطاولة إلى جسد غير مكتمل"
        }
    ),
    (
        "", "COLLECT COMPLETED RUNE BODY", "", "",
        {
            "zh-hans": "领取已完成画符的躯体", "zh-hant": "領取已完成畫符的軀體",
            "zh-cn": "领取已完成画符的躯体", "zh-tw": "領取已完成畫符的軀體",
            "ja": "完成したルーンの体を回収", "ko": "완성된 룬 신체 회수",
            "es": "RECOGER CUERPO RÚNICO COMPLETADO", "fr": "RÉCUPÉRER LE CORPS RUNIQUE TERMINÉ",
            "de": "FERTIGEN RUNENKÖRPER ABHOLEN", "it": "RITIRA IL CORPO RUNICO COMPLETATO",
            "pt": "PEGAR CORPO RÚNICO CONCLUÍDO", "ru": "ЗАБРАТЬ ГОТОВОЕ РУНИЧЕСКОЕ ТЕЛО",
            "pl": "ODBIERZ DOKOŃCZONE CIAŁO RUNICZNE", "tr": "TAMAMLANMIŞ RÜNLÜ GÖVDESİNİ AL",
            "vi": "LẤY THÂN THỂ PHÙ VĂN HOÀN CHỈNH", "th": "เก็บร่างรูนที่เสร็จสมบูรณ์",
            "id": "AMBIL TUBUH RUNE YANG SELESAI", "ar": "استلم جسد الرون المكتمل"
        }
    ),
    (
        "", "CONTINUE PAINTING THE BODY", "", "",
        {
            "zh-hans": "继续绘制躯体符文", "zh-hant": "繼續繪製軀體符文",
            "zh-cn": "继续绘制躯体符文", "zh-tw": "繼續繪製軀體符文",
            "ja": "体の描画を続ける", "ko": "신체 그리기 계속하기",
            "es": "CONTINUAR PINTANDO EL CUERPO", "fr": "CONTINUER À PEINDRE LE CORPS",
            "de": "WEITER AM KÖRPER MALEN", "it": "CONTINUA A DIPINGERE IL CORPO",
            "pt": "CONTINUAR PINTANDO O CORPO", "ru": "ПРОДОЛЖИТЬ РИСОВАНИЕ НА ТЕЛЕ",
            "pl": "KONTYNUUJ MALOWANIE CIAŁA", "tr": "GÖVDEYİ ÇİZMEYE DEVAM ET",
            "vi": "TIẾP TỤC VẼ LÊN THÂN THỂ", "th": "วาดร่างต่อไป",
            "id": "LANJUTKAN MELUKIS TUBUH", "ar": "تابع الرسم على الجسد"
        }
    ),
    (
        "", "FETCH SHARED BODY AND PAINT", "", "",
        {
            "zh-hans": "从共享池取出躯体并绘制", "zh-hant": "從共享池取出軀體並繪製",
            "zh-cn": "从共享池取出躯体并绘制", "zh-tw": "從共享池取出軀體並繪製",
            "ja": "共有体を取得して描画", "ko": "공유 신체를 꺼내 그리기",
            "es": "OBTENER CUERPO COMPARTIDO Y PINTAR", "fr": "RÉCUPÉRER UN CORPS PARTAGÉ ET PEINDRE",
            "de": "GEMEINSAMEN KÖRPER HOLEN UND MALEN", "it": "PRELEVA IL CORPO CONDIVISO E DIPINGI",
            "pt": "PEGAR CORPO COMPARTILHADO E PINTAR", "ru": "ВЗЯТЬ ОБЩЕЕ ТЕЛО И РИСОВАТЬ",
            "pl": "POBIERZ WSPÓLNE CIAŁO I MALUJ", "tr": "ORTAK GÖVDEYİ AL VE ÇİZ",
            "vi": "LẤY THÂN THỂ DÙNG CHUNG VÀ VẼ", "th": "ดึงร่างส่วนกลางมาวาด",
            "id": "AMBIL TUBUH BERSAMA DAN LUKIS", "ar": "اجلب الجسد المشترك وارسم"
        }
    ),
    (
        "", "TABLE EMPTY - BRING A BODY", "", "",
        {
            "zh-hans": "工作台为空 - 请先带来躯体", "zh-hant": "工作台為空 - 請先帶來軀體",
            "zh-cn": "工作台为空 - 请先带来躯体", "zh-tw": "工作台為空 - 請先帶來軀體",
            "ja": "作業台が空です - 体を持ってきてください", "ko": "작업대가 비어 있습니다 - 신체를 가져오세요",
            "es": "MESA VACÍA - TRAE UN CUERPO", "fr": "TABLE VIDE - APPORTEZ UN CORPS",
            "de": "TISCH LEER - BRINGE EINEN KÖRPER", "it": "TAVOLO VUOTO - PORTA UN CORPO",
            "pt": "MESA VAZIA - TRAGA UM CORPO", "ru": "СТОЛ ПУСТ - ПРИНЕСИТЕ ТЕЛО",
            "pl": "STÓŁ PUSTY - PRZYNIEŚ CIAŁO", "tr": "MASA BOŞ - BİR GÖVDE GETİR",
            "vi": "BÀN RỖNG - HÃY MANG THÂN THỂ ĐẾN", "th": "โต๊ะว่าง - โปรดนำร่างมา",
            "id": "MEJA KOSONG - BAWA TUBUH", "ar": "الطاولة فارغة - احضر جسدا"
        }
    ),
    (
        "", "POTION SHELF FULL - COLLECT A POTION", "", "",
        {
            "zh-hans": "药水架已满 - 请先领取药水", "zh-hant": "藥水架已滿 - 請先領取藥水",
            "zh-cn": "药水架已满 - 请先领取药水", "zh-tw": "藥水架已滿 - 請先領取藥水",
            "ja": "ポーション棚が満杯です - ポーションを回収してください", "ko": "포션 선반이 가득 찼습니다 - 포션을 수령하세요",
            "es": "ESTANTE LLENO - RECOGE UNA POCIÓN", "fr": "ÉTAGÈRE PLEINE - RÉCUPÉREZ UNE POTION",
            "de": "TRANKREGAL VOLL - NIMM EINEN TRANK", "it": "SCAFFALE PIENO - PRENDI UNA POZIONE",
            "pt": "PRATELEIRA CHEIA - PEGUE UMA POÇÃO", "ru": "ПОЛКА ПОЛНА - ЗАБЕРИТЕ ЗЕЛЬЕ",
            "pl": "PÓŁKA PEŁNA - ODBIERZ MIKSTURĘ", "tr": "İKSİR RAFI DOLU - BİR İKSİR AL",
            "vi": "GIÁ ĐÃ ĐẦY - HÃY LẤY THUỐC", "th": "ชั้นวางเต็ม - เก็บยาออกไป",
            "id": "RAK PENUH - AMBIL RAMUAN", "ar": "الرف ممتلئ - خذ جرعة"
        }
    ),
    (
        "", "ALTAR BUSY - WAIT FOR CONVERSION", "", "",
        {
            "zh-hans": "祭坛忙碌中 - 请等待转化完成", "zh-hant": "祭壇忙碌中 - 請等待轉化完成",
            "zh-cn": "祭坛忙碌中 - 请等待转化完成", "zh-tw": "祭壇忙碌中 - 請等待轉化完成",
            "ja": "祭壇は使用中 - 変換をお待ちください", "ko": "제단 작동 중 - 변환을 기다리세요",
            "es": "ALTAR OCUPADO - ESPERA LA CONVERSIÓN", "fr": "AUTEL OCCUPÉ - ATTENDEZ LA CONVERSION",
            "de": "ALTAR BESCHÄFTIGT - WARTE AUF DIE UMWANDLUNG", "it": "ALTARE OCCUPATO - ATTENDI LA CONVERSIONE",
            "pt": "ALTAR OCUPADO - ESPERE A CONVERSÃO", "ru": "АЛТАРЬ ЗАНЯТ - ЖДИТЕ ПРЕОБРАЗОВАНИЯ",
            "pl": "OŁTARZ ZAJĘTY - ZACZEKAJ NA KONWERSJĘ", "tr": "SUNAK MEŞGUL - DÖNÜŞÜMÜ BEKLE",
            "vi": "BÀN THỜ ĐANG BẬN - HÃY CHỜ CHUYỂN HÓA", "th": "แท่นบูชาไม่ว่าง - รอการแปลงสภาพ",
            "id": "ALTAR SIBUK - TUNGGU KONVERSI", "ar": "المذبح مشغول - انتظر التحويل"
        }
    ),
    (
        "", "INSERT COMPLETED RUNE BODY", "", "",
        {
            "zh-hans": "投入已完成画符的躯体", "zh-hant": "投入已完成畫符的軀體",
            "zh-cn": "投入已完成画符的躯体", "zh-tw": "投入已完成畫符的軀體",
            "ja": "完成したルーンの体を投入", "ko": "완성된 룬 신체 투입",
            "es": "INSERTAR CUERPO RÚNICO COMPLETADO", "fr": "INSÉRER LE CORPS RUNIQUE TERMINÉ",
            "de": "FERTIGEN RUNENKÖRPER EINLEGEN", "it": "INSERISCI IL CORPO RUNICO COMPLETATO",
            "pt": "INSERIR CORPO RÚNICO CONCLUÍDO", "ru": "ВЛОЖИТЬ ГОТОВОЕ РУНИЧЕСКОЕ ТЕЛО",
            "pl": "WŁÓŻ DOKOŃCZONE CIAŁO RUNICZNE", "tr": "TAMAMLANMIŞ RÜNLÜ GÖVDESİNİ YERLEŞTİR",
            "vi": "ĐƯA THÂN THỂ PHÙ VĂN HOÀN THÀNH VÀO", "th": "ใส่ร่างรูนที่เสร็จสมบูรณ์",
            "id": "MASUKKAN TUBUH RUNE YANG SELESAI", "ar": "أدخل جسد الرون المكتمل"
        }
    ),
    (
        "", "ALTAR NEEDS A COMPLETED RUNE BODY", "", "",
        {
            "zh-hans": "祭坛需要投入画完符文的躯体", "zh-hant": "祭壇需要投入畫完符文的軀體",
            "zh-cn": "祭坛需要投入画完符文的躯体", "zh-tw": "祭壇需要投入畫完符文的軀體",
            "ja": "祭壇には完成したルーンの体が必要です", "ko": "제단에는 완성된 룬 신체가 필요합니다",
            "es": "EL ALTAR NECESITA UN CUERPO RÚNICO COMPLETADO", "fr": "L'AUTEL A BESOIN D'UN CORPS RUNIQUE TERMINÉ",
            "de": "DER ALTAR BRAUCHT EINEN FERTIGEN RUNENKÖRPER", "it": "L'ALTARE RICHIEDE UN CORPO RUNICO COMPLETATO",
            "pt": "O ALTAR PRECISA DE UM CORPO RÚNICO CONCLUÍDO", "ru": "ДЛЯ АЛТАРЯ ТРЕБУЕТСЯ ГОТОВОЕ РУНИЧЕСКОЕ ТЕЛО",
            "pl": "OŁTARZ WYMAGA DOKOŃCZONEGO CIAŁA RUNICZNEGO", "tr": "SUNAĞA TAMAMLANMIŞ BİR RÜNLÜ GÖVDE LAZIM",
            "vi": "BÀN THỜ CẦN THÂN THỂ PHÙ VĂN HOÀN THÀNH", "th": "แท่นบูชาต้องการร่างรูนที่เสร็จแล้ว",
            "id": "ALTAR MEMBUTUHKAN TUBUH RUNE YANG SELESAI", "ar": "يحتاج المذبح إلى جسد رون مكتمل"
        }
    ),
    (
        "", "HANDS FULL - PUT DOWN YOUR ITEM", "", "",
        {
            "zh-hans": "双手已满 - 请先放下手中物品", "zh-hant": "雙手已滿 - 請先放下手中物品",
            "zh-cn": "双手已满 - 请先放下手中物品", "zh-tw": "雙手已滿 - 請先放下手中物品",
            "ja": "手が塞がっています - アイテムを置いてください", "ko": "손이 가득 찼습니다 - 물건을 내려놓으세요",
            "es": "MANOS LLENAS - DEJA TU OBJETO", "fr": "MAINS PLEINES - DÉPOSEZ VOTRE OBJET",
            "de": "HÄNDE VOLL - LEGE DEINEN GEGENSTAND AB", "it": "MANI OCCUPATE - POSA IL TUO OGGETTO",
            "pt": "MÃOS CHEIAS - LARGUE SEU ITEM", "ru": "РУКИ ЗАНЯТЫ - ПОЛОЖИТЕ ПРЕДМЕТ",
            "pl": "PEŁNE RĘCE - ODŁÓŻ PRZEDMIOT", "tr": "ELLERİN DOLU - EŞYANI BIRAK",
            "vi": "TAY ĐÃ ĐẦY - HÃY ĐẶT VẬT PHẨM XUỐNG", "th": "มือไม่ว่าง - วางไอเทมลงก่อน",
            "id": "TANGAN PENUH - LETAKKAN BARANGMU", "ar": "يديك ممتلئتان - ضع العنصر"
        }
    ),
    (
        "", "COLLECT READY POTION", "", "",
        {
            "zh-hans": "领取炼制好的药水", "zh-hant": "領取煉製好的藥水",
            "zh-cn": "领取炼制好的药水", "zh-tw": "領取煉製好的藥水",
            "ja": "完成したポーションを回収", "ko": "완성된 포션 수령",
            "es": "RECOGER POCIÓN LISTA", "fr": "RÉCUPÉRER LA POTION PRÊTE",
            "de": "FERTIGEN TRANK ABHOLEN", "it": "PRENDI LA POZIONE PRONTA",
            "pt": "PEGAR POÇÃO PRONTA", "ru": "ЗАБРАТЬ ГОТОВОЕ ЗЕЛЬЕ",
            "pl": "ODBIERZ GOTOWĄ MIKSTURĘ", "tr": "HAZIR İKSİRİ AL",
            "vi": "LẤY THUỐC ĐÃ SẴN SÀNG", "th": "เก็บยาที่พร้อมแล้ว",
            "id": "AMBIL RAMUAN YANG SIAP", "ar": "استلم الجرعة الجاهزة"
        }
    ),
    (
        "", "NO POTION READY - USE THE ALTAR FIRST", "", "",
        {
            "zh-hans": "尚无成品药水 - 请先使用祭坛转化", "zh-hant": "尚無成品藥水 - 請先使用祭壇轉化",
            "zh-cn": "尚无成品药水 - 请先使用祭坛转化", "zh-tw": "尚無成品藥水 - 請先使用祭壇轉化",
            "ja": "ポーションの準備ができていません - まず祭壇を使用してください",
            "ko": "준비된 포션이 없습니다 - 먼저 제단을 사용하세요",
            "es": "NO HAY POCIÓN LISTA - USA EL ALTAR PRIMERO",
            "fr": "AUCUNE POTION PRÊTE - UTILISEZ D'ABORD L'AUTEL",
            "de": "KEIN TRANK BEREIT - BENUTZE ZUERST DEN ALTAR",
            "it": "NESSUNA POZIONE PRONTA - USA PRIMA L'ALTARE",
            "pt": "NENHUMA POÇÃO PRONTA - USE O ALTAR PRIMEIRO",
            "ru": "НЕТ ГОТОВЫХ ЗЕЛИЙ - СНАЧАЛА ИСПОЛЬЗУЙТЕ АЛТАРЬ",
            "pl": "BRAK GOTOWYCH MIKSTUR - NAJPIERW UŻYJ OŁTARZA",
            "tr": "HAZIR İKSİR YOK - ÖNCE SUNAĞI KULLAN",
            "vi": "CHƯA CÓ THUỐC SẴN SÀNG - HÃY DÙNG BÀN THỜ TRƯỚC",
            "th": "ยังไม่มียาที่พร้อม - ใช้แท่นบูชาก่อน",
            "id": "TIDAK ADA RAMUAN SIAP - GUNAKAN ALTAR DAHULU",
            "ar": "لا توجد جرعة جاهزة - استخدم المذبح أولا"
        }
    ),
    (
        "", "EQUIP A POTION TO OFFER", "", "",
        {
            "zh-hans": "装备药水以进行提交", "zh-hant": "裝備藥水以進行提交",
            "zh-cn": "装备药水以进行提交", "zh-tw": "裝備藥水以進行提交",
            "ja": "捧げるポーションを装備してください", "ko": "바칠 포션을 장착하세요",
            "es": "EQUIPA UNA POCIÓN PARA OFRECER", "fr": "ÉQUIPEZ UNE POTION À OFFRIR",
            "de": "RÜSTE EINEN TRANK ZUM OPFERN AUS", "it": "EQUIPAGGIA UNA POZIONE DA OFFRIRE",
            "pt": "EQUIPE UMA POÇÃO PARA OFERECER", "ru": "ВОЗЬМИТЕ ЗЕЛЬЕ ДЛЯ ПОЖЕРТВОВАНИЯ",
            "pl": "WYPOSAŻ MIKSTURĘ, ABY JĄ OFIAROWAĆ", "tr": "SUNMAK İÇİN BİR İKSİR KUŞAN",
            "vi": "TRANG BỊ THUỐC ĐỂ DÂNG LÊN", "th": "ติดตั้งยาเพื่อถวาย",
            "id": "GUNAKAN RAMUAN UNTUK MEMPERSEMBAHKAN", "ar": "تزود بالجرعة لتقديمها"
        }
    ),
    (
        "", "BRING A POTION TO OFFER", "", "",
        {
            "zh-hans": "携带药水前来提交", "zh-hant": "攜帶藥水前來提交",
            "zh-cn": "携带药水前来提交", "zh-tw": "攜帶藥水前來提交",
            "ja": "捧げるポーションを持ってきてください", "ko": "바칠 포션을 가져오세요",
            "es": "TRAE UNA POCIÓN PARA OFRECER", "fr": "APPORTEZ UNE POTION À OFFRIR",
            "de": "BRINGE EINEN TRANK ZUM OPFERN", "it": "PORTA UNA POZIONE DA OFFRIRE",
            "pt": "TRAGA UMA POÇÃO PARA OFERECER", "ru": "ПРИНЕСИТЕ ЗЕЛЬЕ ДЛЯ ПОЖЕРТВОВАНИЯ",
            "pl": "PRZYNIEŚ MIKSTURĘ DO OFIAROWANIA", "tr": "SUNMAK İÇİN BİR İKSİR GETİR",
            "vi": "MANG THUỐC ĐẾN ĐỂ DÂNG LÊN", "th": "นำยามาเพื่อถวาย",
            "id": "BAWA RAMUAN UNTUK DIPERSEMBAHKAN", "ar": "احضر جرعة لتقديمها"
        }
    ),
    (
        "", "SHOULDER CARRY BODY", "", "",
        {
            "zh-hans": "肩扛躯体", "zh-hant": "肩扛軀體", "zh-cn": "肩扛躯体", "zh-tw": "肩扛軀體",
            "ja": "体を肩に担ぐ", "ko": "신체 어깨에 메기", "es": "LLEVAR CUERPO AL HOMBRO",
            "fr": "PORTER LE CORPS SUR L'ÉPAULE", "de": "KÖRPER AUF DER SCHULTER TRAGEN", "it": "PORTA IL CORPO IN SPALLA",
            "pt": "CARREGAR CORPO NO OMBRO", "ru": "НЕСТИ ТЕЛО НА ПЛЕЧЕ", "pl": "NIEŚ CIAŁO NA RAMIENIU",
            "tr": "GÖVDEYİ OMUZDA TAŞI", "vi": "VÁC THÂN THỂ LÊN VAI", "th": "แบกร่างบนไหล่",
            "id": "PIKUL TUBUH DI PUNDAK", "ar": "احمل الجسد على الكتف"
        }
    ),

    # --- 5. Hud & Combat (10 without args) ---
    (
        "", "ALTAR READY - SHELF FULL", "", "",
        {
            "zh-hans": "祭坛已就绪 - 药水架已满", "zh-hant": "祭壇已就緒 - 藥水架已滿",
            "zh-cn": "祭坛已就绪 - 药水架已满", "zh-tw": "祭壇已就緒 - 藥水架已滿",
            "ja": "祭壇完了 - 棚が満杯です", "ko": "제단 완료 - 선반 가득 참",
            "es": "ALTAR LISTO - ESTANTE LLENO", "fr": "AUTEL PRÊT - ÉTAGÈRE PLEINE",
            "de": "ALTAR BEREIT - REGAL VOLL", "it": "ALTARE PRONTO - SCAFFALE PIENO",
            "pt": "ALTAR PRONTO - PRATELEIRA CHEIA", "ru": "АЛТАРЬ ГОТОВ - ПОЛКА ПОЛНА",
            "pl": "OŁTARZ GOTOWY - PÓŁKA PEŁNA", "tr": "SUNAK HAZIR - RAF DOLU",
            "vi": "BÀN THỜ SẴN SÀNG - GIÁ ĐÃ ĐẦY", "th": "แท่นบูชาพร้อม - ชั้นวางเต็ม",
            "id": "ALTAR SIAP - RAK PENUH", "ar": "المذبح جاهز - الرف ممتلئ"
        }
    ),
    (
        "", "CARRYING POTION", "", "",
        {
            "zh-hans": "正搬运药水", "zh-hant": "正搬運藥水", "zh-cn": "正搬运药水", "zh-tw": "正搬運藥水",
            "ja": "ポーション運搬中", "ko": "포션 운반 중", "es": "LLEVANDO POCIÓN",
            "fr": "TRANSPORT D'UNE POTION", "de": "TRÄGT TRANK", "it": "TRASPORTO POZIONE",
            "pt": "CARREGANDO POÇÃO", "ru": "НЕСЕТ ЗЕЛЬЕ", "pl": "NIESIE MIKSTURĘ",
            "tr": "İKSİR TAŞINIYOR", "vi": "ĐANG MANG THUỐC", "th": "กำลังพกยา",
            "id": "MEMBAWA RAMUAN", "ar": "يحمل جرعة"
        }
    ),
    (
        "", "CARRYING RUNE BODY", "", "",
        {
            "zh-hans": "正搬运符文躯体", "zh-hant": "正搬運符文軀體", "zh-cn": "正搬运符文躯体", "zh-tw": "正搬運符文軀體",
            "ja": "ルーンの体を運搬中", "ko": "룬 신체 운반 중", "es": "LLEVANDO CUERPO RÚNICO",
            "fr": "TRANSPORT D'UN CORPS RUNIQUE", "de": "TRÄGT RUNENKÖRPER", "it": "TRASPORTO CORPO RUNICO",
            "pt": "CARREGANDO CORPO RÚNICO", "ru": "НЕСЕТ РУНИЧЕСКОЕ ТЕЛО", "pl": "NIESIE CIAŁO RUNICZNE",
            "tr": "RÜNLÜ GÖVDE TAŞINIYOR", "vi": "ĐANG MANG THÂN THỂ PHÙ VĂN", "th": "กำลังพกร่างรูน",
            "id": "MEMBAWA TUBUH RUNE", "ar": "يحمل جسد رون"
        }
    ),
    (
        "", "CARRYING BODY", "", "",
        {
            "zh-hans": "正搬运躯体", "zh-hant": "正搬運軀體", "zh-cn": "正搬运躯体", "zh-tw": "正搬運軀體",
            "ja": "体を運搬中", "ko": "신체 운반 중", "es": "LLEVANDO CUERPO",
            "fr": "TRANSPORT D'UN CORPS", "de": "TRÄGT KÖRPER", "it": "TRASPORTO CORPO",
            "pt": "CARREGANDO CORPO", "ru": "НЕСЕТ ТЕЛО", "pl": "NIESIE CIAŁO",
            "tr": "GÖVDE TAŞINIYOR", "vi": "ĐANG MANG THÂN THỂ", "th": "กำลังพกร่าง",
            "id": "MEMBAWA TUBUH", "ar": "يحمل جسدا"
        }
    ),
    (
        "", "HANDS EMPTY", "", "",
        {
            "zh-hans": "双手空闲", "zh-hant": "雙手空閒", "zh-cn": "双手空闲", "zh-tw": "雙手空閒",
            "ja": "手が空いています", "ko": "빈 손", "es": "MANOS VACÍAS",
            "fr": "MAINS VIDES", "de": "HÄNDE FREI", "it": "MANI LIBERE",
            "pt": "MÃOS VAZIAS", "ru": "РУКИ СВОБОДНЫ", "pl": "PUSTE RĘCE",
            "tr": "ELLER BOŞ", "vi": "TAY TRỐNG", "th": "มือว่าง",
            "id": "TANGAN KOSONG", "ar": "الأيدي فارغة"
        }
    ),
    (
        "", "HOLD AND DRAG TO PAINT AND ROTATE", "", "",
        {
            "zh-hans": "按住并拖动以旋转白膜并连续涂画",
            "zh-hant": "按住並拖曳以旋轉白膜並連續塗畫",
            "zh-cn": "按住并拖动以旋转白膜并连续涂画",
            "zh-tw": "按住並拖曳以旋轉白膜並連續塗畫",
            "ja": "長押し＆ドラッグで回転しながら連続描画",
            "ko": "길게 누르고 드래그하여 회전하며 연속으로 그리세요",
            "es": "MANTÉN Y ARRASTRA PARA PINTAR Y GIRAR",
            "fr": "MAINTENEZ ET GLISSEZ POUR PEINDRE ET PIVOTER",
            "de": "HALTEN UND ZIEHEN ZUM MALEN UND DREHEN",
            "it": "TIENI PREMUTO E TRASCINA PER DIPINGERE E RUOTARE",
            "pt": "SEGURE E ARRASTE PARA PINTAR E GIRAR",
            "ru": "УДЕРЖИВАЙТЕ И ВЕДИТЕ, ЧТОБЫ РИСОВАТЬ И ВРАЩАТЬ",
            "pl": "PRZYTRZYMAJ I PRZECIĄGNIJ, ABY MALOWAĆ I OBRACAĆ",
            "tr": "BOYAMAK VE DÖNDÜRMEK İÇİN BASILI TUTUP SÜRÜKLE",
            "vi": "NHẤN GIỮ VÀ KÉO ĐỂ VẼ VÀ XOAY",
            "th": "กดค้างแล้วลากเพื่อวาดและหมุน",
            "id": "TAHAN DAN GESER UNTUK MELUKIS DAN MEMUTAR",
            "ar": "اضغط مطولًا واسحب للرسم والتدوير"
        }
    ),
    (
        "", "HOLD AND DRAG TO PAINT RUNES", "", "",
        {
            "zh-hans": "按住并拖动以在躯体上绘制符文",
            "zh-hant": "按住並拖曳以在軀體上繪製符文",
            "zh-cn": "按住并拖动以在躯体上绘制符文",
            "zh-tw": "按住並拖曳以在軀體上繪製符文",
            "ja": "長押し＆ドラッグで体にルーンを描く",
            "ko": "길게 누르고 드래그하여 신체에 룬을 그리세요",
            "es": "MANTÉN Y ARRASTRA PARA PINTAR RUNAS",
            "fr": "MAINTENEZ ET GLISSEZ POUR PEINDRE LES RUNES",
            "de": "HALTEN UND ZIEHEN, UM RUNEN ZU MALEN",
            "it": "TIENI PREMUTO E TRASCINA PER DIPINGERE LE RUNE",
            "pt": "SEGURE E ARRASTE PARA PINTAR RUNAS",
            "ru": "УДЕРЖИВАЙТЕ И ВЕДИТЕ, ЧТОБЫ РИСОВАТЬ РУНЫ",
            "pl": "PRZYTRZYMAJ I PRZECIĄGNIJ, ABY MALOWAĆ RUNY",
            "tr": "RÜN ÇİZMEK İÇİN BASILI TUTUP SÜRÜKLE",
            "vi": "NHẤN GIỮ VÀ KÉO ĐỂ VẼ PHÙ VĂN",
            "th": "กดค้างแล้วลากเพื่อวาดรูน",
            "id": "TAHAN DAN GESER UNTUK MELUKIS RUNE",
            "ar": "اضغط مطولًا واسحب لرسم الرون"
        }
    ),
    (
        "", "TAKE TABLE BODY", "", "",
        {
            "zh-hans": "取走台面躯体", "zh-hant": "取走台面軀體", "zh-cn": "取走台面躯体", "zh-tw": "取走台面軀體",
            "ja": "作業台の体を回収", "ko": "작업대 신체 가져오기", "es": "TOMAR CUERPO DE LA MESA",
            "fr": "PRENDRE LE CORPS SUR LA TABLE", "de": "KÖRPER VOM TISCH NEHMEN", "it": "PRENDI IL CORPO DAL TAVOLO",
            "pt": "PEGAR CORPO DA MESA", "ru": "ВЗЯТЬ ТЕЛО СО СТОЛА", "pl": "WEŹ CIAŁO ZE STOŁU",
            "tr": "MASADAKİ GÖVDEYİ AL", "vi": "LẤY THÂN THỂ TRÊN BÀN", "th": "หยิบร่างบนโต๊ะ",
            "id": "AMBIL TUBUH DARI MEJA", "ar": "خذ جسد الطاولة"
        }
    ),
    (
        "", "DROP", "", "",
        {
            "zh-hans": "放下", "zh-hant": "放下", "zh-cn": "放下", "zh-tw": "放下",
            "ja": "落とす", "ko": "내려놓기", "es": "SOLTAR", "fr": "LÂCHER",
            "de": "FALLENLASSEN", "it": "LASCIA", "pt": "LARGAR", "ru": "БРОСИТЬ",
            "pl": "UPUŚĆ", "tr": "BIRAK", "vi": "THẢ XUỐNG", "th": "ปล่อย",
            "id": "JATUHKAN", "ar": "إسقاط"
        }
    ),
    (
        "", "STUNNED", "", "",
        {
            "zh-hans": "已击晕", "zh-hant": "已擊暈", "zh-cn": "已击晕", "zh-tw": "已擊暈",
            "ja": "気絶", "ko": "기절함", "es": "ATURDIDO", "fr": "ASSOMMÉ",
            "de": "BETÄUBT", "it": "STORDITO", "pt": "ATORDIDO", "ru": "ОГЛУШЕН",
            "pl": "OGŁUSZONY", "tr": "BAYGIN", "vi": "ĐÃ CHOÁNG", "th": "สตันแล้ว",
            "id": "PINGSAN", "ar": "مصعوق"
        }
    ),
    (
        "", "STUNNED - CARRY THE BODY", "", "",
        {
            "zh-hans": "已击晕 - 搬运躯体", "zh-hant": "已擊暈 - 搬運軀體", "zh-cn": "已击晕 - 搬运躯体", "zh-tw": "已擊暈 - 搬運軀體",
            "ja": "気絶 - 体を運んでください", "ko": "기절함 - 신체를 운반하세요",
            "es": "ATURDIDO - LLEVA EL CUERPO", "fr": "ASSOMMÉ - PORTEZ LE CORPS",
            "de": "BETÄUBT - TRAGE DEN KÖRPER", "it": "STORDITO - TRASPORTA IL CORPO",
            "pt": "ATORDIDO - CARREGUE O CORPO", "ru": "ОГЛУШЕН - НЕСИТЕ ТЕЛО",
            "pl": "OGŁUSZONY - PRZENIEŚ CIAŁO", "tr": "BAYGIN - GÖVDEYİ TAŞI",
            "vi": "ĐÃ CHOÁNG - HÃY MANG THÂN THỂ", "th": "สตันแล้ว - แบกร่างไป",
            "id": "PINGSAN - BAWA TUBUH", "ar": "مصعوق - احمل الجسد"
        }
    ),

    # --- 6. Notices (33 without args) ---
    (
        "", "The table is in use.", "", "",
        {
            "zh-hans": "工作台正在使用中。", "zh-hant": "工作台正在使用中。", "zh-cn": "工作台正在使用中。", "zh-tw": "工作台正在使用中。",
            "ja": "作業台は使用中です。", "ko": "작업대가 사용 중입니다.", "es": "La mesa está en uso.",
            "fr": "La table est utilisée.", "de": "Der Tisch wird benutzt.", "it": "Il tavolo è in uso.",
            "pt": "A mesa está em uso.", "ru": "Стол используется.", "pl": "Stół jest w użyciu.",
            "tr": "Masa kullanımda.", "vi": "Bàn đang được sử dụng.", "th": "โต๊ะกำลังถูกใช้งาน",
            "id": "Meja sedang digunakan.", "ar": "الطاولة قيد الاستخدام."
        }
    ),
    (
        "", "Store unfinished bodies here.", "", "",
        {
            "zh-hans": "此处仅存放未完成的躯体。", "zh-hant": "此處僅存放未完成的軀體。", "zh-cn": "此处仅存放未完成的躯体。", "zh-tw": "此處僅存放未完成的軀體。",
            "ja": "未完成の体はここに保管してください。", "ko": "미완성 신체는 여기에 보관하세요.", "es": "Guarda cuerpos incompletos aquí.",
            "fr": "Stockez les corps inachevés ici.", "de": "Lagere unfertige Körper hier.", "it": "Conserva i corpi incompleti qui.",
            "pt": "Guarde corpos incompletos aqui.", "ru": "Храните незавершенные тела здесь.", "pl": "Tutaj przechowuj niedokończone ciała.",
            "tr": "Tamamlanmamış gövdeleri buraya koy.", "vi": "Lưu trữ thân thể chưa hoàn thành tại đây.", "th": "จัดเก็บร่างที่ยังไม่เสร็จที่นี่",
            "id": "Simpan tubuh belum selesai di sini.", "ar": "خزن الأجساد غير المكتملة هنا."
        }
    ),
    (
        "", "The holding pool is full.", "", "",
        {
            "zh-hans": "存放池已满。", "zh-hant": "存放池已滿。", "zh-cn": "存放池已满。", "zh-tw": "存放池已滿。",
            "ja": "保管プールが満杯です。", "ko": "보관소가 가득 찼습니다.", "es": "El pozo de contención está lleno.",
            "fr": "Le bassin est plein.", "de": "Das Auffangbecken ist voll.", "it": "La vasca è piena.",
            "pt": "O poço de contenção está cheio.", "ru": "Пул хранения заполнен.", "pl": "Zbiornik jest pełny.",
            "tr": "Tutma havuzu dolu.", "vi": "Hồ chứa đã đầy.", "th": "บ่อกักเก็บเต็มแล้ว",
            "id": "Kolam penampungan penuh.", "ar": "حوض الاحتجاز ممتلئ."
        }
    ),
    (
        "", "The holding pool is empty.", "", "",
        {
            "zh-hans": "存放池为空。", "zh-hant": "存放池為空。", "zh-cn": "存放池为空。", "zh-tw": "存放池為空。",
            "ja": "保管プールが空です。", "ko": "보관소가 비어 있습니다.", "es": "El pozo de contención está vacío.",
            "fr": "Le bassin est vide.", "de": "Das Auffangbecken ist leer.", "it": "La vasca è vuota.",
            "pt": "O poço de contenção está vazio.", "ru": "Пул хранения пуст.", "pl": "Zbiornik jest pusty.",
            "tr": "Tutma havuzu boş.", "vi": "Hồ chứa trống rỗng.", "th": "บ่อกักเก็บว่างเปล่า",
            "id": "Kolam penampungan kosong.", "ar": "حوض الاحتجاز فارغ."
        }
    ),
    (
        "", "The table is occupied.", "", "",
        {
            "zh-hans": "工作台已被占用。", "zh-hant": "工作台已被佔用。", "zh-cn": "工作台已被占用。", "zh-tw": "工作台已被佔用。",
            "ja": "作業台は埋まっています。", "ko": "작업대가 차 있습니다.", "es": "La mesa está ocupada.",
            "fr": "La table est occupée.", "de": "Der Tisch ist belegt.", "it": "Il tavolo è occupato.",
            "pt": "A mesa está ocupada.", "ru": "Стол занят.", "pl": "Stół jest zajęty.",
            "tr": "Masa dolu.", "vi": "Bàn đã bị chiếm.", "th": "โต๊ะไม่ว่าง",
            "id": "Meja terisi.", "ar": "الطاولة مشغولة."
        }
    ),
    (
        "", "Bring an unfinished body.", "", "",
        {
            "zh-hans": "请带来未完成的躯体。", "zh-hant": "請帶來未完成的軀體。", "zh-cn": "请带来未完成的躯体。", "zh-tw": "請帶來未完成的軀體。",
            "ja": "未完成の体を持ってきてください。", "ko": "미완성 신체를 가져오세요.", "es": "Trae un cuerpo incompleto.",
            "fr": "Apportez un corps inachevé.", "de": "Bringe einen unfertigen Körper.", "it": "Porta un corpo incompleto.",
            "pt": "Traga um corpo incompleto.", "ru": "Принесите незавершенное тело.", "pl": "Przynieś niedokończone ciało.",
            "tr": "Tamamlanmamış bir gövde getir.", "vi": "Hãy mang thân thể chưa hoàn thành đến.", "th": "โปรดนำร่างที่ยังไม่เสร็จมา",
            "id": "Bawa tubuh yang belum selesai.", "ar": "احضر جسدا غير مكتمل."
        }
    ),
    (
        "", "Bring a stunned body or fill the pool.", "", "",
        {
            "zh-hans": "请带来已击晕的躯体或补充存放池。", "zh-hant": "請帶來已擊暈的軀體或補充存放池。", "zh-cn": "请带来已击晕的躯体或补充存放池。", "zh-tw": "請帶來已擊暈的軀體或補充存放池。",
            "ja": "気絶した体を持ってくるかプールを補充してください。", "ko": "기절한 신체를 가져오거나 보관소를 채우세요.",
            "es": "Trae un cuerpo aturdido o llena el pozo.", "fr": "Apportez un corps assommé ou remplissez le bassin.",
            "de": "Bringe einen betäubten Körper oder fülle das Becken.", "it": "Porta un corpo stordito o riempi la vasca.",
            "pt": "Traga um corpo atordoado ou encha o poço.", "ru": "Принесите оглушенное тело или наполните пул.",
            "pl": "Przynieś ogłuszone ciało lub napełnij zbiornik.", "tr": "Baygın bir gövde getir veya havuzu doldur.",
            "vi": "Hãy mang thân thể đã choáng đến hoặc nạp đầy hồ.", "th": "นำร่างที่สตันมาหรือเติมบ่อให้เต็ม",
            "id": "Bawa tubuh pingsan atau isi kolam.", "ar": "احضر جسدا مصعوقا أو املأ الحوض."
        }
    ),
    (
        "", "The altar is occupied.", "", "",
        {
            "zh-hans": "祭坛已被占用。", "zh-hant": "祭壇已被佔用。", "zh-cn": "祭坛已被占用。", "zh-tw": "祭壇已被佔用。",
            "ja": "祭壇は使用中です。", "ko": "제단이 차 있습니다.", "es": "El altar está ocupado.",
            "fr": "L'autel est occupé.", "de": "Der Altar ist belegt.", "it": "L'altare è occupato.",
            "pt": "O altar está ocupado.", "ru": "Алтарь занят.", "pl": "Ołtarz jest zajęty.",
            "tr": "Sunak dolu.", "vi": "Bàn thờ đã bị chiếm.", "th": "แท่นบูชาไม่ว่าง",
            "id": "Altar terisi.", "ar": "المذبح مشغول."
        }
    ),
    (
        "", "The altar needs a completed rune body.", "", "",
        {
            "zh-hans": "祭坛需要已完成画符的躯体。", "zh-hant": "祭壇需要已完成畫符的軀體。", "zh-cn": "祭坛需要已完成画符的躯体。", "zh-tw": "祭壇需要已完成畫符的軀體。",
            "ja": "祭壇には完成したルーンの体が必要です。", "ko": "제단에는 완성된 룬 신체가 필요합니다.", "es": "El altar necesita un cuerpo rúnico completado.",
            "fr": "L'autel a besoin d'un corps runique terminé.", "de": "Der Altar braucht einen fertigen Runenkörper.", "it": "L'altare richiede un corpo runico completato.",
            "pt": "O altar precisa de um corpo rúnico concluído.", "ru": "Для алтаря требуется готовое руническое тело.", "pl": "Ołtarz wymaga dokończonego ciała runicznego.",
            "tr": "Sunağa tamamlanmış bir rünlü gövde lazım.", "vi": "Bàn thờ cần thân thể phù văn hoàn chỉnh.", "th": "แท่นบูชาต้องการร่างรูนที่เสร็จสมบูรณ์",
            "id": "Altar membutuhkan tubuh rune yang selesai.", "ar": "يحتاج المذبح إلى جسد رون مكتمل."
        }
    ),
    (
        "", "Your hands are full.", "", "",
        {
            "zh-hans": "你的双手已满。", "zh-hant": "你的雙手已滿。", "zh-cn": "你的双手已满。", "zh-tw": "你的雙手已滿。",
            "ja": "手が塞がっています。", "ko": "손이 가득 찼습니다.", "es": "Tus manos están llenas.",
            "fr": "Vos mains sont pleines.", "de": "Deine Hände sind voll.", "it": "Le tue mani sono occupate.",
            "pt": "Suas mãos estão cheias.", "ru": "Ваши руки заняты.", "pl": "Masz pełne ręce.",
            "tr": "Ellerin dolu.", "vi": "Hai tay của bạn đã đầy.", "th": "มือของคุณเต็มแล้ว",
            "id": "Tanganmu penuh.", "ar": "يديك ممتلئتان."
        }
    ),
    (
        "", "No potions are ready.", "", "",
        {
            "zh-hans": "尚无药水准备就绪。", "zh-hant": "尚無藥水準備就緒。", "zh-cn": "尚无药水准备就绪。", "zh-tw": "尚無藥水準備就緒。",
            "ja": "準備のできたポーションはありません。", "ko": "준비된 포션이 없습니다.", "es": "No hay pociones listas.",
            "fr": "Aucune potion n'est prête.", "de": "Keine Tränke bereit.", "it": "Nessuna pozione è pronta.",
            "pt": "Nenhuma poção está pronta.", "ru": "Нет готовых зелий.", "pl": "Brak gotowych mikstur.",
            "tr": "Hazırda iksir yok.", "vi": "Chưa có thuốc sẵn sàng.", "th": "ยังไม่มียาที่พร้อม",
            "id": "Belum ada ramuan yang siap.", "ar": "لا توجد جرعات جاهزة."
        }
    ),
    (
        "", "Bring a potion to the summoning sigil.", "", "",
        {
            "zh-hans": "请将药水带往召唤法阵。", "zh-hant": "請將藥水帶往召喚法陣。", "zh-cn": "请将药水带往召唤法阵。", "zh-tw": "請將藥水帶往召喚法陣。",
            "ja": "ポーションを召喚陣へ持ってきてください。", "ko": "포션을 소환진으로 가져오세요.", "es": "Lleva una poción al círculo de invocación.",
            "fr": "Apportez une potion au cercle d'invocation.", "de": "Bringe einen Trank zum Beschwörungssiegel.", "it": "Porta una pozione al sigillo di evocazione.",
            "pt": "Traga uma poção para o símbolo de invocação.", "ru": "Отнесите зелье к сигилу призыва.", "pl": "Zanieś miksturę do symbolu przywołania.",
            "tr": "Çağırma mührüne bir iksir getir.", "vi": "Hãy mang thuốc đến vòng phù hiệu triệu hồi.", "th": "นำยาไปที่สัญลักษณ์อัญเชิญ",
            "id": "Bawa ramuan ke segel pemanggilan.", "ar": "احضر جرعة إلى ختم الاستدعاء."
        }
    ),
    (
        "", "Coin limit reached.", "", "",
        {
            "zh-hans": "金币已达上限。", "zh-hant": "金幣已達上限。", "zh-cn": "金币已达上限。", "zh-tw": "金幣已達上限。",
            "ja": "コインの上限に達しました。", "ko": "코인 한도에 도달했습니다.", "es": "Límite de monedas alcanzado.",
            "fr": "Limite de pièces atteinte.", "de": "Münzlimit erreicht.", "it": "Limite di monete raggiunto.",
            "pt": "Limite de moedas atingido.", "ru": "Достигнут лимит монет.", "pl": "Osiągnięto limit monet.",
            "tr": "Jeton sınırına ulaşıldı.", "vi": "Đã đạt giới hạn xu.", "th": "ถึงขีดจำกัดเหรียญแล้ว",
            "id": "Batas koin tercapai.", "ar": "تم الوصول إلى حد العملات."
        }
    ),
    (
        "", "Rune complete. The body flies to the altar.", "", "",
        {
            "zh-hans": "符文绘制完成，躯体飞向祭坛。", "zh-hant": "符文繪製完成，軀體飛向祭壇。", "zh-cn": "符文绘制完成，躯体飞向祭坛。", "zh-tw": "符文繪製完成，軀體飛向祭壇。",
            "ja": "ルーン完了。体が祭壇へ飛びます。", "ko": "룬 완성. 신체가 제단으로 날아갑니다.", "es": "Runa completada. El cuerpo vuela hacia el altar.",
            "fr": "Rune terminée. Le corps vole vers l'autel.", "de": "Rune vollständig. Der Körper fliegt zum Altar.", "it": "Runa completata. Il corpo vola verso l'altare.",
            "pt": "Runa concluída. O corpo voa para o altar.", "ru": "Руна завершена. Тело летит к алтарю.", "pl": "Runa ukończona. Ciało leci do ołtarza.",
            "tr": "Rün tamamlandı. Gövde sunağa uçuyor.", "vi": "Phù văn hoàn tất. Thân thể bay về phía bàn thờ.", "th": "รูนเสร็จสมบูรณ์ ร่างกำลังลอยไปยังแท่นบูชา",
            "id": "Rune selesai. Tubuh terbang menuju altar.", "ar": "اكتمل الرون. يطير الجسد إلى المذبح."
        }
    ),
    (
        "", "Station changed. Try interacting again.", "", "",
        {
            "zh-hans": "工位状态已改变，请重试交互。", "zh-hant": "工位狀態已改變，請重試交互。", "zh-cn": "工位状态已改变，请重试交互。", "zh-tw": "工位狀態已改變，請重試交互。",
            "ja": "ステーションが変更されました。もう一度操作してください。", "ko": "작업대 상태가 변경되었습니다. 다시 상호작용하세요.",
            "es": "La estación cambió. Intenta interactuar de nuevo.", "fr": "La station a changé. Réessayez d'interagir.",
            "de": "Station geändert. Versuche erneut zu interagieren.", "it": "La stazione è cambiata. Prova a interagire di nuovo.",
            "pt": "A estação mudou. Tente interagir novamente.", "ru": "Станция изменилась. Попробуйте взаимодействовать снова.",
            "pl": "Stacja się zmieniła. Spróbuj wejść w interakcję ponownie.", "tr": "İstasyon değişti. Tekrar etkileşime geçmeyi dene.",
            "vi": "Khu vực làm việc đã thay đổi. Hãy thử tương tác lại.", "th": "สถานีเปลี่ยนไป ลองโต้ตอบใหม่อีกครั้ง",
            "id": "Stasiun berubah. Coba berinteraksi lagi.", "ar": "تغيرت المحطة. حاول التفاعل مرة أخرى."
        }
    ),
    (
        "", "Move closer with a clear path to the station.", "", "",
        {
            "zh-hans": "距离工位过远或被遮挡，请靠近重试。", "zh-hant": "距離工位過遠或被遮擋，請靠近重試。", "zh-cn": "距离工位过远或被遮挡，请靠近重试。", "zh-tw": "距離工位過遠或被遮擋，請靠近重試。",
            "ja": "ステーションに近づいて遮るもののない位置からお試しください。", "ko": "작업대에 더 가까이 이동하고 경로를 확보하세요.",
            "es": "Acércate con un camino despejado a la estación.", "fr": "Rapprochez-vous avec un chemin dégagé vers la station.",
            "de": "Gehe näher heran mit freiem Weg zur Station.", "it": "Avvicinati con un percorso libero verso la stazione.",
            "pt": "Aproxime-se com um caminho livre para a estação.", "ru": "Подойдите ближе, освободив путь к станции.",
            "pl": "Podejdź bliżej z wolną drogą do stacji.", "tr": "İstasyona açık bir yolla yaklaş.",
            "vi": "Tiến lại gần hơn với đường đi thông thoáng đến khu vực.", "th": "ขยับเข้าไปใกล้พร้อมเปิดทางโล่งไปยังสถานี",
            "id": "Mendekatlah dengan jalur yang jelas ke stasiun.", "ar": "اقترب بمسار واضح إلى المحطة."
        }
    ),
    (
        "", "Item changed or was taken. Choose it again.", "", "",
        {
            "zh-hans": "物品状态改变或已被取走，请重新选择。", "zh-hant": "物品狀態改變或已被取走，請重新選擇。", "zh-cn": "物品状态改变或已被取走，请重新选择。", "zh-tw": "物品狀態改變或已被取走，請重新選擇。",
            "ja": "アイテムの状態が変化したか回収されました。再度選んでください。", "ko": "아이템이 변경되었거나 이동되었습니다. 다시 선택하세요.",
            "es": "El objeto cambió o fue tomado. Elígelo de nuevo.", "fr": "L'objet a changé ou a été pris. Choisissez-le à nouveau.",
            "de": "Gegenstand geändert oder genommen. Wähle ihn erneut.", "it": "L'oggetto è cambiato o è stato preso. Selezionalo di nuovo.",
            "pt": "O item mudou ou foi pego. Escolha-o novamente.", "ru": "Предмет изменился или был взят. Выберите снова.",
            "pl": "Przedmiot zmienił się lub został zabrany. Wybierz go ponownie.", "tr": "Eşya değişti veya alındı. Yeniden seç.",
            "vi": "Vật phẩm đã thay đổi hoặc đã bị lấy mất. Hãy chọn lại.", "th": "ไอเทมเปลี่ยนไปหรือถูกหยิบไปแล้ว เลือกใหม่อีกครั้ง",
            "id": "Barang berubah atau telah diambil. Pilih lagi.", "ar": "تغير العنصر أو تم أخذه. اختره مرة أخرى."
        }
    ),
    (
        "", "Move closer with a clear path to the item.", "", "",
        {
            "zh-hans": "距离物品过远或被遮挡，请靠近重试。", "zh-hant": "距離物品過遠或被遮擋，請靠近重試。", "zh-cn": "距离物品过远或被遮挡，请靠近重试。", "zh-tw": "距離物品過遠或被遮擋，請靠近重試。",
            "ja": "アイテムに近づいて遮るもののない位置からお試しください。", "ko": "아이템에 더 가까이 이동하고 경로를 확보하세요.",
            "es": "Acércate con un camino despejado al objeto.", "fr": "Rapprochez-vous avec un chemin dégagé vers l'objet.",
            "de": "Gehe näher heran mit freiem Weg zum Gegenstand.", "it": "Avvicinati con un percorso libero verso l'oggetto.",
            "pt": "Aproxime-se com um caminho livre para o item.", "ru": "Подойдите ближе, освободив путь к предмету.",
            "pl": "Podejdź bliżej z wolną drogą do przedmiotu.", "tr": "Eşyaya açık bir yolla yaklaş.",
            "vi": "Tiến lại gần hơn với đường đi thông thoáng đến vật phẩm.", "th": "ขยับเข้าไปใกล้พร้อมเปิดทางโล่งไปยังไอเทม",
            "id": "Mendekatlah dengan jalur yang jelas ke barang.", "ar": "اقترب بمسار واضح إلى العنصر."
        }
    ),
    (
        "", "This item is occupied or cannot be carried yet.", "", "",
        {
            "zh-hans": "物品已被占用或暂不可搬运。", "zh-hant": "物品已被佔用或暫不可搬運。", "zh-cn": "物品已被占用或暂不可搬运。", "zh-tw": "物品已被佔用或暫不可搬運。",
            "ja": "このアイテムは使用中またはまだ運搬できません。", "ko": "이 아이템은 사용 중이거나 아직 운반할 수 없습니다.",
            "es": "Este objeto está ocupado o aún no se puede llevar.", "fr": "Cet objet est occupé ou ne peut pas encore être porté.",
            "de": "Dieser Gegenstand ist besetzt oder kann noch nicht getragen werden.", "it": "Questo oggetto è occupato o non può essere ancora trasportato.",
            "pt": "Este item está ocupado ou ainda não pode ser carregado.", "ru": "Этот предмет занят или его пока нельзя нести.",
            "pl": "Ten przedmiot jest zajęty lub nie można go jeszcze przenieść.", "tr": "Bu eşya kullanımda veya henüz taşınamaz.",
            "vi": "Vật phẩm này đang bận hoặc chưa thể mang đi.", "th": "ไอเทมนี้ถูกใช้งานอยู่หรือไม่สามารถถือได้ในขณะนี้",
            "id": "Barang ini terpakai atau belum bisa dibawa.", "ar": "هذا العنصر مشغول أو لا يمكن حمله بعد."
        }
    ),
    (
        "", "Paint batch out of sequence.", "", "",
        {
            "zh-hans": "笔迹批次序号不连续。", "zh-hant": "筆跡批次序號不連續。", "zh-cn": "笔迹批次序号不连续。", "zh-tw": "筆跡批次序號不連續。",
            "ja": "ペイントのバッチ順序が正しくありません。", "ko": "페인트 배치 순서가 맞지 않습니다.", "es": "Lote de pintura fuera de secuencia.",
            "fr": "Lot de peinture hors séquence.", "de": "Malstapel außerhalb der Reihenfolge.", "it": "Lotto di pittura fuori sequenza.",
            "pt": "Lote de pintura fora de sequência.", "ru": "Пакет рисования нарушил последовательность.", "pl": "Partia malowania poza kolejnością.",
            "tr": "Boya grubu sıra dışı.", "vi": "Đợt vẽ không theo thứ tự.", "th": "ชุดระบายสีผิดลำดับ",
            "id": "Urutan cat tidak sesuai.", "ar": "دفعة الطلاء خارج التسلسل."
        }
    ),
    (
        "", "Paint upload rate exceeded.", "", "",
        {
            "zh-hans": "笔迹上传频率超限。", "zh-hant": "筆跡上傳頻率超限。", "zh-cn": "笔迹上传频率超限。", "zh-tw": "筆跡上傳頻率超限。",
            "ja": "ペイントのアップロード速度が上限を超過しました。", "ko": "페인트 업로드 속도가 초과되었습니다.", "es": "Tasa de subida de pintura superada.",
            "fr": "Fréquence d'envoi de peinture dépassée.", "de": "Mal-Upload-Rate überschritten.", "it": "Velocità di caricamento pittura superata.",
            "pt": "Taxa de envio de pintura excedida.", "ru": "Превышена частота отправки рисования.", "pl": "Przekroczono limit wysyłania malowania.",
            "tr": "Boya yükleme hızı aşıldı.", "vi": "Tần suất tải lên nét vẽ vượt quá giới hạn.", "th": "อัตราการอัปโหลดระบายสีเกินขีดจำกัด",
            "id": "Batas unggah cat terlampaui.", "ar": "تجاوز معدل تحميل الطلاء الحد."
        }
    ),
    (
        "", "Invalid paint body part.", "", "",
        {
            "zh-hans": "无效的绘制身体部位。", "zh-hant": "無效的繪製身體部位。", "zh-cn": "无效的绘制身体部位。", "zh-tw": "無效的繪製身體部位。",
            "ja": "無効な描画部位です。", "ko": "잘못된 페인트 신체 부위입니다.", "es": "Parte del cuerpo de pintura no válida.",
            "fr": "Partie du corps à peindre non valide.", "de": "Ungültiger Körperteil zum Malen.", "it": "Parte del corpo non valida per la pittura.",
            "pt": "Parte do corpo inválida para pintura.", "ru": "Неверная часть тела для рисования.", "pl": "Nieprawidłowa część ciała do malowania.",
            "tr": "Geçersiz boyama gövde parçası.", "vi": "Bộ phận thân thể vẽ không hợp lệ.", "th": "ส่วนของร่างที่ไม่ถูกต้องสำหรับการระบายสี",
            "id": "Bagian tubuh cat tidak valid.", "ar": "جزء الجسد المراد طلاؤه غير صالح."
        }
    ),
    (
        "", "Paint surface version mismatch.", "", "",
        {
            "zh-hans": "绘制表面版本不匹配。", "zh-hant": "繪製表面版本不匹配。", "zh-cn": "绘制表面版本不匹配。", "zh-tw": "繪製表面版本不匹配。",
            "ja": "描画サーフェスのバージョンが一致しません。", "ko": "페인트 표면 버전이 일치하지 않습니다.", "es": "Versión de superficie de pintura incompatible.",
            "fr": "Version de surface de peinture incompatible.", "de": "Version der Maloberfläche stimmt nicht überein.", "it": "Versione superficie di pittura non corrispondente.",
            "pt": "Versão da superfície de pintura incompatível.", "ru": "Несоответствие версии поверхности рисования.", "pl": "Niezgodność wersji powierzchni malowania.",
            "tr": "Boya yüzey sürümü uyuşmazlığı.", "vi": "Phiên bản bề mặt vẽ không khớp.", "th": "เวอร์ชันพื้นผิวระบายสีไม่ตรงกัน",
            "id": "Versi permukaan cat tidak cocok.", "ar": "عدم تطابق إصدار سطح الطلاء."
        }
    ),
    (
        "", "Paint upload rejected.", "", "",
        {
            "zh-hans": "笔迹上传被拒绝。", "zh-hant": "筆跡上傳被拒絕。", "zh-cn": "笔迹上传被拒绝。", "zh-tw": "筆跡上傳被拒絕。",
            "ja": "ペイントのアップロードが拒否されました。", "ko": "페인트 업로드가 거부되었습니다.", "es": "Subida de pintura rechazada.",
            "fr": "Envoi de peinture rejeté.", "de": "Mal-Upload abgelehnt.", "it": "Caricamento pittura rifiutato.",
            "pt": "Envio de pintura rejeitado.", "ru": "Загрузка рисования отклонена.", "pl": "Wysyłanie malowania odrzucone.",
            "tr": "Boya yüklemesi reddedildi.", "vi": "Tải lên nét vẽ bị từ chối.", "th": "การอัปโหลดระบายสีถูกปฏิเสธ",
            "id": "Unggahan cat ditolak.", "ar": "تم رفض تحميل الطلاء."
        }
    ),
    (
        "", "Invalid visual segment.", "", "",
        {
            "zh-hans": "无效的可视笔段数据。", "zh-hant": "無效的可視筆段數據。", "zh-cn": "无效的可视笔段数据。", "zh-tw": "無效的可視筆段數據。",
            "ja": "無効な視覚セグメントです。", "ko": "잘못된 시각 세그먼트입니다.", "es": "Segmento visual no válido.",
            "fr": "Segment visuel non valide.", "de": "Ungültiges visuelles Segment.", "it": "Segmento visivo non valido.",
            "pt": "Segmento visual inválido.", "ru": "Неверный визуальный сегмент.", "pl": "Nieprawidłowy segment wizualny.",
            "tr": "Geçersiz görsel bölüm.", "vi": "Phân đoạn hình ảnh không hợp lệ.", "th": "ส่วนของภาพไม่ถูกต้อง",
            "id": "Segmen visual tidak valid.", "ar": "شريحة بصرية غير صالحة."
        }
    ),
    (
        "", "Duplicate visual segment in batch.", "", "",
        {
            "zh-hans": "批次包含重复笔段。", "zh-hant": "批次包含重複筆段。", "zh-cn": "批次包含重复笔段。", "zh-tw": "批次包含重複筆段。",
            "ja": "バッチ内に重複した視覚セグメントがあります。", "ko": "배치에 중복된 시각 세그먼트가 있습니다.", "es": "Segmento visual duplicado en el lote.",
            "fr": "Segment visuel en double dans le lot.", "de": "Doppeltes visuelles Segment im Stapel.", "it": "Segmento visivo duplicato nel lotto.",
            "pt": "Segmento visual duplicado no lote.", "ru": "Повторяющийся визуальный сегмент в пакете.", "pl": "Zduplikowany segment wizualny w partii.",
            "tr": "Grupta yinelenen görsel bölüm.", "vi": "Phân đoạn hình ảnh bị trùng trong đợt.", "th": "มีส่วนของภาพซ้ำในชุด",
            "id": "Segmen visual duplikat dalam tumpukan.", "ar": "شريحة بصرية مكررة في الدفعة."
        }
    ),
    (
        "", "Segment origin changed.", "", "",
        {
            "zh-hans": "笔段起点改变。", "zh-hant": "筆段起點改變。", "zh-cn": "笔段起点改变。", "zh-tw": "筆段起點改變。",
            "ja": "セグメントの原点が変更されました。", "ko": "세그먼트 원점이 변경되었습니다.", "es": "El origen del segmento cambió.",
            "fr": "L'origine du segment a changé.", "de": "Segmentursprung geändert.", "it": "L'origine del segmento è cambiata.",
            "pt": "A origem do segmento mudou.", "ru": "Начало сегмента изменилось.", "pl": "Początek segmentu zmienił się.",
            "tr": "Bölüm kaynağı değişti.", "vi": "Điểm gốc phân đoạn đã thay đổi.", "th": "จุดเริ่มต้นของส่วนเปลี่ยนไป",
            "id": "Titik asal segmen berubah.", "ar": "تغير أصل الشريحة."
        }
    ),
    (
        "", "Paint segment budget reached.", "", "",
        {
            "zh-hans": "笔段预算达到上限。", "zh-hant": "筆段預算達到上限。", "zh-cn": "笔段预算达到上限。", "zh-tw": "筆段預算達到上限。",
            "ja": "描画セグメントの予算上限に達しました。", "ko": "페인트 세그먼트 예산에 도달했습니다.", "es": "Límite de segmentos de pintura alcanzado.",
            "fr": "Budget de segments de peinture atteint.", "de": "Budget für Malsegmente erreicht.", "it": "Budget segmenti di pittura raggiunto.",
            "pt": "Orçamento de segmentos de pintura atingido.", "ru": "Достигнут лимит сегментов рисования.", "pl": "Osiągnięto limit segmentów malowania.",
            "tr": "Boya bölümü sınırına ulaşıldı.", "vi": "Đã đạt giới hạn phân đoạn vẽ.", "th": "ถึงงบประมาณส่วนของการระบายสีแล้ว",
            "id": "Batas segmen cat tercapai.", "ar": "تم الوصول إلى الحد المسموح به لشرائح الطلاء."
        }
    ),
    (
        "", "Paint sync failed. Please reconnect.", "", "",
        {
            "zh-hans": "笔迹同步失败，请重新连接。", "zh-hant": "筆跡同步失敗，請重新連接。", "zh-cn": "笔迹同步失败，请重新连接。", "zh-tw": "筆跡同步失敗，請重新連接。",
            "ja": "ペイント同期に失敗しました。再接続してください。", "ko": "페인트 동기화 실패. 다시 연결하세요.", "es": "Error de sincronización de pintura. Reconéctate.",
            "fr": "Échec de synchronisation de peinture. Veuillez vous reconnecter.", "de": "Mal-Synchronisation fehlgeschlagen. Bitte neu verbinden.", "it": "Sincronizzazione pittura non riuscita. Riconnettiti.",
            "pt": "Falha na sincronização da pintura. Reconecte-se.", "ru": "Ошибка синхронизации рисования. Переподключитесь.", "pl": "Błąd synchronizacji malowania. Połącz się ponownie.",
            "tr": "Boya senkronizasyonu başarısız. Lütfen tekrar bağlan.", "vi": "Đồng bộ nét vẽ thất bại. Vui lòng kết nối lại.", "th": "การซิงค์ระบายสีล้มเหลว โปรดเชื่อมต่อใหม่",
            "id": "Sinkronisasi cat gagal. Silakan sambungkan ulang.", "ar": "فشلت مزامنة الطلاء. يرجى إعادة الاتصال."
        }
    ),
    (
        "", "PAINT SURFACE UNAVAILABLE. PLEASE TRY AGAIN.", "", "",
        {
            "zh-hans": "绘制表面不可用，请重试。", "zh-hant": "繪製表面不可用，請重試。", "zh-cn": "绘制表面不可用，请重试。", "zh-tw": "繪製表面不可用，請重試。",
            "ja": "描画サーフェスを利用できません。もう一度お試しください。", "ko": "페인트 표면을 사용할 수 없습니다. 다시 시도하세요.",
            "es": "SUPERFICIE DE PINTURA NO DISPONIBLE. REINTENTA.", "fr": "SURFACE DE PEINTURE INDISPONIBLE. VEUILLEZ RÉESSAYER.",
            "de": "MALOBERFLÄCHE NICHT VERFÜGBAR. BITTE ERNEUT VERSUCHEN.", "it": "SUPERFICIE DI PITTURA NON DISPONIBILE. RIPROVA.",
            "pt": "SUPERFÍCIE DE PINTURA INDISPONÍVEL. TENTE NOVAMENTE.", "ru": "ПОВЕРХНОСТЬ ДЛЯ РИСОВАНИЯ НЕДОСТУПНА. ПОПРОБУЙТЕ СНОВА.",
            "pl": "POWIERZCHNIA DO MALOWANIA NIEDOSTĘPNA. SPRÓBUJ PONOWNIE.", "tr": "BOYAMA YÜZEYİ KULLANILAMIYOR. LÜTFEN TEKRAR DENE.",
            "vi": "BỀ MẶT VẼ KHÔNG KHẢ DỤNG. VUI LÒNG THỬ LẠI.", "th": "พื้นผิวการระบายสีไม่พร้อมใช้งาน โปรดลองอีกครั้ง",
            "id": "PERMUKAAN CAT TIDAK TERSEDIA. SILAKAN COBA LAGI.", "ar": "سطح الطلاء غير متاح. يرجى المحاولة مرة أخرى."
        }
    ),
    (
        "", "PAINT SEGMENT LIMIT REACHED", "", "",
        {
            "zh-hans": "已达到画笔笔段上限。", "zh-hant": "已達到畫筆筆段上限。", "zh-cn": "已达到画笔笔段上限。", "zh-tw": "已達到畫筆筆段上限。",
            "ja": "描画セグメント数の上限に達しました。", "ko": "페인트 세그먼트 한도에 도달했습니다.", "es": "LÍMITE DE SEGMENTOS DE PINTURA ALCANZADO",
            "fr": "LIMITE DE SEGMENTS DE PEINTURE ATTEINTE", "de": "MALSEGMENT-LIMIT ERREICHT", "it": "LIMITE SEGMENTI DI PITTURA RAGGIUNTO",
            "pt": "LIMITE DE SEGMENTOS DE PINTURA ALCANÇADO", "ru": "ДОСТИГНУТ ЛИМИТ СЕГМЕНТОВ РИСОВАНИЯ", "pl": "OSIĄGNIĘTO LIMIT SEGMENTÓW MALOWANIA",
            "tr": "BOYA BÖLÜMÜ SINIRINA ULAŞILDI", "vi": "ĐÃ ĐẠT GIỚI HẠN PHÂN ĐOẠN VẼ", "th": "ถึงขีดจำกัดส่วนของการระบายสีแล้ว",
            "id": "BATAS SEGMEN CAT TERCAPAI", "ar": "تم الوصول إلى الحد الأقصى لشرائح الطلاء"
        }
    ),
    (
        "", "Unable to complete this action. Please try again.", "", "",
        {
            "zh-hans": "无法完成此操作，请重试。", "zh-hant": "無法完成此操作，請重試。", "zh-cn": "无法完成此操作，请重试。", "zh-tw": "無法完成此操作，請重試。",
            "ja": "このアクションを完了できませんでした。もう一度お試しください。", "ko": "이 작업을 완료할 수 없습니다. 다시 시도하세요.",
            "es": "No se pudo completar esta acción. Intenta de nuevo.", "fr": "Impossible de terminer cette action. Veuillez réessayer.",
            "de": "Aktion konnte nicht abgeschlossen werden. Bitte erneut versuchen.", "it": "Impossibile completare questa azione. Riprova.",
            "pt": "Não foi possível concluir esta ação. Tente novamente.", "ru": "Не удалось завершить действие. Попробуйте снова.",
            "pl": "Nie udało się ukończyć tej czynności. Spróbuj ponownie.", "tr": "Bu işlem tamamlanamadı. Lütfen tekrar dene.",
            "vi": "Không thể hoàn thành thao tác này. Vui lòng thử lại.", "th": "ไม่สามารถดำเนินการนี้ให้เสร็จสิ้นได้ โปรดลองอีกครั้ง",
            "id": "Tidak dapat menyelesaikan tindakan ini. Silakan coba lagi.", "ar": "تعذر إكمال هذا الإجراء. يرجى المحاولة مرة أخرى."
        }
    ),

    # --- 7. UI Static & Tool Names (11 items) ---
    (
        "", "SOUL WORKSHOP", "", "",
        {
            "zh-hans": "灵魂工坊", "zh-hant": "靈魂工坊", "zh-cn": "灵魂工坊", "zh-tw": "靈魂工坊",
            "ja": "魂の工房", "ko": "영혼 공방", "es": "TALLER DE ALMAS", "fr": "ATELIER DES ÂMES",
            "de": "SEELENWERKSTATT", "it": "LABORATORIO DELLE ANIME", "pt": "OFICINA DE ALMAS", "ru": "МАСТЕРСКАЯ ДУШ",
            "pl": "WARSZTAT DUSZ", "tr": "RUH ATÖLYESİ", "vi": "XƯỞNG LINH HỒN", "th": "โรงปฏิบัติการวิญญาณ",
            "id": "BENGKEL JIWA", "ar": "ورشة الأرواح"
        }
    ),
    (
        "", "DRAW THE RUNE", "", "",
        {
            "zh-hans": "绘制符文", "zh-hant": "繪製符文", "zh-cn": "绘制符文", "zh-tw": "繪製符文",
            "ja": "ルーンを描く", "ko": "룬 그리기", "es": "DIBUJA LA RUNA", "fr": "DESSINEZ LA RUNE",
            "de": "ZEICHNE DIE RUNE", "it": "DISEGNA LA RUNA", "pt": "DESENHE A RUNA", "ru": "НАРИСУЙТЕ РУНУ",
            "pl": "NARYSUJ RUNĘ", "tr": "RÜNÜ ÇİZ", "vi": "VẼ PHÙ VĂN", "th": "วาดรูน",
            "id": "GAMBAR RUNE", "ar": "ارسم الرون"
        }
    ),
    (
        "", "ATTACK", "", "",
        {
            "zh-hans": "攻击", "zh-hant": "攻擊", "zh-cn": "攻击", "zh-tw": "攻擊",
            "ja": "攻撃", "ko": "공격", "es": "ATACAR", "fr": "ATTAQUER",
            "de": "ANGREIFEN", "it": "ATTACCA", "pt": "ATACAR", "ru": "АТАКОВАТЬ",
            "pl": "ATAKUJ", "tr": "SALDIR", "vi": "TẤN CÔNG", "th": "โจมตี",
            "id": "SERANG", "ar": "هجوم"
        }
    ),
    (
        "", "HIT", "", "",
        {
            "zh-hans": "击打", "zh-hant": "擊打", "zh-cn": "击打", "zh-tw": "擊打",
            "ja": "攻撃", "ko": "타격", "es": "GOLPE", "fr": "FRAPPER",
            "de": "SCHLAGEN", "it": "COLPISCI", "pt": "GOLPEAR", "ru": "УДАР",
            "pl": "UDERZ", "tr": "VUR", "vi": "ĐÁNH", "th": "ตี",
            "id": "PUKUL", "ar": "ضرب"
        }
    ),
    (
        "", "RESET VIEW", "", "",
        {
            "zh-hans": "重置视角", "zh-hant": "重置視角", "zh-cn": "重置视角", "zh-tw": "重置視角",
            "ja": "視点リセット", "ko": "시점 초기화", "es": "RESTABLECER VISTA", "fr": "RÉINITIALISER LA VUE",
            "de": "ANSICHT ZURÜCKSETZEN", "it": "RIPRISTINA VISTA", "pt": "REDEFINIR VISÃO", "ru": "СБРОСИТЬ ВИД",
            "pl": "ZRESETUJ WIDOK", "tr": "GÖRÜNÜMÜ SIFIRLA", "vi": "ĐẶT LẠI GÓC NHÌN", "th": "รีเซ็ตมุมมอง",
            "id": "ATUR ULANG TAMPILAN", "ar": "إعادة ضبط المنظور"
        }
    ),
    (
        "", "RESET", "", "",
        {
            "zh-hans": "重置", "zh-hant": "重置", "zh-cn": "重置", "zh-tw": "重置",
            "ja": "リセット", "ko": "초기화", "es": "RESTABLECER", "fr": "RÉINITIALISER",
            "de": "ZURÜCKSETZEN", "it": "RIPRISTINA", "pt": "REDEFINIR", "ru": "СБРОС",
            "pl": "ZRESETUJ", "tr": "SIFIRLA", "vi": "ĐẶT LẠI", "th": "รีเซ็ต",
            "id": "ATUR ULANG", "ar": "إعادة ضبط"
        }
    ),
    (
        "", "EXIT", "", "",
        {
            "zh-hans": "退出", "zh-hant": "退出", "zh-cn": "退出", "zh-tw": "退出",
            "ja": "終了", "ko": "나가기", "es": "SALIR", "fr": "QUITTER",
            "de": "BEENDEN", "it": "ESCI", "pt": "SAIR", "ru": "ВЫЙТИ",
            "pl": "WYJDŹ", "tr": "ÇIKIŞ", "vi": "THOÁT", "th": "ออก",
            "id": "KELUAR", "ar": "خروج"
        }
    ),
    (
        "", "WOODEN STICK", "", "",
        {
            "zh-hans": "木棍", "zh-hant": "木棍", "zh-cn": "木棍", "zh-tw": "木棍",
            "ja": "木の棒", "ko": "나무 막대기", "es": "PALO DE MADERA", "fr": "BÂTON EN BOIS",
            "de": "HOLZSTOCK", "it": "BASTONE DI LEGNO", "pt": "BASTÃO DE MADEIRA", "ru": "ДЕРЕВЯННАЯ ПАЛКА",
            "pl": "DREWNIANY KIJ", "tr": "TAHTA SOPA", "vi": "GẬY GỖ", "th": "ไม้กระบอง",
            "id": "TONGKAT KAYU", "ar": "عصا خشبية"
        }
    ),
    (
        "", "MELEE", "", "",
        {
            "zh-hans": "近战", "zh-hant": "近戰", "zh-cn": "近战", "zh-tw": "近戰",
            "ja": "近接", "ko": "근접", "es": "CUERPO A CUERPO", "fr": "MÊLÉE",
            "de": "NAHKAMPF", "it": "MISCHIA", "pt": "CORPO A CORPO", "ru": "БЛИЖНИЙ БОЙ",
            "pl": "WALKA WRĘCZ", "tr": "YAKIN DÖVÜŞ", "vi": "CẬN CHIẾN", "th": "ระยะประชิด",
            "id": "JARAK DEKAT", "ar": "قتال قريب"
        }
    ),
    (
        "", "Club", "", "",
        {
            "zh-hans": "木棒", "zh-hant": "木棒", "zh-cn": "木棒", "zh-tw": "木棒",
            "ja": "棍棒", "ko": "몽둥이", "es": "Garrote", "fr": "Massue",
            "de": "Keule", "it": "Clava", "pt": "Clava", "ru": "Дубинка",
            "pl": "Pałka", "tr": "Sopa", "vi": "Gậy gỗ", "th": "ไม้กระบอง",
            "id": "Pentungan", "ar": "هراوة"
        }
    ),
    (
        "", "Brush", "", "",
        {
            "zh-hans": "画笔", "zh-hant": "畫筆", "zh-cn": "画笔", "zh-tw": "畫筆",
            "ja": "ブラシ", "ko": "붓", "es": "Pincel", "fr": "Pinceau",
            "de": "Pinsel", "it": "Pennello", "pt": "Pincel", "ru": "Кисть",
            "pl": "Pędzel", "tr": "Fırça", "vi": "Cọ vẽ", "th": "พู่กัน",
            "id": "Kuas", "ar": "فرشاة"
        }
    ),
    (
        "", "Tool", "", "",
        {
            "zh-hans": "工具", "zh-hant": "工具", "zh-cn": "工具", "zh-tw": "工具",
            "ja": "道具", "ko": "도구", "es": "Herramienta", "fr": "Outil",
            "de": "Werkzeug", "it": "Strumento", "pt": "Ferramenta", "ru": "Инструмент",
            "pl": "Narzędzie", "tr": "Alet", "vi": "Công cụ", "th": "เครื่องมือ",
            "id": "Alat", "ar": "أداة"
        }
    ),
    (
        "", "Function Description", "", "",
        {
            "zh-hans": "功能说明", "zh-hant": "功能說明", "zh-cn": "功能说明", "zh-tw": "功能說明",
            "ja": "機能説明", "ko": "기능 설명", "es": "Descripción de función", "fr": "Description de fonction",
            "de": "Funktionsbeschreibung", "it": "Descrizione della funzione", "pt": "Descrição da função", "ru": "Описание функции",
            "pl": "Opis funkcji", "tr": "İşlev Açıklaması", "vi": "Mô tả chức năng", "th": "คำอธิบายฟังก์ชัน",
            "id": "Deskripsi Fungsi", "ar": "وصف الوظيفة"
        }
    ),

    # --- 8. Station Plaques (3 items) ---
    (
        "", "SOUL ALTAR  /  10s", "", "",
        {
            "zh-hans": "灵魂祭坛  /  10秒", "zh-hant": "靈魂祭壇  /  10秒",
            "zh-cn": "灵魂祭坛  /  10秒", "zh-tw": "靈魂祭壇  /  10秒",
            "ja": "魂の祭壇  /  10秒", "ko": "영혼 제단  /  10초",
            "es": "ALTAR DE ALMAS  /  10s", "fr": "AUTEL DES ÂMES  /  10s",
            "de": "SEELENALTAR  /  10s", "it": "ALTARE DELLE ANIME  /  10s",
            "pt": "ALTAR DE ALMAS  /  10s", "ru": "АЛТАРЬ ДУШ  /  10с",
            "pl": "OŁTARZ DUSZ  /  10s", "tr": "RUH SUNAĞI  /  10sn",
            "vi": "BÀN THỜ LINH HỒN  /  10giây", "th": "แท่นบูชาวิญญาณ  /  10วินาที",
            "id": "ALTAR JIWA  /  10d", "ar": "مذبح الأرواح  /  10ث"
        }
    ),
    (
        "", "SOUL HOLDING POOL", "", "",
        {
            "zh-hans": "灵魂存放池", "zh-hant": "靈魂存放池",
            "zh-cn": "灵魂存放池", "zh-tw": "靈魂存放池",
            "ja": "魂の保管プール", "ko": "영혼 보관소",
            "es": "POZO DE ALMAS", "fr": "BASSIN DES ÂMES",
            "de": "SEELENBECKEN", "it": "VASCA DELLE ANIME",
            "pt": "POÇO DE ALMAS", "ru": "ПУЛ ДУШ",
            "pl": "ZBIORNIK DUSZ", "tr": "RUH HAVUZU",
            "vi": "HỒ LINH HỒN", "th": "บ่อเก็บวิญญาณ",
            "id": "KOLAM JIWA", "ar": "حوض الأرواح"
        }
    ),
    (
        "", "SOUL CRYSTALS", "", "",
        {
            "zh-hans": "灵魂药水架", "zh-hant": "靈魂藥水架",
            "zh-cn": "灵魂药水架", "zh-tw": "靈魂藥水架",
            "ja": "ソウルクリスタル", "ko": "영혼 수정",
            "es": "CRISTALES DE ALMA", "fr": "CRISTAUX D'ÂME",
            "de": "SEELENKRISTALLE", "it": "CRISTALLI DELL'ANIMA",
            "pt": "CRISTAIS DA ALMA", "ru": "КРИСТАЛЛЫ ДУШ",
            "pl": "KRYSZTAŁY DUSZ", "tr": "RUH KRİSTALLERİ",
            "vi": "TINH THỂ LINH HỒN", "th": "ผลึกวิญญาณ",
            "id": "KRISTAL JIWA", "ar": "بلورات الأرواح"
        }
    ),

    # --- 12. Permanent Shop & Lobby Display Stands (60) ---
    (
        "PermanentShop.PriceTag", "{1} R$", "", "",
        {
            "zh-hans": "{1} R$", "zh-hant": "{1} R$", "zh-cn": "{1} R$", "zh-tw": "{1} R$",
            "ja": "{1} R$", "ko": "{1} R$", "es": "{1} R$", "fr": "{1} R$",
            "de": "{1} R$", "it": "{1} R$", "pt": "{1} R$", "ru": "{1} R$",
            "pl": "{1} R$", "tr": "{1} R$", "vi": "{1} R$", "th": "{1} R$",
            "id": "{1} R$", "ar": "{1} R$"
        }
    ),
    (
        "PermanentShop.OrigPriceTag", "WAS {1} R$", "", "",
        {
            "zh-hans": "原价 {1} R$", "zh-hant": "原價 {1} R$", "zh-cn": "原价 {1} R$", "zh-tw": "原價 {1} R$",
            "ja": "通常 {1} R$", "ko": "정가 {1} R$", "es": "ANTES {1} R$", "fr": "AU LIEU DE {1} R$",
            "de": "STATT {1} R$", "it": "PRIMA {1} R$", "pt": "ERA {1} R$", "ru": "БЫЛО {1} R$",
            "pl": "BYŁO {1} R$", "tr": "ESKİ {1} R$", "vi": "GIÁ GỐC {1} R$", "th": "เดิม {1} R$",
            "id": "SEMULA {1} R$", "ar": "كان {1} R$"
        }
    ),
    (
        "PermanentShop.BuyAction", "BUY {1} R$", "", "",
        {
            "zh-hans": "购买 {1} R$", "zh-hant": "購買 {1} R$", "zh-cn": "购买 {1} R$", "zh-tw": "購買 {1} R$",
            "ja": "購入 {1} R$", "ko": "구매 {1} R$", "es": "COMPRAR {1} R$", "fr": "ACHETER {1} R$",
            "de": "KAUFEN {1} R$", "it": "ACQUISTA {1} R$", "pt": "COMPRAR {1} R$", "ru": "КУПИТЬ {1} R$",
            "pl": "KUP {1} R$", "tr": "SATIN AL {1} R$", "vi": "MUA {1} R$", "th": "ซื้อ {1} R$",
            "id": "BELI {1} R$", "ar": "شراء {1} R$"
        }
    ),
    (
        "PermanentShop.GiftAction", "GIFT {1} R$", "", "",
        {
            "zh-hans": "赠送 {1} R$", "zh-hant": "贈送 {1} R$", "zh-cn": "赠送 {1} R$", "zh-tw": "贈送 {1} R$",
            "ja": "贈る {1} R$", "ko": "선물 {1} R$", "es": "REGALAR {1} R$", "fr": "OFFRIR {1} R$",
            "de": "SCHENKEN {1} R$", "it": "REGALA {1} R$", "pt": "PRESENTEAR {1} R$", "ru": "ПОДАРИТЬ {1} R$",
            "pl": "PODARUJ {1} R$", "tr": "HEDİYE ET {1} R$", "vi": "TẶNG {1} R$", "th": "มอบของขวัญ {1} R$",
            "id": "HADIAHKAN {1} R$", "ar": "إهداء {1} R$"
        }
    ),
    (
        "PermanentShop.TalismanStock", "REVIVE TALISMAN STOCK: {1}", "", "",
        {
            "zh-hans": "替身护符库存：{1}", "zh-hant": "替身護符庫存：{1}", "zh-cn": "替身护符库存：{1}", "zh-tw": "替身護符庫存：{1}",
            "ja": "身代わり護符の在庫：{1}", "ko": "부활 부적 보유량: {1}", "es": "TALISMANES DE REVIVIR: {1}", "fr": "STOCK DE TALISMANS : {1}",
            "de": "BELEBUNGS-TALISMANE: {1}", "it": "TALISMANI RINASCITA: {1}", "pt": "TALISMÃS DE REVIVER: {1}", "ru": "ЗАПАС ТАЛИСМАНОВ: {1}",
            "pl": "TALIZMANY WSKRZESZENIA: {1}", "tr": "DİRİLİŞ TILSIMI STOĞU: {1}", "vi": "BÙA HỒI SINH HIỆN CÓ: {1}", "th": "เครื่องรางฟื้นคืนชีพคงเหลือ: {1}",
            "id": "STOK JIMAT BANGKIT: {1}", "ar": "مخزون تعويذة الإحياء: {1}"
        }
    ),
    (
        "PermanentShop.GiftReceived", "{1} GIFTED YOU {2}!", "", "",
        {
            "zh-hans": "{1} 赠送了你【{2}】！", "zh-hant": "{1} 贈送了你【{2}】！", "zh-cn": "{1} 赠送了你【{2}】！", "zh-tw": "{1} 贈送了你【{2}】！",
            "ja": "{1} から【{2}】が贈られました！", "ko": "{1}님이 {2}을(를) 선물했습니다!", "es": "¡{1} TE REGALÓ {2}!", "fr": "{1} VOUS A OFFERT {2} !",
            "de": "{1} HAT DIR {2} GESCHENKT!", "it": "{1} TI HA REGALATO {2}!", "pt": "{1} PRESENTEOU VOCÊ COM {2}!", "ru": "{1} ПОДАРИЛ ВАМ {2}!",
            "pl": "{1} PODAROWAŁ CI {2}!", "tr": "{1} SANA {2} HEDİYE ETTİ!", "vi": "{1} ĐÃ TẶNG BẠN {2}!", "th": "{1} มอบ {2} ให้คุณ!",
            "id": "{1} MEMBERIMU HADIAH {2}!", "ar": "أهداك {1} {2}!"
        }
    ),
    (
        "PermanentShop.GiftSent", "GIFT SENT TO {1}!", "", "",
        {
            "zh-hans": "已成功向 {1} 送出礼物！", "zh-hant": "已成功向 {1} 送出禮物！", "zh-cn": "已成功向 {1} 送出礼物！", "zh-tw": "已成功向 {1} 送出禮物！",
            "ja": "{1} にギフトを贈りました！", "ko": "{1}님에게 선물을 보냈습니다!", "es": "¡REGALO ENVIADO A {1}!", "fr": "CADEAU ENVOYÉ À {1} !",
            "de": "GESCHENK AN {1} GESENDET!", "it": "REGALO INVIATO A {1}!", "pt": "PRESENTE ENVIADO PARA {1}!", "ru": "ПОДАРОК ОТПРАВЛЕН {1}!",
            "pl": "PREZENT WYSŁANY DO {1}!", "tr": "{1} OYUNCUSUNA HEDİYE GÖNDERİLDİ!", "vi": "ĐÃ GỬI QUÀ CHO {1}!", "th": "ส่งของขวัญให้ {1} แล้ว!",
            "id": "HADIAH TERKIRIM KE {1}!", "ar": "تم إرسال الهدية إلى {1}!"
        }
    ),
    (
        "", "GIFT MODE: ON", "", "",
        {
            "zh-hans": "赠礼模式：开", "zh-hant": "贈禮模式：開", "zh-cn": "赠礼模式：开", "zh-tw": "贈禮模式：開",
            "ja": "ギフトモード：オン", "ko": "선물 모드: 켜짐", "es": "MODO REGALO: SÍ", "fr": "MODE CADEAU : OUI",
            "de": "GESCHENKMODUS: EIN", "it": "MODALITÀ REGALO: SÌ", "pt": "MODO PRESENTE: ON", "ru": "РЕЖИМ ПОДАРКА: ВКЛ",
            "pl": "TRYB PREZENTU: WŁ.", "tr": "HEDİYE MODU: AÇIK", "vi": "CHẾ ĐỘ TẶNG: BẬT", "th": "โหมดของขวัญ: เปิด",
            "id": "MODE HADIAH: AKTIF", "ar": "وضع الإهداء: تشغيل"
        }
    ),
    (
        "", "GIFT MODE: OFF", "", "",
        {
            "zh-hans": "赠礼模式：关", "zh-hant": "贈禮模式：關", "zh-cn": "赠礼模式：关", "zh-tw": "贈禮模式：關",
            "ja": "ギフトモード：オフ", "ko": "선물 모드: 꺼짐", "es": "MODO REGALO: NO", "fr": "MODE CADEAU : NON",
            "de": "GESCHENKMODUS: AUS", "it": "MODALITÀ REGALO: NO", "pt": "MODO PRESENTE: OFF", "ru": "РЕЖИМ ПОДАРКА: ВЫКЛ",
            "pl": "TRYB PREZENTU: WYŁ.", "tr": "HEDİYE MODU: KAPALI", "vi": "CHẾ ĐỘ TẶNG: TẮT", "th": "โหมดของขวัญ: ปิด",
            "id": "MODE HADIAH: NONAKTIF", "ar": "وضع الإهداء: إيقاف"
        }
    ),
    (
        "", "OWNED", "", "",
        {
            "zh-hans": "已拥有", "zh-hant": "已擁有", "zh-cn": "已拥有", "zh-tw": "已擁有",
            "ja": "所持中", "ko": "보유 중", "es": "ADQUIRIDO", "fr": "POSSÉDÉ",
            "de": "IM BESITZ", "it": "POSSEDUTO", "pt": "ADQUIRIDO", "ru": "КУПЛЕНО",
            "pl": "POSIADANE", "tr": "SAHİP OLUNDU", "vi": "ĐÃ SỞ HỮU", "th": "มีอยู่แล้ว",
            "id": "DIMILIKI", "ar": "مملوك"
        }
    ),
    (
        "", "NOT OWNED", "", "",
        {
            "zh-hans": "未拥有", "zh-hant": "未擁有", "zh-cn": "未拥有", "zh-tw": "未擁有",
            "ja": "未所持", "ko": "미보유", "es": "NO ADQUIRIDO", "fr": "NON POSSÉDÉ",
            "de": "NICHT IM BESITZ", "it": "NON POSSEDUTO", "pt": "NÃO ADQUIRIDO", "ru": "НЕ КУПЛЕНО",
            "pl": "NIEPOSIADANE", "tr": "SAHİP DEĞİL", "vi": "CHƯA SỞ HỮU", "th": "ยังไม่มี",
            "id": "BELUM DIMILIKI", "ar": "غير مملوك"
        }
    ),
    (
        "", "CROSS-MATCH PERMANENT", "", "",
        {
            "zh-hans": "账号永久 · 跨局生效", "zh-hant": "帳號永久 · 跨局生效", "zh-cn": "账号永久 · 跨局生效", "zh-tw": "帳號永久 · 跨局生效",
            "ja": "アカウント永久・全試合有効", "ko": "계정 영구 · 모든 매치 적용", "es": "PERMANENTE ENTRE PARTIDAS", "fr": "PERMANENT INTER-PARTIES",
            "de": "DAUERHAFT ÜBER ALLE MATCHES", "it": "PERMANENTE TRA LE PARTITE", "pt": "PERMANENTE ENTRE PARTIDAS", "ru": "НАВСЕГДА НА ВСЕХ МАТЧАХ",
            "pl": "STAŁE MIĘDZY MECZAMI", "tr": "MAÇLAR ARASI KALICI", "vi": "VĨNH VIỄN QUA MỌI TRẬN", "th": "ถาวรข้ามแมตช์",
            "id": "PERMANEN ANTAR PERTANDINGAN", "ar": "دائم عبر كل المباريات"
        }
    ),
    (
        "", "NO ELIGIBLE ONLINE TEAMMATE", "", "",
        {
            "zh-hans": "暂无可赠送的在线玩家", "zh-hant": "暫無可贈送的線上玩家", "zh-cn": "暂无可赠送的在线玩家", "zh-tw": "暫無可贈送的線上玩家",
            "ja": "贈れるオンラインプレイヤーがいません", "ko": "선물할 온라인 팀원이 없습니다", "es": "NO HAY COMPAÑEROS ELEGIBLES", "fr": "AUCUN COÉQUIPIER ÉLIGIBLE",
            "de": "KEIN PASSENDER MITSPIELER ONLINE", "it": "NESSUN COMPAGNO IDONEO ONLINE", "pt": "NENHUM COLEGA ELEGÍVEL ONLINE", "ru": "НЕТ ПОДХОДЯЩИХ ИГРОКОВ В СЕТИ",
            "pl": "BRAK DOSTĘPNYCH GRACZY", "tr": "UYGUN ÇEVRİMİÇİ TAKIM ARKADAŞI YOK", "vi": "KHÔNG CÓ ĐỒNG ĐỘI PHÙ HỢP", "th": "ไม่มีเพื่อนร่วมทีมที่มอบให้ได้",
            "id": "TIDAK ADA REKAN TIM YANG MEMENUHI SYARAT", "ar": "لا يوجد زميل مؤهل متصل"
        }
    ),
    (
        "", "NO OTHER PLAYER IN SERVER", "", "",
        {
            "zh-hans": "当前服务器内暂无其他玩家", "zh-hant": "目前伺服器內暫無其他玩家", "zh-cn": "当前服务器内暂无其他玩家", "zh-tw": "目前伺服器內暫無其他玩家",
            "ja": "サーバー内に他のプレイヤーがいません", "ko": "서버에 다른 플레이어가 없습니다", "es": "NO HAY OTROS JUGADORES EN EL SERVIDOR", "fr": "AUCUN AUTRE JOUEUR SUR LE SERVEUR",
            "de": "KEIN ANDERER SPIELER AUF DEM SERVER", "it": "NESSUN ALTRO GIOCATORE NEL SERVER", "pt": "NENHUM OUTRO JOGADOR NO SERVIDOR", "ru": "НА СЕРВЕРЕ НЕТ ДРУГИХ ИГРОКОВ",
            "pl": "BRAK INNYCH GRACZY NA SERWERZE", "tr": "SUNUCUDA BAŞKA OYUNCU YOK", "vi": "KHÔNG CÓ NGƯỜI CHƠI KHÁC TRONG MÁY CHỦ", "th": "ไม่มีผู้เล่นอื่นในเซิร์ฟเวอร์",
            "id": "TIDAK ADA PEMAIN LAIN DI SERVER", "ar": "لا يوجد لاعبون آخرون في الخادم"
        }
    ),
    (
        "", "VISIBLE", "", "",
        {
            "zh-hans": "显示中", "zh-hant": "顯示中", "zh-cn": "显示中", "zh-tw": "顯示中",
            "ja": "表示中", "ko": "표시됨", "es": "VISIBLE", "fr": "VISIBLE",
            "de": "SICHTBAR", "it": "VISIBILE", "pt": "VISÍVEL", "ru": "ВИДИМО",
            "pl": "WIDOCZNE", "tr": "GÖRÜNÜR", "vi": "HIỆN", "th": "แสดงอยู่",
            "id": "TERLIHAT", "ar": "مرئي"
        }
    ),
    (
        "", "HIDDEN", "", "",
        {
            "zh-hans": "已隐藏", "zh-hant": "已隱藏", "zh-cn": "已隐藏", "zh-tw": "已隱藏",
            "ja": "非表示", "ko": "숨겨짐", "es": "OCULTO", "fr": "MASQUÉ",
            "de": "VERSTECKT", "it": "NASCOSTO", "pt": "OCULTO", "ru": "СКРЫТО",
            "pl": "UKRYTE", "tr": "GİZLİ", "vi": "ĐÃ ẨN", "th": "ซ่อนอยู่",
            "id": "TERSEMBUNYI", "ar": "مخفي"
        }
    ),
    (
        "", "SHOW", "", "",
        {
            "zh-hans": "显示", "zh-hant": "顯示", "zh-cn": "显示", "zh-tw": "顯示",
            "ja": "表示", "ko": "표시", "es": "MOSTRAR", "fr": "AFFICHER",
            "de": "ZEIGEN", "it": "MOSTRA", "pt": "EXIBIR", "ru": "ПОКАЗАТЬ",
            "pl": "POKAŻ", "tr": "GÖSTER", "vi": "HIỆN", "th": "แสดง",
            "id": "TAMPILKAN", "ar": "إظهار"
        }
    ),
    (
        "", "HIDE", "", "",
        {
            "zh-hans": "隐藏", "zh-hant": "隱藏", "zh-cn": "隐藏", "zh-tw": "隱藏",
            "ja": "非表示", "ko": "숨기기", "es": "OCULTAR", "fr": "MASQUER",
            "de": "VERBERGEN", "it": "NASCONDI", "pt": "OCULTAR", "ru": "СКРЫТЬ",
            "pl": "UKRYJ", "tr": "GİZLE", "vi": "ẨN", "th": "ซ่อน",
            "id": "SEMBUNYIKAN", "ar": "إخفاء"
        }
    ),
    (
        "", "LOCKED", "", "",
        {
            "zh-hans": "未解锁", "zh-hant": "未解鎖", "zh-cn": "未解锁", "zh-tw": "未解鎖",
            "ja": "未解放", "ko": "잠김", "es": "BLOQUEADO", "fr": "VERROUILLÉ",
            "de": "GESPERRT", "it": "BLOCCATO", "pt": "BLOQUEADO", "ru": "ЗАБЛОКИРОВАНО",
            "pl": "ZABLOKOWANE", "tr": "KİLİTLİ", "vi": "ĐÃ KHÓA", "th": "ล็อกอยู่",
            "id": "TERKUNCI", "ar": "مقفل"
        }
    ),
    (
        "", "EQUIPPED", "", "",
        {
            "zh-hans": "使用中", "zh-hant": "使用中", "zh-cn": "使用中", "zh-tw": "使用中",
            "ja": "装備中", "ko": "장착됨", "es": "EQUIPADO", "fr": "ÉQUIPÉ",
            "de": "AUSGERÜSTET", "it": "EQUIPAGGIATO", "pt": "EQUIPADO", "ru": "НАДЕТО",
            "pl": "WYPOSAŻONO", "tr": "KUŞANILDI", "vi": "ĐANG TRANG BỊ", "th": "สวมใส่อยู่",
            "id": "TERPASANG", "ar": "مجهز"
        }
    ),
    (
        "", "EQUIP", "", "",
        {
            "zh-hans": "装备", "zh-hant": "裝備", "zh-cn": "装备", "zh-tw": "裝備",
            "ja": "装備する", "ko": "장착", "es": "EQUIPAR", "fr": "ÉQUIPER",
            "de": "AUSRÜSTEN", "it": "EQUIPAGGIA", "pt": "EQUIPAR", "ru": "НАДЕТЬ",
            "pl": "WYPOSAŻ", "tr": "KUŞAN", "vi": "TRANG BỊ", "th": "สวมใส่",
            "id": "PASANG", "ar": "تجهيز"
        }
    ),
    (
        "", "Product ID not configured yet.", "", "",
        {
            "zh-hans": "商品 ID 尚未配置。", "zh-hant": "商品 ID 尚未設定。", "zh-cn": "商品 ID 尚未配置。", "zh-tw": "商品 ID 尚未設定。",
            "ja": "商品IDがまだ設定されていません。", "ko": "상품 ID가 아직 설정되지 않았습니다.", "es": "El ID del producto aún no está configurado.", "fr": "L'ID du produit n'est pas encore configuré.",
            "de": "Produkt-ID ist noch nicht konfiguriert.", "it": "ID prodotto non ancora configurato.", "pt": "ID do produto ainda não configurado.", "ru": "ID товара ещё не настроен.",
            "pl": "ID produktu nie jest jeszcze skonfigurowane.", "tr": "Ürün kimliği henüz yapılandırılmadı.", "vi": "ID sản phẩm chưa được cấu hình.", "th": "ยังไม่ได้ตั้งค่า ID สินค้า",
            "id": "ID produk belum dikonfigurasi.", "ar": "لم يتم إعداد معرف المنتج بعد."
        }
    ),
    (
        "", "STANDARD RUNE BRUSH", "", "",
        {
            "zh-hans": "基础恶魔画笔", "zh-hant": "基礎惡魔畫筆", "zh-cn": "基础恶魔画笔", "zh-tw": "基礎惡魔畫筆",
            "ja": "標準ルーンブラシ", "ko": "기본 룬 브러시", "es": "PINCEL RÚNICO ESTÁNDAR", "fr": "PINCEAU RUNIQUE STANDARD",
            "de": "STANDARD-RUNENPINSEL", "it": "PENNELLO RUNICO STANDARD", "pt": "PINCEL RÚNICO PADRÃO", "ru": "ОБЫЧНАЯ РУНИЧЕСКАЯ КИСТЬ",
            "pl": "ZWYKŁY PĘDZEL RUNICZNY", "tr": "STANDART RÜN FIRÇASI", "vi": "CỌ PHÙ VĂN CƠ BẢN", "th": "พู่กันรูนมาตรฐาน",
            "id": "KUAS RUNE STANDAR", "ar": "فرشاة الرون القياسية"
        }
    ),
    (
        "", "BLOOD MOON BRUSH", "", "",
        {
            "zh-hans": "血月猩红刷", "zh-hant": "血月猩紅刷", "zh-cn": "血月猩红刷", "zh-tw": "血月猩紅刷",
            "ja": "ブラッドムーンブラシ", "ko": "블러드 문 브러시", "es": "PINCEL LUNA DE SANGRE", "fr": "PINCEAU LUNE DE SANG",
            "de": "BLUTMOND-PINSEL", "it": "PENNELLO LUNA DI SANGUE", "pt": "PINCEL LUA DE SANGUE", "ru": "КИСТЬ КРОВАВОЙ ЛУНЫ",
            "pl": "PĘDZEL KRWAWEGO KSIĘŻYCA", "tr": "KANLI AY FIRÇASI", "vi": "CỌ TRĂNG MÁU", "th": "พู่กันจันทร์สีเลือด",
            "id": "KUAS BULAN DARAH", "ar": "فرشاة قمر الدم"
        }
    ),
    (
        "", "MASTER ABYSS BRUSH", "", "",
        {
            "zh-hans": "深渊大师符文刷", "zh-hant": "深淵大師符文刷", "zh-cn": "深渊大师符文刷", "zh-tw": "深淵大師符文刷",
            "ja": "マスターアビスブラシ", "ko": "마스터 어비스 브러시", "es": "PINCEL MAESTRO DEL ABISMO", "fr": "PINCEAU MAÎTRE DES ABYSSES",
            "de": "MEISTER-ABGRUNDPINSEL", "it": "PENNELLO MAESTRO DELL'ABISSO", "pt": "PINCEL MESTRE DO ABISMO", "ru": "КИСТЬ МАСТЕРА БЕЗДНЫ",
            "pl": "MISTRZOWSKI PĘDZEL OTCHŁANI", "tr": "USTA HİÇLİK FIRÇASI", "vi": "CỌ BẬC THẦY VỰC THẲM", "th": "พู่กันปรมาจารย์อเวจี",
            "id": "KUAS MASTER ABYSS", "ar": "فرشاة سيد الهاوية"
        }
    ),
    (
        "", "STARTER GEAR BOX", "", "",
        {
            "zh-hans": "新手启程装备箱", "zh-hant": "新手啟程裝備箱", "zh-cn": "新手启程装备箱", "zh-tw": "新手啟程裝備箱",
            "ja": "スターターギアボックス", "ko": "스타터 장비 상자", "es": "CAJA DE EQUIPO INICIAL", "fr": "COFFRET DE DÉPART",
            "de": "STARTER-AUSRÜSTUNGSBOX", "it": "SCATOLA INIZIALE", "pt": "CAIXA DE EQUIPAMENTO INICIAL", "ru": "СТАРТОВЫЙ НАБОР",
            "pl": "ZESTAW STARTOWY", "tr": "BAŞLANGIÇ EKİPMAN KUTUSU", "vi": "HỘP TRANG BỊ KHỞI ĐẦU", "th": "กล่องอุปกรณ์เริ่มต้น",
            "id": "KOTAK PERLENGKAPAN PEMULA", "ar": "صندوق العتاد المبدئي"
        }
    ),
    (
        "", "BUNDLE: WALLET + BRUSH + 2 TALISMANS", "", "",
        {
            "zh-hans": "套装：零钱包 + 血月刷 + 2枚护符", "zh-hant": "套裝：零錢包 + 血月刷 + 2枚護符", "zh-cn": "套装：零钱包 + 血月刷 + 2枚护符", "zh-tw": "套裝：零錢包 + 血月刷 + 2枚護符",
            "ja": "セット：財布 + ブラシ + 護符×2", "ko": "번들: 지갑 + 브러시 + 부적 2개", "es": "LOTE: MONEDERO + PINCEL + 2 TALISMANES", "fr": "PACK : BOURSE + PINCEAU + 2 TALISMANS",
            "de": "PAKET: BÖRSE + PINSEL + 2 TALISMANE", "it": "PACCHETTO: BORSA + PENNELLO + 2 TALISMANI", "pt": "PACOTE: CARTEIRA + PINCEL + 2 TALISMÃS", "ru": "НАБОР: КОШЕЛЁК + КИСТЬ + 2 ТАЛИСМАНА",
            "pl": "PAKIET: SAKIEWKA + PĘDZEL + 2 TALIZMANY", "tr": "PAKET: CÜZDAN + FIRÇA + 2 TILSIM", "vi": "GÓI: VÍ + CỌ + 2 BÙA HỘ MỆNH", "th": "ชุด: กระเป๋า + พู่กัน + เครื่องราง 2 ชิ้น",
            "id": "PAKET: DOMPET + KUAS + 2 JIMAT", "ar": "حزمة: محفظة + فرشاة + تعويذتان"
        }
    ),
    (
        "", "Unlock Blood Moon Brush skin, start every match with +300 DC, and receive 2 Demon Revive Talismans (revive on spot with 5s invulnerability).", "", "",
        {
            "zh-hans": "永久解锁【血月猩红刷】外观，每局开局自带 +300 金币启动资金，并立即入库 2 枚【恶魔替身护符】（死亡原地满血复活并获 5 秒无敌）。",
            "zh-hant": "永久解鎖【血月猩紅刷】外觀，每局開局自帶 +300 金幣啟動資金，並立即入庫 2 枚【惡魔替身護符】（死亡原地滿血復活並獲 5 秒無敵）。",
            "zh-cn": "永久解锁【血月猩红刷】外观，每局开局自带 +300 金币启动资金，并立即入库 2 枚【恶魔替身护符】（死亡原地满血复活并获 5 秒无敌）。",
            "zh-tw": "永久解鎖【血月猩紅刷】外觀，每局開局自帶 +300 金幣啟動資金，並立即入庫 2 枚【惡魔替身護符】（死亡原地滿血復活並獲 5 秒無敌）。",
            "ja": "ブラッドムーンブラシを永久解放し、毎試合開始時に+300 DCを獲得。さらに悪魔の身代わり護符×2（その場でHP全快復活＋5秒無敵）を入手。",
            "ko": "블러드 문 브러시 스킨 영구 해제, 매 경기 시작 시 +300 DC 지급, 악마 부활 부적 2개 획득(제자리 부활 및 5초 무적).",
            "es": "Desbloquea el pincel Luna de Sangre, empieza cada partida con +300 DC y recibe 2 talismanes demoníacos (revive al instante con 5 s de invulnerabilidad).",
            "fr": "Débloque le pinceau Lune de Sang, commence chaque partie avec +300 DC et octroie 2 talismans démoniaques (résurrection sur place avec 5 s d'invulnérabilité).",
            "de": "Schaltet den Blutmond-Pinsel frei, startet jedes Match mit +300 DC und gewährt 2 Dämonen-Talismane (Wiederbelebung mit 5 s Unverwundbarkeit).",
            "it": "Sblocca il pennello Luna di Sangue, inizia ogni partita con +300 DC e ottieni 2 talismani demoniaci (rinascita sul posto con 5 s di invulnerabilità).",
            "pt": "Desbloqueia o pincel Lua de Sangue, começa cada partida com +300 DC e concede 2 talismãs demoníacos (revive no local com 5 s de invulnerabilidade).",
            "ru": "Открывает скин кисти Кровавой Луны, даёт +300 DC в начале каждого матча и 2 демонических талисмана (возрождение на месте с неуязвимостью 5 с).",
            "pl": "Odblokowuje skórkę pędzla Krwawego Księżyca, zapewnia +300 DC na start każdego meczu oraz 2 talizmany wskrzeszenia (5 s nietykalności).",
            "tr": "Kanlı Ay Fırçası görünümünü açar, her maça +300 DC ile başlatır ve 2 Diriliş Tılsımı verir (5 sn dokunulmazlıkla yerinde dirilme).",
            "vi": "Mở khóa cọ Trăng Máu, khởi đầu mỗi trận với +300 DC và nhận 2 Bùa Hồi Sinh (hồi sinh tại chỗ kèm 5 giây bất tử).",
            "th": "ปลดล็อกสกินพู่กันจันทร์สีเลือด เริ่มเกมด้วย +300 DC ทุกแมตช์ และรับเครื่องรางฟื้นคืนชีพ 2 ชิ้น (ฟื้นทันทีพร้อมอมตะ 5 วินาที)",
            "id": "Buka skin Kuas Bulan Darah, mulai setiap pertandingan dengan +300 DC, dan dapatkan 2 Jimat Bangkit Iblis (bangkit di tempat dengan kebal 5 dtk).",
            "ar": "افتح مظهر فرشاة قمر الدم، وابدأ كل مباراة بـ +300 عملة، واحصل على تعويذتي إحياء (إحياء فوري مع مناعة 5 ثوانٍ)."
        }
    ),
    (
        "", "GOLDEN GREED POUCH", "", "",
        {
            "zh-hans": "聚宝黄金钱袋", "zh-hant": "聚寶黃金錢袋", "zh-cn": "聚宝黄金钱袋", "zh-tw": "聚寶黃金錢袋",
            "ja": "強欲の黄金ポーチ", "ko": "황금 탐욕 주머니", "es": "BOLSA DE CODICIA DORADA", "fr": "BOURSE D'AVARICE DORÉE",
            "de": "GOLDENER GIERBEUTEL", "it": "BORSA DELL'AVIDITÀ DORATA", "pt": "BOLSA DA GANÂNCIA DOURADA", "ru": "ЗОЛОТОЙ МЕШОЧЕК АЛЧНОСТИ",
            "pl": "ZŁOTA SAKWA CHCIWOŚCI", "tr": "ALTIN AÇGÖZLÜLÜK KESESİ", "vi": "TÚI THAM LAM HOÀNG KIM", "th": "ถุงทองคำแห่งความโลภ",
            "id": "KANTONG KESERAKAHAN EMAS", "ar": "جراب الجشع الذهبي"
        }
    ),
    (
        "", "WAIST ACCESSORY (NO HANDS USED)", "", "",
        {
            "zh-hans": "腰部穿戴挂件 · 不占双手", "zh-hant": "腰部穿戴掛件 · 不佔雙手", "zh-cn": "腰部穿戴挂件 · 不占双手", "zh-tw": "腰部穿戴掛件 · 不佔雙手",
            "ja": "腰アクセサリ（両手フリー）", "ko": "허리 장신구 (양손 자유)", "es": "ACCESORIO DE CINTURA (MANOS LIBRES)", "fr": "ACCESSOIRE DE TAILLE (MAINS LIBRES)",
            "de": "HÜFT-ACCESSOIRE (HÄNDE FREI)", "it": "ACCESSORIO DA VITA (MANI LIBERE)", "pt": "ACESSÓRIO DE CINTURA (MÃOS LIVRES)", "ru": "ПОЯСНОЙ АКСЕССУАР (РУКИ СВОБОДНЫ)",
            "pl": "AKCESORIUM NA PAS (WOLNE RĘCE)", "tr": "BEL AKSESUARI (ELLER SERBEST)", "vi": "PHỤ KIỆN ĐEO HÔNG (KHÔNG CHIẾM TAY)", "th": "เครื่องประดับเอว (ไม่เปลืองช่องมือ)",
            "id": "AKSESORI PINGGANG (BEBAS TANGAN)", "ar": "إكسسوار خصر (بدون إشغال اليدين)"
        }
    ),
    (
        "", "Permanent x2 independent coin multiplier on all potion sales (yours, teammates', or Auto Clerk).", "", "",
        {
            "zh-hans": "无论自己、队友还是自动售货员提交药水，持有者实得金币永久独立 ×2（与局内出售加成相乘）。",
            "zh-hant": "無論自己、隊友還是自動售貨員提交藥水，持有者實得金幣永久獨立 ×2（與局內出售加成相乘）。",
            "zh-cn": "无论自己、队友还是自动售货员提交药水，持有者实得金币永久独立 ×2（与局内出售加成相乘）。",
            "zh-tw": "無論自己、隊友還是自動售貨員提交藥水，持有者實得金幣永久獨立 ×2（與局內出售加成相乘）。",
            "ja": "自分・味方・自動店員のすべてのポーション売却で、獲得コインが永久に独立2倍（試合内倍率と乗算）。",
            "ko": "본인, 팀원 또는 자동 점원이 포션을 판매할 때마다 획득 코인이 영구적으로 2배(인게임 배율과 곱연산) 적용됩니다.",
            "es": "Multiplicador independiente permanente x2 en todas las ventas de pociones (tuyas, de tu equipo o del empleado automático).",
            "fr": "Multiplicateur indépendant permanent x2 sur toutes les ventes de potions (les vôtres, celles des alliés ou de l'employé auto).",
            "de": "Dauerhafter unabhängiger x2-Münzmultiplikator auf alle Trankverkäufe (eigene, von Teamkameraden oder vom Auto-Verkäufer).",
            "it": "Moltiplicatore indipendente permanente x2 su tutte le vendite di pozioni (tue, dei compagni o del commesso automatico).",
            "pt": "Multiplicador independente permanente x2 em todas as vendas de poções (suas, de aliados ou do vendedor automático).",
            "ru": "Постоянный независимый множитель x2 на все продажи зелий (ваши, союзников или авто-продавца).",
            "pl": "Stały niezależny mnożnik x2 monet za każdą sprzedaż mikstur (twoją, drużyny lub automatycznego sprzedawcy).",
            "tr": "Tüm iksir satışlarında (sizin, takım arkadaşlarınızın veya Otomatik Tezgahtarın) kalıcı bağımsız x2 jeton çarpanı.",
            "vi": "Nhân đôi (x2) vĩnh viễn độc lập số xu nhận được từ mọi lần bán thuốc (của bạn, đồng đội hoặc nhân viên tự động).",
            "th": "ตัวคูณเหรียญ x2 แบบอิสระถาวรจากการขายยาทุกครั้ง (ของคุณ เพื่อนร่วมทีม หรือพนักงานอัตโนมัติ)",
            "id": "Pengganda koin independen x2 permanen untuk semua penjualan ramuan (milikmu, rekan tim, atau Kasir Otomatis).",
            "ar": "مضاعف عملات مستقل دائم ×2 على جميع مبيعات الجرعات (مبيعاتك أو زملائك أو الموظف الآلي)."
        }
    ),
    (
        "", "MASTER RUNE BRUSH", "", "",
        {
            "zh-hans": "大师级深渊符文刷", "zh-hant": "大師級深淵符文刷", "zh-cn": "大师级深渊符文刷", "zh-tw": "大師級深淵符文刷",
            "ja": "マスタールーンブラシ", "ko": "마스터 룬 브러시", "es": "PINCEL RÚNICO MAESTRO", "fr": "PINCEAU RUNIQUE DE MAÎTRE",
            "de": "MEISTER-RUNENPINSEL", "it": "PENNELLO RUNICO MAESTRO", "pt": "PINCEL RÚNICO MESTRE", "ru": "МАСТЕРСКАЯ РУНИЧЕСКАЯ КИСТЬ",
            "pl": "MISTRZOWSKI PĘDZEL RUNICZNY", "tr": "USTA RÜN FIRÇASI", "vi": "CỌ PHÙ VĂN BẬC THẦY", "th": "พู่กันรูนระดับปรมาจารย์",
            "id": "KUAS RUNE MASTER", "ar": "فرشاة الرون المتقنة"
        }
    ),
    (
        "", "AUTO BRUSH (TABLE & NIGHT RITUAL)", "", "",
        {
            "zh-hans": "画符/擦阵自动掏出 · 全外观通用", "zh-hant": "畫符/擦陣自動掏出 · 全外觀通用", "zh-cn": "画符/擦阵自动掏出 · 全外观通用", "zh-tw": "畫符/擦陣自動掏出 · 全外觀通用",
            "ja": "自動装備ブラシ（作業台・夜の儀式）", "ko": "자동 브러시 (작업대 & 밤의 의식)", "es": "PINCEL AUTOMÁTICO (MESA Y RITUAL NOCTURNO)", "fr": "PINCEAU AUTO (TABLE ET RITUEL NOCTURNE)",
            "de": "AUTO-PINSEL (TISCH & NACHTRITUAL)", "it": "PENNELLO AUTO (TAVOLO E RITUALE NOTTURNO)", "pt": "PINCEL AUTOMÁTICO (MESA E RITUAL NOTURNO)", "ru": "АВТО-КИСТЬ (СТОЛ И НОЧНОЙ РИТУАЛ)",
            "pl": "AUTO-PĘDZEL (STÓŁ I NOCNY RYTUAŁ)", "tr": "OTOMATİK FIRÇA (MASA VE GECE AYİNİ)", "vi": "CỌ TỰ ĐỘNG (BÀN VẼ & NGHI LỄ ĐÊM)", "th": "พู่กันอัตโนมัติ (โต๊ะรูน & พิธีกรรมกลางคืน)",
            "id": "KUAS OTOMATIS (MEJA & RITUAL MALAM)", "ar": "فرشاة تلقائية (الطاولة وطقوس الليل)"
        }
    ),
    (
        "", "+1 max bodies painted per batch (up to 6!) and +35% radius / +30% speed when erasing night rituals.", "", "",
        {
            "zh-hans": "手动画符台单次连画上限 +1（最高可连画 6 具！），黑夜擦除墙壁法阵时笔刷半径 +35%、擦除速度 +30%。",
            "zh-hant": "手動畫符台單次連畫上限 +1（最高可連畫 6 具！），黑夜擦除牆壁法陣時筆刷半徑 +35%、擦除速度 +30%。",
            "zh-cn": "手动画符台单次连画上限 +1（最高可连画 6 具！），黑夜擦除墙壁法阵时笔刷半径 +35%、擦除速度 +30%。",
            "zh-tw": "手動畫符台單次連畫上限 +1（最高可連畫 6 具！），黑夜擦除牆壁法陣時筆刷半徑 +35%、擦除速度 +30%。",
            "ja": "1回の作業で描ける人数上限+1（最大6人！）、夜の儀式消去時にブラシ幅+35%・消去速度+30%。",
            "ko": "한 번에 그리는 최대 신체 수 +1(최대 6구!), 밤의 의식 제거 시 브러시 반경 +35% 및 속도 +30% 증가.",
            "es": "+1 cuerpo máximo por tanda (¡hasta 6!) y +35 % de radio / +30 % de velocidad al borrar rituales nocturnos.",
            "fr": "+1 corps max peint par série (jusqu'à 6 !) et +35 % de rayon / +30 % de vitesse pour effacer les rituels nocturnes.",
            "de": "+1 Körper pro Durchgang (bis zu 6!) sowie +35 % Radius / +30 % Tempo beim Entfernen von Nachtritualen.",
            "it": "+1 corpo massimo per sessione (fino a 6!) e +35% raggio / +30% velocità nel cancellare i rituali notturni.",
            "pt": "+1 corpo máximo por vez (até 6!) e +35% de raio / +30% de velocidade ao apagar rituais noturnos.",
            "ru": "+1 к макс. числу тел за раз (до 6!) и +35% к радиусу / +30% к скорости стирания ночных ритуалов.",
            "pl": "+1 maks. ciało na serię (do 6!) oraz +35% promienia / +30% prędkości ścierania nocnych rytuałów.",
            "tr": "Tek seferde çizilen maksimum gövde +1 (en fazla 6!) ve gece ayinlerini silerken +35% yarıçap / +30% hız.",
            "vi": "+1 số thân thể vẽ tối đa mỗi lượt (tối đa 6!) và tăng +35% bán kính / +30% tốc độ khi xóa nghi lễ đêm.",
            "th": "เพิ่มจำนวนร่างที่วาดต่อครั้ง +1 (สูงสุด 6 ร่าง!) และเพิ่มรัศมี +35% / ความเร็ว +30% เมื่อลบพิธีกรรมกลางคืน",
            "id": "+1 batas tubuh yang dilukis per giliran (hingga 6!) dan +35% radius / +30% kecepatan saat menghapus ritual malam.",
            "ar": "+1 للحد الأقصى للأجساد المرسومة في المرة (حتى 6!) و+35% لنصف القطر / +30% للسرعة عند مسح طقوس الليل."
        }
    ),
    (
        "", "HYPER MAGNET BELT & TURBO BOOTS", "", "",
        {
            "zh-hans": "超导磁吸腰带 & 涡轮靴", "zh-hant": "超導磁吸腰帶 & 渦輪靴", "zh-cn": "超导磁吸腰带 & 涡轮靴", "zh-tw": "超導磁吸腰帶 & 渦輪靴",
            "ja": "超伝導マグネットベルト＆ターボブーツ", "ko": "초전도 자석 벨트 & 터보 부츠", "es": "CINTURÓN IMÁN Y BOTAS TURBO", "fr": "CEINTURE AIMANTÉE ET BOTTES TURBO",
            "de": "HYPER-MAGNETGÜRTEL & TURBOSTIEFEL", "it": "CINTURA MAGNETICA E STIVALI TURBO", "pt": "CINTO MAGNÉTICO E BOTAS TURBO", "ru": "МАГНИТНЫЙ ПОЯС И ТУРБО-САПОГИ",
            "pl": "PAS MAGNETYCZNY I BUTY TURBO", "tr": "HİPER MIKNATIS KEMER VE TURBO BOT", "vi": "ĐAI NAM CHÂM & ỦNG TURBO", "th": "เข็มขัดแม่เหล็ก & รองเท้าเทอร์โบ",
            "id": "SABUK MAGNET HYPER & SEPATU TURBO", "ar": "حزام المغناطيس الخارق وأحذية التوربو"
        }
    ),
    (
        "", "WAIST + ANKLE ACCESSORY", "", "",
        {
            "zh-hans": "腰部磁环 + 脚踝喷焰涡轮靴", "zh-hant": "腰部磁環 + 腳踝噴焰渦輪靴", "zh-cn": "腰部磁环 + 脚踝喷焰涡轮靴", "zh-tw": "腰部磁環 + 腳踝噴焰渦輪靴",
            "ja": "腰＋足首アクセサリ", "ko": "허리 + 발목 장신구", "es": "ACCESORIO DE CINTURA + TOBILLO", "fr": "ACCESSOIRE TAILLE + CHEVILLES",
            "de": "HÜFT- + KNÖCHEL-ACCESSOIRE", "it": "ACCESSORIO VITA + CAVIGLIA", "pt": "ACESSÓRIO CINTURA + TORNOZELO", "ru": "АКСЕССУАР ДЛЯ ПОЯСА И НОГ",
            "pl": "AKCESORIUM NA PAS I KOSTKI", "tr": "BEL + BİLEK AKSESUARI", "vi": "PHỤ KIỆN HÔNG + CỔ CHÂN", "th": "เครื่องประดับเอว + ข้อเท้า",
            "id": "AKSESORI PINGGANG + PERGELANGAN KAKI", "ar": "إكسسوار الخصر والكاحل"
        }
    ),
    (
        "", "Auto-magnetize stunned bodies within 16 studs, cut pool/chute deposit time in half, and gain unlimited sprint stamina from Lv.1.", "", "",
        {
            "zh-hans": "自动磁吸周围 16 格内已击晕躯体，存放池与快速通道倒料耗时减半，且开局 Lv.1 即享永久无限耐力冲刺。",
            "zh-hant": "自動磁吸周圍 16 格內已擊暈軀體，存放池與快速通道倒料耗時減半，且開局 Lv.1 即享永久無限耐力衝刺。",
            "zh-cn": "自动磁吸周围 16 格内已击晕躯体，存放池与快速通道倒料耗时减半，且开局 Lv.1 即享永久无限耐力冲刺。",
            "zh-tw": "自動磁吸周圍 16 格內已擊暈軀體，存放池與快速通道倒料耗時減半，且開局 Lv.1 即享永久無限耐力衝刺。",
            "ja": "周囲16スタッド以内の気絶体を自動吸着し、プール／シュート投入時間を半減。さらにLv.1から無制限スプリントを獲得。",
            "ko": "주변 16스터드 내 기절한 신체를 자동 흡입하고 보관소/슈트 투입 시간을 절반으로 단축하며 Lv.1부터 무제한 질주 스태미나를 얻습니다.",
            "es": "Atrae automáticamente cuerpos aturdidos en 16 studs, reduce a la mitad el tiempo de depósito y otorga resistencia infinita al esprintar desde Nv.1.",
            "fr": "Attire automatiquement les corps étourdis dans un rayon de 16 studs, réduit de moitié le temps de dépôt et offre un sprint illimité dès le Niv. 1.",
            "de": "Zieht betäubte Körper im Umkreis von 16 Studs automatisch an, halbiert die Einwurfzeit und gewährt ab Lv. 1 unbegrenzte Sprint-Ausdauer.",
            "it": "Attira automaticamente i corpi storditi entro 16 stud, dimezza il tempo di deposito e fornisce scatto infinito dal Liv. 1.",
            "pt": "Atrai automaticamente corpos atordoados em 16 studs, reduz pela metade o tempo de depósito e concede corrida infinita desde o Nv. 1.",
            "ru": "Автоматически притягивает оглушённые тела в радиусе 16 стадов, вдвое ускоряет сдачу и даёт бесконечную выносливость с 1 ур.",
            "pl": "Automatycznie przyciąga ogłuszone ciała w promieniu 16 studów, skraca czas wrzucania o połowę i daje nieskończoną kondycję od poz. 1.",
            "tr": "16 stud içindeki baygın gövdeleri otomatik çeker, havuz/oluk bırakma süresini yarıya indirir ve Sv.1'den itibaren sınırsız koşu dayanıklılığı sağlar.",
            "vi": "Tự động hút thân thể bị choáng trong bán kính 16 stud, giảm một nửa thời gian nạp và chạy nhanh không giới hạn thể lực từ Cấp 1.",
            "th": "ดูดร่างที่สลบอัตโนมัติในระยะ 16 สตัด ลดเวลาการใส่ลงบ่อ/รางลงครึ่งหนึ่ง และวิ่งสปรินต์ได้ไม่จำกัดตั้งแต่เลเวล 1",
            "id": "Menarik otomatis tubuh pingsan dalam 16 stud, memotong separuh waktu setor, dan memberikan stamina lari tak terbatas sejak Lv.1.",
            "ar": "يجذب الأجساد المغمى عليها تلقائياً ضمن 16 وحدة، ويقلص وقت الإيداع للنصف، ويمنح قدرة ركض لا نهائية من المستوى 1."
        }
    ),
    (
        "", "DEMON NIGHT GOGGLES", "", "",
        {
            "zh-hans": "恶魔夜视护目镜", "zh-hant": "惡魔夜視護目鏡", "zh-cn": "恶魔夜视护目镜", "zh-tw": "惡魔夜視護目鏡",
            "ja": "悪魔のナイトゴーグル", "ko": "악마의 야간 투시경", "es": "GAFAS NOCTURNAS DEMONÍACAS", "fr": "LUNETTES NOCTURNES DÉMONIAQUES",
            "de": "DÄMONEN-NACHTSICHTBRILLE", "it": "VISORE NOTTURNO DEMONIACO", "pt": "ÓCULOS NOTURNOS DEMONÍACOS", "ru": "ДЕМОНИЧЕСКИЕ ОЧКИ НОЧНОГО ВИДЕНИЯ",
            "pl": "DEMONICZNE GOGLE NOKTOWIZYJNE", "tr": "ŞEYTAN GECE GÖRÜŞ GÖZLÜĞÜ", "vi": "KÍNH NHÌN ĐÊM ÁC QUỶ", "th": "แว่นมองกลางคืนปีศาจ",
            "id": "KACAMATA MALAM IBLIS", "ar": "نظارات الرؤية الليلية الشيطانية"
        }
    ),
    (
        "", "HEAD ACCESSORY (AUTO DAY/NIGHT)", "", "",
        {
            "zh-hans": "头部穿戴 · 昼夜自动切换", "zh-hant": "頭部穿戴 · 晝夜自動切換", "zh-cn": "头部穿戴 · 昼夜自动切换", "zh-tw": "頭部穿戴 · 晝夜自動切換",
            "ja": "頭アクセサリ（昼夜自動切替）", "ko": "머리 장신구 (낮/밤 자동 전환)", "es": "ACCESORIO DE CABEZA (DÍA/NOCHE AUTO)", "fr": "ACCESSOIRE DE TÊTE (JOUR/NUIT AUTO)",
            "de": "KOPF-ACCESSOIRE (TAG/NACHT AUTO)", "it": "ACCESSORIO TESTA (GIORNO/NOTTE AUTO)", "pt": "ACESSÓRIO DE CABEÇA (DIA/NOITE AUTO)", "ru": "ГОЛОВНОЙ АКСЕССУАР (ДЕНЬ/НОЧЬ АВТО)",
            "pl": "AKCESORIUM NA GŁOWĘ (AUTO DZIEŃ/NOC)", "tr": "BAŞ AKSESUARI (OTO GÜNDÜZ/GECE)", "vi": "PHỤ KIỆN ĐẦU (TỰ ĐỘNG NGÀY/ĐÊM)", "th": "เครื่องประดับศีรษะ (สลับกลางวัน/คืนอัตโนมัติ)",
            "id": "AKSESORI KEPALA (SIANG/MALAM OTOMATIS)", "ar": "إكسسوار الرأس (تبديل نهاري/ليلي تلقائي)"
        }
    ),
    (
        "", "Increase first-floor fog visibility by +40% at night and highlight Fog Stalker in crimson outline.", "", "",
        {
            "zh-hans": "黑夜期间一楼浓雾可视距离 +40%，并为浓雾潜行者透出猩红高亮轮廓。",
            "zh-hant": "黑夜期間一樓濃霧可視距離 +40%，並為濃霧潛行者透出猩紅高亮輪廓。",
            "zh-cn": "黑夜期间一楼浓雾可视距离 +40%，并为浓雾潜行者透出猩红高亮轮廓。",
            "zh-tw": "黑夜期間一樓濃霧可視距離 +40%，並為濃霧潛行者透出猩紅高亮輪廓。",
            "ja": "夜間の1階濃霧での視認距離を+40%延長し、フォグストーカーの輪郭を真紅にハイライト表示します。",
            "ko": "밤 시간 1층 안개 시야 거리를 +40% 늘리고 안개 추적자를 진홍색 윤곽선으로 강조 표시합니다.",
            "es": "Aumenta un +40 % la visibilidad en la niebla del primer piso por la noche y resalta al Acechador de Niebla con un contorno carmesí.",
            "fr": "Augmente la visibilité dans le brouillard du rez-de-chaussée de +40 % la nuit et surligne le Traqueur de Brume en rouge cramoisi.",
            "de": "Erhöht nachts die Sichtweite im Nebel des Erdgeschosses um +40 % und hebt den Nebelpirscher mit purpurrotem Umriss hervor.",
            "it": "Aumenta la visibilità nella nebbia al piano terra del +40% di notte ed evidenzia il Predatore della Nebbia in cremisi.",
            "pt": "Aumenta a visibilidade na névoa do térreo em +40% à noite e destaca o Espreitador da Névoa com contorno carmesim.",
            "ru": "Увеличивает видимость в ночном тумане первого этажа на +40% и подсвечивает Туманного Охотника алым контуром.",
            "pl": "Zwiększa widoczność we mgle na parterze o +40% w nocy i podświetla Prześladowcę Mgły szkarłatnym konturem.",
            "tr": "Gece birinci kattaki sis görüş mesafesini +%40 artırır ve Sis Takipçisini kızıl dış hatla vurgular.",
            "vi": "Tăng tầm nhìn trong sương mù tầng 1 thêm +40% vào ban đêm và làm nổi bật Kẻ Rình Mò Sương Mù bằng viền đỏ thẫm.",
            "th": "เพิ่มระยะการมองเห็นในหมอกชั้น 1 อีก +40% ในตอนกลางคืน และไฮไลต์นักล่าหมอกด้วยขอบสีแดงฉาน",
            "id": "Meningkatkan jarak pandang kabut lantai satu +40% di malam hari dan menyorot Penguntit Kabut dengan garis merah tua.",
            "ar": "تزيد الرؤية في ضباب الطابق الأول بنسبة +40% ليلاً وتبرز مطارد الضباب بإطار قرمزي."
        }
    ),
    (
        "", "PERMANENT SHOP", "", "",
        {
            "zh-hans": "永久道具商店", "zh-hant": "永久道具商店", "zh-cn": "永久道具商店", "zh-tw": "永久道具商店",
            "ja": "永久ショップ", "ko": "영구 상점", "es": "TIENDA PERMANENTE", "fr": "BOUTIQUE PERMANENTE",
            "de": "DAUERHAFTER SHOP", "it": "NEGOZIO PERMANENTE", "pt": "LOJA PERMANENTE", "ru": "ПОСТОЯННЫЙ МАГАЗИН",
            "pl": "STAŁY SKLEP", "tr": "KALICI MAĞAZA", "vi": "CỬA HÀNG VĨNH VIỄN", "th": "ร้านค้าถาวร",
            "id": "TOKO PERMANEN", "ar": "المتجر الدائم"
        }
    ),
    (
        "", "PERMANENT ITEMS", "", "",
        {
            "zh-hans": "永久实体道具", "zh-hant": "永久實體道具", "zh-cn": "永久实体道具", "zh-tw": "永久實體道具",
            "ja": "永久アイテム", "ko": "영구 아이템", "es": "OBJETOS PERMANENTES", "fr": "OBJETS PERMANENTS",
            "de": "DAUERHAFTE ITEMS", "it": "OGGETTI PERMANENTI", "pt": "ITENS PERMANENTES", "ru": "ПОСТОЯННЫЕ ПРЕДМЕТЫ",
            "pl": "STAŁE PRZEDMIOTY", "tr": "KALICI EŞYALAR", "vi": "VẬT PHẨM VĨNH VIỄN", "th": "ไอเทมถาวร",
            "id": "ITEM PERMANEN", "ar": "عناصر دائمة"
        }
    ),
    (
        "", "MY LOADOUT & BRUSHES", "", "",
        {
            "zh-hans": "我的装备库 & 刷子幻化", "zh-hant": "我的裝備庫 & 刷子幻化", "zh-cn": "我的装备库 & 刷子幻化", "zh-tw": "我的裝備庫 & 刷子幻化",
            "ja": "装備＆ブラシ見た目", "ko": "내 장비 및 브러시", "es": "MI EQUIPO Y PINCELES", "fr": "MON ÉQUIPEMENT & PINCEAUX",
            "de": "MEINE AUSRÜSTUNG & PINSEL", "it": "MIO EQUIPAGGIAMENTO E PENNELLI", "pt": "MEU EQUIPAMENTO E PINCÉIS", "ru": "МОЁ СНАРЯЖЕНИЕ И КИСТИ",
            "pl": "MÓJ EKWIPUNEK I PĘDZLE", "tr": "EKİPMANIM VE FIRÇALAR", "vi": "TRANG BỊ & CỌ CỦA TÔI", "th": "อุปกรณ์และพู่กันของฉัน",
            "id": "PERLENGKAPAN & KUAS SAYA", "ar": "عتادي والفرش"
        }
    ),
    (
        "", "ACCOUNT-BOUND  •  CROSS-MATCH  •  NO HANDS USED", "", "",
        {
            "zh-hans": "账号永久绑定  •  跨局自动生效  •  实体穿戴不占双手",
            "zh-hant": "帳號永久綁定  •  跨局自動生效  •  實體穿戴不佔雙手",
            "zh-cn": "账号永久绑定  •  跨局自动生效  •  实体穿戴不占双手",
            "zh-tw": "帳號永久綁定  •  跨局自動生效  •  實體穿戴不佔雙手",
            "ja": "アカウント固定  •  全試合有効  •  両手フリー装備",
            "ko": "계정 귀속  •  모든 매치 적용  •  양손 자유 장착",
            "es": "VINCULADO A CUENTA  •  ENTRE PARTIDAS  •  MANOS LIBRES",
            "fr": "LIÉ AU COMPTE  •  INTER-PARTIES  •  MAINS LIBRES",
            "de": "KONTOGEBUNDEN  •  ÜBER MATCHES  •  HÄNDE FREI",
            "it": "LEGATO ALL'ACCOUNT  •  TRA PARTITE  •  MANI LIBERE",
            "pt": "VINCULADO À CONTA  •  ENTRE PARTIDAS  •  MÃOS LIVRES",
            "ru": "НА АККАУНТ  •  ВСЕ МАТЧИ  •  РУКИ СВОБОДНЫ",
            "pl": "NA KONTO  •  MIĘDZY MECZAMI  •  WOLNE RĘCE",
            "tr": "HESABA BAĞLI  •  MAÇLAR ARASI  •  ELLER SERBEST",
            "vi": "GẮN TÀI KHOẢN  •  XUYÊN TRẬN  •  KHÔNG CHIẾM TAY",
            "th": "ผูกกับบัญชี  •  ใช้ได้ทุกแมตช์  •  ไม่เปลืองช่องมือ",
            "id": "TERIKAT AKUN  •  LINTAS LAGA  •  BEBAS TANGAN",
            "ar": "مرتبط بالحساب  •  عبر المباريات  •  بدون إشغال اليدين"
        }
    ),
    (
        "", "GIFT", "", "",
        {
            "zh-hans": "赠送", "zh-hant": "贈送", "zh-cn": "赠送", "zh-tw": "贈送",
            "ja": "贈る", "ko": "선물", "es": "REGALAR", "fr": "OFFRIR",
            "de": "SCHENKEN", "it": "REGALA", "pt": "PRESENTEAR", "ru": "ПОДАРИТЬ",
            "pl": "PODARUJ", "tr": "HEDİYE", "vi": "TẶNG", "th": "ส่งของขวัญ",
            "id": "HADIAH", "ar": "إهداء"
        }
    ),
    (
        "", "GIFT TO A TEAMMATE", "", "",
        {
            "zh-hans": "赠送给同服队友", "zh-hant": "贈送給同服隊友", "zh-cn": "赠送给同服队友", "zh-tw": "贈送給同服隊友",
            "ja": "チームメイトに贈る", "ko": "팀원에게 선물하기", "es": "REGALAR A UN COMPAÑERO", "fr": "OFFRIR À UN COÉQUIPIER",
            "de": "AN MITSPIELER SCHENKEN", "it": "REGALA A UN COMPAGNO", "pt": "PRESENTEAR UM COLEGA", "ru": "ПОДАРИТЬ ИГРОКУ",
            "pl": "PODARUJ GRACZOWI", "tr": "TAKIM ARKADAŞINA HEDİYE ET", "vi": "TẶNG CHO ĐỒNG ĐỘI", "th": "มอบของขวัญให้เพื่อนร่วมทีม",
            "id": "HADIAHKAN KE REKAN TIM", "ar": "إهداء إلى زميل"
        }
    ),
    (
        "", "CLOSE", "", "",
        {
            "zh-hans": "关闭", "zh-hant": "關閉", "zh-cn": "关闭", "zh-tw": "關閉",
            "ja": "閉じる", "ko": "닫기", "es": "CERRAR", "fr": "FERMER",
            "de": "SCHLIESSEN", "it": "CHIUDI", "pt": "FECHAR", "ru": "ЗАКРЫТЬ",
            "pl": "ZAMKNIJ", "tr": "KAPAT", "vi": "ĐÓNG", "th": "ปิด",
            "id": "TUTUP", "ar": "إغلاق"
        }
    ),
    (
        "", "3D ACCESSORY VISIBILITY", "", "",
        {
            "zh-hans": "3D 挂件外观显隐开关", "zh-hant": "3D 掛件外觀顯隱開關", "zh-cn": "3D 挂件外观显隐开关", "zh-tw": "3D 掛件外觀顯隱開關",
            "ja": "3Dアクセサリ表示設定", "ko": "3D 장신구 표시 설정", "es": "VISIBILIDAD DE ACCESORIOS 3D", "fr": "VISIBILITÉ DES ACCESSOIRES 3D",
            "de": "3D-ACCESSOIRE-SICHTBARKEIT", "it": "VISIBILITÀ ACCESSORI 3D", "pt": "VISIBILIDADE DE ACESSÓRIOS 3D", "ru": "ВИДИМОСТЬ 3D-АКСЕССУАРОВ",
            "pl": "WIDOCZNOŚĆ AKCESORIÓW 3D", "tr": "3D AKSESUAR GÖRÜNÜRLÜĞÜ", "vi": "HIỂN THỊ PHỤ KIỆN 3D", "th": "การแสดงผลเครื่องประดับ 3D",
            "id": "VISIBILITAS AKSESORI 3D", "ar": "إظهار الإكسسوارات ثلاثية الأبعاد"
        }
    ),
    (
        "", "Hiding models keeps 100% of stat bonuses active.", "", "",
        {
            "zh-hans": "隐藏 3D 挂件模型不影响任何数值加成，属性保持 100% 生效。",
            "zh-hant": "隱藏 3D 掛件模型不影響任何數值加成，屬性保持 100% 生效。",
            "zh-cn": "隐藏 3D 挂件模型不影响任何数值加成，属性保持 100% 生效。",
            "zh-tw": "隱藏 3D 掛件模型不影響任何數值加成，屬性保持 100% 生效。",
            "ja": "モデルを非表示にしてもステータス効果は100%維持されます。",
            "ko": "모델을 숨겨도 모든 능력치 보너스는 100% 유지됩니다.",
            "es": "Ocultar los modelos mantiene el 100 % de las bonificaciones activas.",
            "fr": "Masquer les modèles conserve 100 % des bonus de statistiques actifs.",
            "de": "Das Ausblenden von Modellen behält 100 % aller Boni aktiv.",
            "it": "Nascondere i modelli mantiene attivi il 100% dei bonus.",
            "pt": "Ocultar modelos mantém 100% dos bônus de atributos ativos.",
            "ru": "Скрытие моделей сохраняет 100% бонусов к характеристикам.",
            "pl": "Ukrycie modeli zachowuje 100% premii do statystyk.",
            "tr": "Modelleri gizlemek istatistik bonuslarının %100'ünü aktif tutar.",
            "vi": "Ẩn mô hình vẫn giữ nguyên 100% chỉ số cộng thêm.",
            "th": "การซ่อนโมเดลยังคงได้รับโบนัสค่าสถานะ 100%",
            "id": "Menyembunyikan model tetap mengaktifkan 100% bonus statistik.",
            "ar": "إخفاء النماذج يبقي 100% من مكافآت الإحصائيات نشطة."
        }
    ),
    (
        "", "Revive on spot with 5s invulnerability when knocked down at night.", "", "",
        {
            "zh-hans": "黑夜倒地时自动消耗 1 枚替身护符，原地满血复活并获得 5 秒无敌护盾。",
            "zh-hant": "黑夜倒地時自動消耗 1 枚替身護符，原地滿血復活並獲得 5 秒無敵護盾。",
            "zh-cn": "黑夜倒地时自动消耗 1 枚替身护符，原地满血复活并获得 5 秒无敌护盾。",
            "zh-tw": "黑夜倒地時自動消耗 1 枚替身護符，原地滿血復活並獲得 5 秒無敵護盾。",
            "ja": "夜間にダウンした際、その場で全快復活し5秒間の無敵を得ます。",
            "ko": "밤에 쓰러졌을 때 5초 무적 상태로 제자리에서 부활합니다.",
            "es": "Revive al instante con 5 s de invulnerabilidad al caer por la noche.",
            "fr": "Ressuscite sur place avec 5 s d'invulnérabilité en cas de chute la nuit.",
            "de": "Belebt nachts sofort mit 5 s Unverwundbarkeit wieder.",
            "it": "Rinasci sul posto con 5 s di invulnerabilità quando cadi di notte.",
            "pt": "Revive no local com 5 s de invulnerabilidade ao cair à noite.",
            "ru": "Возрождает на месте с 5 с неуязвимости при падении ночью.",
            "pl": "Wskrzesza na miejscu z 5 s nietykalności po powaleniu w nocy.",
            "tr": "Gece yere düştüğünde 5 sn dokunulmazlıkla yerinde diriltir.",
            "vi": "Hồi sinh tại chỗ kèm 5 giây bất tử khi bị hạ gục vào ban đêm.",
            "th": "ฟื้นคืนชีพทันทีพร้อมอมตะ 5 วินาทีเมื่อถูกทำให้ล้มในตอนกลางคืน",
            "id": "Bangkit di tempat dengan kebal 5 dtk saat tumbang di malam hari.",
            "ar": "إحياء فوري مع مناعة لمدة 5 ثوانٍ عند السقوط ليلاً."
        }
    ),
    (
        "", "RUNE BRUSH SKINS", "", "",
        {
            "zh-hans": "符文刷外观幻化", "zh-hant": "符文刷外觀幻化", "zh-cn": "符文刷外观幻化", "zh-tw": "符文刷外觀幻化",
            "ja": "ルーンブラシスキン", "ko": "룬 브러시 스킨", "es": "ASPECTOS DE PINCEL", "fr": "APPARENCES DE PINCEAU",
            "de": "RUNENPINSEL-SKINS", "it": "SKIN PENNELLO RUNICO", "pt": "SKINS DE PINCEL", "ru": "СКИНЫ РУНИЧЕСКИХ КИСТЕЙ",
            "pl": "SKÓRKI PĘDZLI RUNICZNYCH", "tr": "RÜN FIRÇASI GÖRÜNÜMLERİ", "vi": "TRANG PHỤC CỌ PHÙ VĂN", "th": "สกินพู่กันรูน",
            "id": "SKIN KUAS RUNE", "ar": "مظاهر فرشاة الرون"
        }
    ),
    (
        "", "Master Rune Brush bonuses apply to all equipped skins.", "", "",
        {
            "zh-hans": "拥有【大师级深渊符文刷】后，画符上限 +1 与擦阵提速效果对所有已装备外观永久生效。",
            "zh-hant": "擁有【大師級深淵符文刷】後，畫符上限 +1 與擦陣提速效果對所有已裝備外觀永久生效。",
            "zh-cn": "拥有【大师级深渊符文刷】后，画符上限 +1 与擦阵提速效果对所有已装备外观永久生效。",
            "zh-tw": "擁有【大師級深渊符文刷】後，畫符上限 +1 與擦陣提速效果對所有已裝備外觀永久生效。",
            "ja": "マスタールーンブラシのボーナスは装備中のすべてのスキンに適用されます。",
            "ko": "마스터 룬 브러시 보너스는 장착한 모든 스킨에 적용됩니다.",
            "es": "Las bonificaciones del Pincel Maestro se aplican a todos los aspectos equipados.",
            "fr": "Les bonus du Pinceau de Maître s'appliquent à toutes les apparences équipées.",
            "de": "Boni des Meister-Runenpinsels gelten für alle ausgerüsteten Skins.",
            "it": "I bonus del Pennello Maestro si applicano a tutte le skin equipaggiate.",
            "pt": "Os bônus do Pincel Mestre valem para todas as skins equipadas.",
            "ru": "Бонусы Мастерской кисти действуют на все надетые скины.",
            "pl": "Premie Mistrzowskiego Pędzla działają ze wszystkimi założonymi skórkami.",
            "tr": "Usta Rün Fırçası bonusları kuşanılan tüm görünümlerde geçerlidir.",
            "vi": "Chỉ số cộng thêm của Cọ Bậc Thầy áp dụng cho mọi trang phục đang trang bị.",
            "th": "โบนัสของพู่กันรูนปรมาจารย์จะส่งผลกับทุกสกินที่สวมใส่",
            "id": "Bonus Kuas Rune Master berlaku untuk semua skin yang dipasang.",
            "ar": "تنطبق مكافآت فرشاة الرون المتقنة على جميع المظاهر المجهزة."
        }
    ),
    (
        "", "PERM SHOP", "", "",
        {
            "zh-hans": "永久商城", "zh-hant": "永久商城", "zh-cn": "永久商城", "zh-tw": "永久商城",
            "ja": "永久ショップ", "ko": "영구 상점", "es": "TIENDA PERM", "fr": "BOUTIQUE PERM",
            "de": "PERM-SHOP", "it": "NEGOZIO PERM", "pt": "LOJA PERM", "ru": "МАГАЗИН",
            "pl": "SKLEP", "tr": "MAĞAZA", "vi": "CỬA HÀNG", "th": "ร้านค้าถาวร",
            "id": "TOKO PERM", "ar": "المتجر"
        }
    ),
    (
        "", "INSPECT", "", "",
        {
            "zh-hans": "查看详情", "zh-hant": "查看詳情", "zh-cn": "查看详情", "zh-tw": "查看詳情",
            "ja": "詳しく見る", "ko": "자세히 보기", "es": "INSPECCIONAR", "fr": "EXAMINER",
            "de": "ANSEHEN", "it": "ISPEZIONA", "pt": "INSPECIONAR", "ru": "ОСМОТРЕТЬ",
            "pl": "ZOBACZ", "tr": "İNCELE", "vi": "XEM CHI TIẾT", "th": "ตรวจสอบ",
            "id": "PERIKSA", "ar": "فحص"
        }
    ),
    (
        "", "MAGNET BELT & BOOTS", "", "",
        {
            "zh-hans": "磁吸腰带 & 涡轮靴", "zh-hant": "磁吸腰帶 & 渦輪靴", "zh-cn": "磁吸腰带 & 涡轮靴", "zh-tw": "磁吸腰帶 & 渦輪靴",
            "ja": "マグネットベルト＆ブーツ", "ko": "자석 벨트 & 부츠", "es": "CINTURÓN IMÁN Y BOTAS", "fr": "CEINTURE AIMANT & BOTTES",
            "de": "MAGNETGÜRTEL & STIEFEL", "it": "CINTURA MAGNETICA E STIVALI", "pt": "CINTO MAGNÉTICO E BOTAS", "ru": "МАГНИТНЫЙ ПОЯС И БОТИНКИ",
            "pl": "PAS MAGNETYCZNY I BUTY", "tr": "MIKNATIS KEMER VE BOT", "vi": "ĐAI NAM CHÂM & ỦNG", "th": "เข็มขัดแม่เหล็ก & รองเท้า",
            "id": "SABUK MAGNET & SEPATU", "ar": "حزام المغناطيس والأحذية"
        }
    ),
    (
        "", "300 DC + BRUSH + 2 TALISMANS", "", "",
        {
            "zh-hans": "300 金币 + 血月刷 + 2枚护符", "zh-hant": "300 金幣 + 血月刷 + 2枚護符", "zh-cn": "300 金币 + 血月刷 + 2枚护符", "zh-tw": "300 金幣 + 血月刷 + 2枚護符",
            "ja": "300 DC + ブラシ + 護符×2", "ko": "300 DC + 브러시 + 부적 2개", "es": "300 DC + PINCEL + 2 TALISMANES", "fr": "300 DC + PINCEAU + 2 TALISMANS",
            "de": "300 DC + PINSEL + 2 TALISMANE", "it": "300 DC + PENNELLO + 2 TALISMANI", "pt": "300 DC + PINCEL + 2 TALISMÃS", "ru": "300 DC + КИСТЬ + 2 ТАЛИСМАНА",
            "pl": "300 DC + PĘDZEL + 2 TALIZMANY", "tr": "300 DC + FIRÇA + 2 TILSIM", "vi": "300 DC + CỌ + 2 BÙA", "th": "300 DC + พู่กัน + เครื่องราง 2",
            "id": "300 DC + KUAS + 2 JIMAT", "ar": "300 عملة + فرشاة + تعويذتان"
        }
    ),
    (
        "", "PERMANENT x2 SALE PAYOUT", "", "",
        {
            "zh-hans": "售卖收益永久 ×2", "zh-hant": "售賣收益永久 ×2", "zh-cn": "售卖收益永久 ×2", "zh-tw": "售賣收益永久 ×2",
            "ja": "売却報酬が永久2倍", "ko": "판매 수익 영구 2배", "es": "GANANCIA DE VENTA x2 PERMANENTE", "fr": "GAINS DE VENTE x2 PERMANENTS",
            "de": "DAUERHAFT x2 VERKAUFSERLÖS", "it": "GUADAGNI DI VENDITA x2 PERMANENTI", "pt": "LUCRO DE VENDA x2 PERMANENTE", "ru": "ПОСТОЯННЫЙ ДОХОД С ПРОДАЖ x2",
            "pl": "STAŁY ZAROBEK x2 ZE SPRZEDAŻY", "tr": "KALICI x2 SATIŞ KAZANCI", "vi": "TIỀN BÁN HÀNG VĨNH VIỄN x2", "th": "รายได้จากการขาย x2 ถาวร",
            "id": "HASIL PENJUALAN x2 PERMANEN", "ar": "أرباح البيع ×2 بشكل دائم"
        }
    ),
    (
        "", "+1 RUNE BATCH & +30% RITUAL", "", "",
        {
            "zh-hans": "画符上限 +1 & 擦阵提速 30%", "zh-hant": "畫符上限 +1 & 擦陣提速 30%", "zh-cn": "画符上限 +1 & 擦阵提速 30%", "zh-tw": "畫符上限 +1 & 擦陣提速 30%",
            "ja": "同時描画+1 & 儀式消去+30%", "ko": "동시 그리기 +1 & 의식 +30%", "es": "+1 TANDA RÚNICA Y +30% RITUAL", "fr": "+1 SÉRIE RUNE & +30% RITUEL",
            "de": "+1 RUNEN-SERIE & +30% RITUAL", "it": "+1 GRUPPO RUNE E +30% RITUALE", "pt": "+1 LOTE RÚNICO E +30% RITUAL", "ru": "+1 ТЕЛО И +30% К РИТУАЛУ",
            "pl": "+1 SERIA RUN I +30% RYTUAŁ", "tr": "+1 RÜN SERİSİ VE +%30 AYİN", "vi": "+1 LƯỢT VẼ & +30% NGHI LỄ", "th": "+1 ร่างต่อครั้ง & ลบพิธี +30%",
            "id": "+1 LUKIS RUNE & +30% RITUAL", "ar": "+1 رسم رون و+30% طقوس"
        }
    ),
    (
        "", "AUTO MAGNET + UNLIMITED SPRINT", "", "",
        {
            "zh-hans": "自动磁吸 + 无限耐力冲刺", "zh-hant": "自動磁吸 + 無限耐力衝刺", "zh-cn": "自动磁吸 + 无限耐力冲刺", "zh-tw": "自動磁吸 + 無限耐力衝刺",
            "ja": "自動吸着＋無制限スプリント", "ko": "자동 자석 + 무제한 질주", "es": "IMÁN AUTO + ESPRINT INFINITO", "fr": "AIMANT AUTO + SPRINT ILLIMITÉ",
            "de": "AUTO-MAGNET + ENDLOS-SPRINT", "it": "CALAMITA AUTO + SCATTO INFINITO", "pt": "ÍMÃ AUTO + CORRIDA INFINITA", "ru": "АВТО-МАГНИТ + БЕЗЛИМ. СПРИНТ",
            "pl": "AUTO-MAGNES + BEZLIMIT. SPRINT", "tr": "OTO MIKNATIS + SINIRSIZ KOŞU", "vi": "NAM CHÂM + CHẠY VÔ HẠN", "th": "ดูดอัตโนมัติ + วิ่งไม่จำกัด",
            "id": "MAGNET OTOMATIS + LARI TAK TERBATAS", "ar": "مغناطيس تلقائي + ركض لا نهائي"
        }
    ),
    (
        "", "+40% FOG VISION & HIGHLIGHT", "", "",
        {
            "zh-hans": "浓雾视野 +40% & 怪物红框透视", "zh-hant": "濃霧視野 +40% & 怪物紅框透視", "zh-cn": "浓雾视野 +40% & 怪物红框透视", "zh-tw": "濃霧視野 +40% & 怪物紅框透視",
            "ja": "濃霧視界+40%＆赤枠強調", "ko": "안개 시야 +40% & 붉은 강조", "es": "+40% VISIÓN EN NIEBLA Y CONTORNO", "fr": "+40% VISION BROUILLARD & CONTOUR",
            "de": "+40% NEBELSICHT & UMRISS", "it": "+40% VISIBILITÀ NEBBIA E BORDO", "pt": "+40% VISÃO NA NÉVOA E CONTORNO", "ru": "+40% ОБЗОР В ТУМАНЕ И ПОДСВЕТКА",
            "pl": "+40% WIDOCZNOŚĆ WE MGLE", "tr": "+%40 SİS GÖRÜŞÜ VE VURGU", "vi": "+40% TẦM NHÌN SƯƠNG & VIỀN ĐỎ", "th": "มองในหมอก +40% & ไฮไลต์สีแดง",
            "id": "+40% JARAK PANDANG & SOROTAN", "ar": "+40% رؤية الضباب وتحديد العدو"
        }
    ),
]


def write_csv():
    CSV_PATH.parent.mkdir(parents=True, exist_ok=True)
    with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        header = ["Key", "Context", "Example", "Source"] + LANGUAGES
        writer.writerow(header)
        for key, source, context, example, values in ENTRIES:
            row = [key, context, example, source]
            for lang in LANGUAGES:
                row.append(values.get(lang, values.get("zh-hans", source)))
            writer.writerow(row)
    print(f"Wrote {len(ENTRIES)} entries to {CSV_PATH}")


def write_sync_script():
    """Generate Luau script to set entries on LocalizationService.DemonShopLocalizationTable."""
    luau_entries = []
    for key, source, context, example, values in ENTRIES:
        val_parts = []
        # Support all target languages plus aliases zh-cn and zh-tw
        all_langs = sorted(list(values.keys()))
        for l in all_langs:
            v_escaped = values[l].replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
            val_parts.append(f'["{l}"] = "{v_escaped}"')
        vals_str = "{" + ", ".join(val_parts) + "}"
        k_escaped = key.replace('\\', '\\\\').replace('"', '\\"')
        s_escaped = source.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
        c_escaped = context.replace('\\', '\\\\').replace('"', '\\"')
        e_escaped = example.replace('\\', '\\\\').replace('"', '\\"')
        entry_code = f'\t{{\n\t\tKey = "{k_escaped}",\n\t\tSource = "{s_escaped}",\n\t\tContext = "{c_escaped}",\n\t\tExample = "{e_escaped}",\n\t\tValues = {vals_str},\n\t}}'
        luau_entries.append(entry_code)

    entries_code = ",\n".join(luau_entries)

    script_content = f"""--!strict
-- 自动同步 DemonShop 多语言本地化表 (全量覆写，清理历史旧农场词条)
assert(not game:GetService("RunService"):IsRunning(), "DemonShop Edit mode required")
local LocalizationService = game:GetService("LocalizationService")

local tableName = "DemonShopLocalizationTable"
local existingTable = LocalizationService:FindFirstChild(tableName)
local locTable: LocalizationTable
if existingTable and existingTable:IsA("LocalizationTable") then
\tlocTable = existingTable
else
\tlocal newTable = Instance.new("LocalizationTable")
\tnewTable.Name = tableName
\tnewTable.Parent = LocalizationService
\tlocTable = newTable
end

type Entry = {{
\tKey: string,
\tSource: string,
\tContext: string,
\tExample: string,
\tValues: {{ [string]: string }},
}}

local entries: {{ Entry }} = {{
{entries_code}
}}

local success, err = pcall(function()
\tlocTable:SetEntries(entries :: any)
end)

if not success then
\terror("Failed to set entries on " .. tableName .. ": " .. tostring(err))
end

-- 验证关键翻译器
local testLangs = {{ "zh-cn", "zh-tw", "zh-hans", "zh-hant", "ja", "ko", "es", "fr", "de", "pt", "ru" }}
local results: {{ [string]: string }} = {{}}
for _, lang in testLangs do
\tlocal translator = locTable:GetTranslator(lang)
\tif translator then
\t\tresults[lang] = translator:FormatByKey("Processing.Coins", {{ "100" }})
\telse
\t\tresults[lang] = "MISSING_TRANSLATOR"
\tend
end

return {{
\tstatus = "SUCCESS",
\ttotalEntries = #entries,
\ttestResults = results,
}}
"""
    LUAU_PATH.write_text(script_content, encoding="utf-8")
    print(f"Wrote Studio sync script to {LUAU_PATH}")


if __name__ == "__main__":
    print(f"Total entries to localize: {len(ENTRIES)}")
    write_csv()
    write_sync_script()
