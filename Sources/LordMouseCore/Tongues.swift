import Foundation

/// The few words a conversation can't do without, in languages LordMouse can listen for but isn't translated into:
/// stop, wait, carry on, yes, no and that's all. Everything else said in them goes to the AI.
/// Only words that can hardly mean anything else when said alone, above all for "yes", which can let a risky step go ahead.
/// They count only in the person's own languages and the one listened for, as "nu" is no in one language and now in another.
struct Tongue {
    let code: String
    let stop: [String], pause: [String], resume: [String], yes: [String], no: [String], end: [String]
    private init(_ code: String, stop: String, wait: String, on: String, yes: String, no: String, end: String) {
        func list(_ s: String) -> [String] { s.split(separator: "|").map(String.init) }
        self.code = code; self.stop = list(stop); pause = list(wait); resume = list(on); self.yes = list(yes); self.no = list(no); self.end = list(end)
    }

    static let all: [Tongue] = [
        .init("ar", stop: "توقف|قف|إلغاء|ألغ", wait: "انتظر|لحظة", on: "استمر|أكمل", yes: "نعم|أجل|موافق", no: "لا|لا شكرا", end: "هذا كل شيء|مع السلامة"),
        .init("bn", stop: "থামো|থামুন|বন্ধ করো|বন্ধ করুন|স্টপ", wait: "এক মিনিট|দাঁড়াও", on: "চালিয়ে যাও", yes: "হ্যাঁ|হাঁ|ঠিক আছে", no: "না|করো না", end: "এটুকুই"),
        .init("ca", stop: "atura|atura't|para|prou|cancel·la", wait: "espera|un moment", on: "continua|segueix", yes: "sí|sí si us plau|d'acord", no: "no|no gràcies", end: "això és tot|adéu"),
        .init("cs", stop: "stop|stůj|zastav|přestaň|zruš|zrušit", wait: "počkej|počkejte|moment", on: "pokračuj|pokračujte", yes: "ano|ano prosím|dobře", no: "ne|ne děkuji", end: "to je vše|na shledanou"),
        .init("da", stop: "stop|stands|annuller|hold op", wait: "vent|vent lidt|et øjeblik", on: "fortsæt", yes: "ja|ja tak|ja gør det", no: "nej|nej tak", end: "det er alt|farvel"),
        .init("el", stop: "σταμάτα|σταμάτησε|στοπ|ακύρωση|ακύρωσε", wait: "περίμενε|μια στιγμή", on: "συνέχισε", yes: "ναι|ναι παρακαλώ|εντάξει", no: "όχι|όχι ευχαριστώ", end: "αυτό είναι όλο|αντίο"),
        .init("fi", stop: "seis|pysäytä|lopeta|peruuta|stop", wait: "odota|hetkinen", on: "jatka", yes: "kyllä|kyllä kiitos|joo", no: "ei|ei kiitos", end: "siinä kaikki|näkemiin"),
        .init("gu", stop: "બંધ કરો|રોકો|અટકો|ઊભા રહો|સ્ટોપ|કેન્સલ", wait: "એક મિનિટ|થોભો|રાહ જુઓ", on: "ચાલુ રાખો|આગળ વધો", yes: "હા|હા જી|હાજી|ઠીક છે|યસ", no: "ના|નહીં|નહિ|ના કરો|રહેવા દો|નો", end: "બસ એટલું જ|આવજો|બાય"),
        .init("he", stop: "עצור|עצרי|תפסיק|תפסיקי|בטל|סטופ", wait: "חכה|חכי|רגע", on: "המשך|תמשיך|תמשיכי", yes: "כן|כן בבקשה|בסדר", no: "לא|לא תודה", end: "זה הכל|להתראות"),
        .init("hr", stop: "stani|stop|zaustavi|prekini|odustani", wait: "čekaj|pričekaj|trenutak", on: "nastavi", yes: "da|da molim|u redu", no: "ne|ne hvala", end: "to je sve|doviđenja"),
        .init("hu", stop: "állj|stop|hagyd abba|mégse|elég", wait: "várj|egy pillanat", on: "folytasd", yes: "igen|igen kérem|rendben", no: "nem|nem köszönöm", end: "ennyi|viszlát"),
        .init("id", stop: "berhenti|stop|batal|batalkan", wait: "tunggu|sebentar", on: "lanjutkan", yes: "ya|iya|silakan", no: "tidak|jangan", end: "itu saja|sampai jumpa"),
        .init("mr", stop: "थांबा|थांब|बंद करा|बंद कर|रद्द करा|स्टॉप", wait: "एक मिनिट", on: "चालू ठेवा|पुढे जा", yes: "हो|होय|ठीक आहे", no: "नाही|नको|राहू दे", end: "बस इतकंच"),
        .init("ms", stop: "berhenti|henti|stop|batal|batalkan", wait: "tunggu|sekejap", on: "teruskan", yes: "ya|ya sila", no: "tidak|jangan", end: "itu sahaja|selamat tinggal"),
        .init("nb", stop: "stopp|stans|avbryt|slutt", wait: "vent|vent litt|et øyeblikk", on: "fortsett", yes: "ja|ja takk|ja gjør det", no: "nei|nei takk", end: "det er alt|ha det"),
        .init("pa", stop: "ਰੁਕੋ|ਰੁਕ ਜਾਓ|ਬੰਦ ਕਰੋ|ਸਟਾਪ", wait: "ਇੱਕ ਮਿੰਟ|ਠਹਿਰੋ", on: "ਜਾਰੀ ਰੱਖੋ", yes: "ਹਾਂ|ਹਾਂ ਜੀ|ਠੀਕ ਹੈ", no: "ਨਹੀਂ|ਨਾ|ਰਹਿਣ ਦਿਓ", end: "ਬਸ ਇੰਨਾ ਹੀ"),
        .init("pl", stop: "stop|stój|zatrzymaj|zatrzymaj się|przestań|anuluj", wait: "czekaj|poczekaj|chwileczkę", on: "kontynuuj", yes: "tak|tak proszę|dobrze", no: "nie|nie dziękuję", end: "to wszystko|do widzenia"),
        .init("ro", stop: "stop|oprește|oprește-te|anulează|gata", wait: "așteaptă|o clipă|un moment", on: "continuă", yes: "da|da te rog|bine", no: "nu|nu mulțumesc", end: "asta e tot|la revedere"),
        .init("ru", stop: "стоп|остановись|остановитесь|хватит|отмена|отмени", wait: "подожди|подождите|минуту", on: "продолжай|продолжайте", yes: "да|да пожалуйста|хорошо", no: "нет|не надо", end: "это всё|это все|пока"),
        .init("sk", stop: "stop|stoj|zastav|prestaň|zruš|zrušiť", wait: "počkaj|počkajte|moment", on: "pokračuj|pokračujte", yes: "áno|áno prosím|dobre", no: "nie|nie ďakujem", end: "to je všetko|dovidenia"),
        .init("sv", stop: "stopp|stanna|sluta|avbryt", wait: "vänta|vänta lite|ett ögonblick", on: "fortsätt", yes: "ja|ja tack|ja gör det", no: "nej|nej tack", end: "det var allt|hej då"),
        .init("ta", stop: "நிறுத்து|நிறுத்துங்கள்|ஸ்டாப்", wait: "ஒரு நிமிடம்|இருங்கள்", on: "தொடரவும்|தொடருங்கள்", yes: "ஆம்|ஆமாம்", no: "இல்லை|வேண்டாம்", end: "அவ்வளவுதான்"),
        .init("te", stop: "ఆపు|ఆపండి|ఆగు|ఆగండి|స్టాప్", wait: "ఒక నిమిషం", on: "కొనసాగించండి", yes: "అవును|సరే", no: "కాదు|వద్దు", end: "అంతే"),
        .init("th", stop: "หยุด|หยุดเลย|ยกเลิก|พอแล้ว|สต็อป", wait: "รอก่อน|รอเดี๋ยว|เดี๋ยวก่อน", on: "ทำต่อ|ทำต่อเลย", yes: "ใช่|ตกลง|ได้เลย", no: "ไม่|ไม่ใช่|ไม่ต้อง", end: "แค่นี้|ลาก่อน"),
        .init("tr", stop: "dur|durdur|iptal|yeter", wait: "bekle|bir dakika", on: "devam et", yes: "evet|evet lütfen|tamam", no: "hayır|yapma", end: "bu kadar|hoşça kal"),
        .init("uk", stop: "стоп|зупинись|зупиніться|досить|скасуй|скасувати", wait: "зачекай|зачекайте|хвилинку", on: "продовжуй|продовжуйте", yes: "так|так будь ласка|добре", no: "ні|не треба", end: "це все|до побачення"),
        .init("ur", stop: "رکو|رک جاؤ|بند کرو|بس کرو", wait: "ایک منٹ|ٹھہرو", on: "جاری رکھو", yes: "ہاں|جی ہاں|ہاں جی|ٹھیک ہے", no: "نہیں|نہ|مت کرو|رہنے دو", end: "بس اتنا ہی"),
        .init("vi", stop: "dừng|dừng lại|hủy|thôi", wait: "chờ|chờ một chút|đợi đã", on: "tiếp tục", yes: "vâng|có|đồng ý", no: "không|không cần", end: "hết rồi|tạm biệt")]

    /// Those of the person's own languages, and the one listened for.
    static var own: [Tongue] { of(Words.codes) }
    static func of(_ codes: [String]) -> [Tongue] {
        let mine = Set(codes.map { String($0.lowercased().prefix { $0 != "-" && $0 != "_" }) }.map { $0 == "no" ? "nb" : $0 })
        return all.filter { mine.contains($0.code) }
    }
    static func has(_ said: String, _ list: KeyPath<Tongue, [String]>) -> Bool {
        let n = Talk.key(said)
        return !n.isEmpty && own.contains { $0[keyPath: list].contains { Talk.key($0) == n } }
    }
}
