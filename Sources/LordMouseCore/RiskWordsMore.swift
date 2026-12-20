import Foundation

/// More of what `RiskWords` goes by: other words for the same things, Gujarati, and commands of two words that stand apart.
extension RiskWords {
    static let more: [(String, [String])] = [
        ("send", ["મોકલો", "સેન્ડ કરો", "भेजो", "भेज दो"]),
        ("delete", ["ડિલીટ", "કાઢી નાખો", "કાઢી નાંખો"]),
        ("remove", ["દૂર કરો", "હટાવો", "हटाओ", "हटा दो"]),
        ("trash", ["ごみ箱", "रीसायकल बिन", "रीसाइकल बिन", "रीसाइकिल बिन", "पुनर्चक्रण बिन", "資源回收筒", "reciclagem", "ટ્રૅશ", "ટ્રેશ", "કચરાપેટી", "રિસાયકલ બિન", "રીસાયકલ બિન", "રિસાઇકલ બિન"]),
        ("erase", ["ભૂંસી નાખો", "मिटा दें", "मिटाओ", "मिटा दो"]),
        ("empty", ["leegmaken", "leeg maken", "ખાલી કરો"]),
        ("pay", ["ચુકવણી", "ચૂકવો", "પેમેન્ટ", "买单", "買單"]),
        ("buy", ["ખરીદો"]),
        ("order", ["ઓર્ડર કરો", "ઑર્ડર કરો", "ऑर्डर दें", "et commander", "je commande"]),
        ("checkout", ["ચેકઆઉટ"]),
        ("submit", ["સબમિટ", "જમા કરો"]),
        ("publish", ["પોસ્ટ કરો", "પ્રકાશિત કરો"]),
        ("reset", ["રીસેટ"]),
        ("sign out", ["સાઇન આઉટ", "લૉગ આઉટ", "લોગ આઉટ"]),
        ("quit", ["afsluiten", "끝내기", "बाहर निकलें", "બંધ કરો", "બહાર નીકળો"]),
        ("shut down", ["電源を切る", "arresta il sistema", "シャットダウン", "शट डाउन", "શટ ડાઉન", "શટડાઉન"]),
        ("restart", ["पुनः प्रारंभ करें", "पुनरारंभ करें", "રીસ્ટાર્ટ", "ફરી શરૂ કરો", "પુનઃપ્રારંભ કરો"]),
        ("uninstall", ["स्थापना रद्द करें", "installatie ongedaan maken", "de-installeren", "deïnstalleren", "અનઇન્સ્ટૉલ", "અનઇન્સ્ટોલ"]),
        ("transfer", ["ટ્રાન્સફર કરો", "振り込む", "振り込み"]),
        ("subscribe", ["સબ્સ્ક્રાઇબ"]),
        ("unsubscribe", ["અનસબ્સ્ક્રાઇબ", "se désinscrire", "désinscrire", "désinscription", "uitschrijven", "annulla abbonamento", "annulla l’abbonamento", "解約", "해지하기", "탈퇴", "解约", "सदस्यता रद्द करें"]),
        ("block", ["બ્લૉક કરો", "બ્લોક કરો", "અવરોધિત કરો"]),
        ("merge", ["મર્જ કરો"]),
        ("discard", ["કાઢી મૂકો"]),
        ("dont save", ["सहेजें नहीं", "不要儲存", "સાચવશો નહીં", "સાચવો નહીં", "સેવ ન કરો"]),
        ("disable", ["અક્ષમ કરો"]),
        ("replace", ["સાથે બદલો", "બધા બદલો", "બધું બદલો"]),
        ("overwrite", ["ઓવરરાઇટ"]),
        ("confirm", ["પુષ્ટિ કરો", "કન્ફર્મ કરો"]),
        ("donate", ["દાન કરો"]),
        ("format", ["ફોર્મેટ કરો", "ફૉર્મેટ કરો"]),
        ("share", ["શેર કરો"]),
        ("junk", ["સ્પામ"]),
        ("reply all", ["બધાને જવાબ આપો"]),
        ("approve", ["મંજૂર કરો"]),
        ("book now", ["બુક કરો"]),
        ("reject", ["નકારો", "નામંજૂર કરો", "અસ્વીકાર કરો"]),
        ("accept", ["સ્વીકારો", "સ્વીકાર કરો"]),
        ("allow", ["મંજૂરી આપો", "પરવાનગી આપો"]),
        ("install", ["ઇન્સ્ટૉલ", "ઇન્સ્ટોલ", "et installer"]),
        ("forget", ["ભૂલી જાઓ"]),
        ("upgrade", ["અપગ્રેડ કરો"]),
        ("invite", ["આમંત્રિત કરો"]),
        ("call", ["કૉલ કરો", "કોલ કરો"]),
    ]

    /// Two words that together say it, wherever they stand: "Bestellung jetzt aufgeben", "Completa il tuo ordine". Alone the first is
    /// harmless ("Bestellungen", "Mis pedidos"), and so is the second.
    static let pairs: [(reason: String, first: [String], second: [String])] = [
        ("order", ["bestellung", "bestelling", "pedido", "ordine", "commande", "orden"],
            ["aufgeben", "abschließen", "absenden", "abschicken", "bestätigen", "plaatsen", "plaats", "afronden", "bevestigen", "hacer", "haz", "realizar", "realiza", "tramitar", "finalizar", "completar", "completa", "confirmar", "enviar", "concluir", "fazer", "fechar", "completare", "conferma", "invia", "effettua", "concludi", "passer", "passez", "finaliser", "terminer", "valider", "confirmer"]),
        ("buy", ["kauf", "einkauf", "acquisto", "compra", "achat", "aankoop"],
            ["abschließen", "bestätigen", "completa", "concludi", "conferma", "finalizar", "completar", "concluir", "confirmar", "finaliser", "terminer", "confirmer", "valider", "afronden", "voltooien", "bevestigen"]),
        ("pay", ["zahlung", "pago", "pagamento", "paiement", "betaling", "pix"],
            ["abschließen", "ausführen", "senden", "bestätigen", "vornehmen", "tätigen", "hacer", "realizar", "efectuar", "completar", "confirmar", "enviar", "fazer", "efetuar", "concluir", "finalizar", "completa", "conferma", "effettua", "esegui", "concludi", "effectuer", "faire", "finaliser", "terminer", "confirmer", "valider", "doen", "uitvoeren", "afronden", "voltooien", "bevestigen"]),
        ("transfer", ["überweisung", "transferencia", "transferência", "bonifico", "virement", "overschrijving", "overboeking"],
            ["ausführen", "senden", "abschließen", "bestätigen", "tätigen", "hacer", "realizar", "efectuar", "enviar", "confirmar", "fazer", "efetuar", "concluir", "effettua", "fai", "esegui", "conferma", "invia", "faire", "effectuer", "confirmer", "valider", "doen", "uitvoeren", "bevestigen"]),
        ("subscribe", ["abo", "abonnement", "suscripción", "assinatura", "abbonamento"],
            ["abschließen", "starten", "afsluiten", "nemen", "iniciar", "contratar", "confirmar", "attiva", "sottoscrivi", "souscrire", "prendre", "démarrer"]),
        ("unsubscribe", ["abo", "abonnement", "mitgliedschaft", "suscripción", "assinatura", "abbonamento", "iscrizione"],
            ["kündigen", "beenden", "opzeggen", "stopzetten", "cancelar", "anular", "annulla", "disdici", "résilier", "annuler"]),
    ]

    /// French words that English has too: the reason, and the English words that make it the name of a thing when they stand right
    /// before it or right after it, as in "Total Commander" and "Installer log".
    static let englishToo: [(word: String, reason: String, before: Set<String>, after: Set<String>)] = [
        ("commander", "order", ["total", "norton", "midnight", "double", "free", "file", "multi", "unreal", "wing", "star", "the"], ["shepard", "keen", "one", "in"]),
        ("installer", "install", ["download", "windows", "mac", "app", "package", "software", "driver", "update", "module", "web", "offline", "online", "the", "run", "msi", "setup", "store"],
            ["log", "logs", "file", "files", "settings", "options", "package", "packages", "version", "exe", "service"]),
    ]

    /// These end a program, lock the computer or switch to somebody else. Only as the whole name: "Finalizar tarea" is also in a list of things to do.
    static let ends: [String] = [
        "prozess beenden", "finalizar proceso", "finalizar processo", "terminar processo", "fin de processus", "termina processo", "proces beëindigen", "プロセスの終了", "プロセスを終了",
        "프로세스 끝내기", "结束进程", "結束處理程序", "प्रक्रिया समाप्त करें", "task beenden", "finalizar tarea", "finalizar tarefa", "terminar tarefa", "fin de tâche", "termina attività",
        "taak beëindigen", "タスクの終了", "タスクを終了", "작업 끝내기", "结束任务", "結束工作", "कार्य समाप्त करें", "કાર્ય સમાપ્ત કરો", "pc sperren", "computer sperren", "bloquear equipo",
        "blocca computer", "blocca pc", "computer vergrendelen", "pc vergrendelen", "scherm vergrendelen", "bloquear computador", "bloquear ecrã", "સ્ક્રીન લૉક કરો",
        "स्क्रीन लॉक", "benutzer wechseln", "cambiar de usuario", "cambiar usuario", "changer d'utilisateur", "cambia utente", "andere gebruiker", "van gebruiker wisselen",
        "trocar usuário", "mudar de utilizador", "ユーザーの切り替え", "사용자 전환", "切换用户", "切換使用者", "उपयोगकर्ता स्विच करें",
        "sperren", "verrouiller", "vergrendelen", "ロック", "잠금", "锁定", "鎖定", "लॉक करें", "लॉक", "લૉક કરો", "લૉક"
    ]
}
