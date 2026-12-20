import Foundation

/// The words on buttons that send, delete, pay, quit and so on, in the other languages LordMouse speaks and in
/// Traditional Chinese. `Risk.words` holds the English ones. Every list is checked whatever language the Mac is in,
/// because an app or a website can be in any of them. Plain rules on purpose: a model never decides this.
///
/// Where one word means two things ("关闭" is both Close and Turn Off), it counts as the riskier one: a question too
/// many costs a second, a missing one can cost an email.
enum RiskWords {
    /// The English reason, and the words that mean it. The reason decides whether it asks even at "Never, except …".
    static let list: [(String, [String])] = [
        ("send", ["senden", "absenden", "abschicken", "verschicken", "enviar", "envoyer", "invia", "inviare", "verstuur", "versturen", "verzend", "verzenden", "stuur",
                  "भेजें", "भेजे", "भेज दें", "送信", "보내기", "전송", "发送", "發送", "傳送", "寄出", "envía", "envoyez", "envie", "送る", "보내겠", "寄送"]),
        ("delete", ["löschen", "eliminar", "borrar", "suprimir", "supprimer", "elimina", "eliminare", "cancella", "verwijder", "verwijderen", "apagar", "excluir",
                    "डिलीट", "हटाएँ", "हटाए", "削除", "삭제", "删除", "刪除", "lösche", "borra", "supprimez", "cancellare", "apague", "apaga", "exclua"]),
        ("remove", ["entfernen", "quitar", "retirer", "éliminer", "rimuovi", "remover", "हटा दें", "取り除く", "제거", "移除", "rimuovere", "remova", "を解除", "から解除", "निकालें"]),
        ("trash", ["papierkorb", "papelera", "corbeille", "poubelle", "cestino", "prullenmand", "prullenbak", "lixo", "lixeira", "रद्दी", "ट्रैश", "ゴミ箱", "휴지통", "废纸篓", "回收站", "垃圾桶", "垃圾箱", "丟到垃圾桶"]),
        ("erase", ["endgültig löschen", "effacer", "inizializza", "wis", "wissen", "मिटाएँ", "消去", "지우기", "抹掉", "擦除", "清除", "effacez", "inizializzare"]),
        ("empty", ["leeren", "entleeren", "vaciar", "vider", "svuota", "legen", "esvaziar", "ख़ाली करें", "空にする", "비우기", "清空", "清倒", "倒空", "leeg prullenmand", "leeg de prullenmand", "leeg prullenbak", "videz", "svuotare", "esvazie"]),
        ("pay", ["bezahlen", "jetzt zahlen", "pagar", "payer", "régler", "paga", "paga ora", "procedi al pagamento", "betaal", "betalen", "भुगतान", "पेमेंट", "支払", "결제", "지불", "支付", "付款", "缴费", "繳費", "payez", "pagare", "pague", "effettua pagamento"]),
        ("buy", ["kaufen", "kauf abschließen", "comprar", "acheter", "acquista", "acquistare", "compra", "compra ora", "koop", "kopen", "ख़रीदें", "購入", "買う", "구입", "구매", "购买", "購買", "买下", "achetez", "compre"]),
        ("order", ["bestellen", "kostenpflichtig bestellen", "hacer pedido", "realizar pedido", "tramitar pedido", "pedir", "passer commande", "passer la commande", "valider la commande",
                   "ordina", "effettua ordine", "concludi ordine", "bestel", "plaats bestelling", "fazer pedido", "finalizar pedido", "fechar pedido", "encomendar", "ऑर्डर करें", "注文", "주문", "下单", "下單", "提交订单", "commandez", "ordinare"]),
        ("checkout", ["zur kasse", "zur kasse gehen", "finalizar compra", "finaliser la commande", "vai alla cassa", "afrekenen", "चेकआउट", "レジに進む", "结算", "结账", "結帳", "結賬"]),
        ("submit", ["einreichen", "übermitteln", "soumettre", "indienen", "dien in", "सबमिट", "जमा करें", "दर्ज करें", "提出", "제출", "提交", "送出"]),
        ("publish", ["veröffentlichen", "posten", "publicar", "publier", "pubblica", "publiceer", "publiceren", "postar", "पोस्ट करें", "प्रकाशित करें", "投稿", "게시", "발행", "发布", "發佈", "發布", "发表", "發表", "publiez", "pubblicare", "publique", "を公開", "公開する"]),
        ("reset", ["zurücksetzen", "restablecer", "réinitialiser", "ripristina", "reimposta", "azzera", "stel opnieuw in", "opnieuw instellen", "redefinir", "zerar", "रीसेट", "リセット", "재설정", "초기화", "重置", "复位", "還原", "还原", "重設", "restablece", "réinitialisez", "ripristinare", "reimpostare", "azzerare", "redefina", "デフォルトに戻す"]),
        ("sign out", ["abmelden", "ausloggen", "cerrar sesión", "déconnexion", "se déconnecter", "fermer la session", "logout", "disconnetti", "log uit", "uitloggen", "afmelden", "meld af",
                      "finalizar sessão", "encerrar sessão", "साइन आउट", "लॉग आउट", "サインアウト", "ログアウト", "로그아웃", "退出登录", "注销", "登出", "cerrar la sesión", "finalizar a sessão", "esegui il logout"]),
        ("quit", ["beenden", "salir", "quitter", "esci", "encerrar", "sair", "बंद करें", "終了", "종료", "退出", "結束", "quittez", "uscire"]),
        ("shut down", ["ausschalten", "herunterfahren", "apagar equipo", "éteindre", "spegni", "zet uit", "desligar", "शटडाउन", "システム終了", "시스템 종료", "关机", "關機", "éteignez", "spegnere"]),
        ("restart", ["neustart", "neu starten", "reiniciar", "redémarrer", "riavvia", "herstart", "herstarten", "opnieuw opstarten", "रीस्टार्ट", "再起動", "재시동", "재시작", "다시 시작", "重启", "重新启动", "重新開機", "重新啟動", "redémarrez", "riavviare", "reinicie"]),
        ("uninstall", ["deinstallieren", "desinstalar", "désinstaller", "disinstalla", "verwijder installatie", "अनइंस्टॉल", "アンインストール", "설치 제거", "卸载", "解除安裝", "désinstallez", "disinstallare"]),
        ("transfer", ["überweisen", "transferir", "transférer", "effectuer le virement", "trasferisci", "overmaken", "maak over", "ट्रांसफ़र करें", "振込", "送金", "송금", "이체", "转账", "轉帳", "轉賬", "汇款", "匯款", "transférez", "trasferire"]),
        ("subscribe", ["abonnieren", "suscribirse", "suscribirme", "suscribirte", "s’abonner", "je m’abonne", "iscriviti", "abbonati", "abonneer", "abonneren", "assinar", "inscrever-se", "सब्सक्राइब", "サブスクリプションに登録", "定期購読", "チャンネル登録", "구독", "订阅", "訂閱", "suscríbete", "abonnez-vous", "assine"]),
        ("unsubscribe", ["abo beenden", "abo kündigen", "kündigen", "abbestellen", "anular suscripción", "cancelar suscripción", "darse de baja", "se désabonner", "désabonner", "résilier",
                         "annulla iscrizione", "disiscriviti", "disdici", "meld me af", "zeg abonnement op", "opzeggen", "cancelar assinatura", "cancelar inscrição", "अनसब्सक्राइब", "登録解除", "退会", "取消订阅", "退订", "取消訂閱", "anular la suscripción"]),
        ("block", ["blockieren", "bloquear", "bloquer", "blocca", "blokkeer", "blokkeren", "ब्लॉक करें", "ブロック", "차단", "屏蔽", "阻止", "拉黑", "封鎖", "bloquez", "bloccare", "阻断"]),
        ("merge", ["zusammenführen", "fusionar", "fusionner", "unisci", "voeg samen", "samenvoegen", "combinar", "mesclar", "मर्ज", "मिलाएँ", "結合", "マージ", "병합", "合并", "合併", "unire"]),
        ("discard", ["verwerfen", "descartar", "abandonner les modifications", "ignorer les modifications", "scarta", "ख़ारिज करें", "破棄", "폐기", "放弃", "丢弃", "捨棄", "annuler les modifications", "annuler la modification", "annullare le modifiche", "annulla modifiche", "ignorar alterações"]),
        ("dont save", ["nicht sichern", "nicht speichern", "no guardar", "ne pas enregistrer", "non salvare", "bewaar niet", "niet bewaren", "niet opslaan", "não salvar", "não guardar", "न सहेजें", "सेव न करें", "保存しない", "저장하지 않음", "저장 안 함", "不保存", "不存储", "不儲存"]),
        ("close all", ["alle schließen", "cerrar todo", "cerrar todas", "tout fermer", "chiudi tutto", "chiudi tutte", "sluit alle", "sluit alles", "fechar todas", "fechar tudo", "सभी बंद करें", "すべて閉じる", "すべてを閉じる", "모두 닫기", "全部关闭", "关闭全部", "全部關閉"]),
        ("disable", ["deaktivieren", "desactivar", "désactiver", "disattiva", "disabilita", "schakel uit", "uitschakelen", "desativar", "अक्षम करें", "オフにする", "無効にする", "끄기", "비활성화", "关闭", "关掉", "停用", "禁用", "關閉", "關掉", "desactiva", "désactivez", "disattivare", "disabilitare", "desative", "無効にし", "無効する", "オフにし", "끄겠"]),
        ("revert", ["zurück zur letzten version", "änderungen verwerfen", "restaurar", "revertir", "revenir à", "vorige versie", "reverter", "रिवर्ट", "バージョンを戻す", "복귀", "되돌리기", "复原", "回復", "zurück zum original", "revenir à l’original", "変更を元に戻す", "オリジナルに戻す"]),
        ("replace", ["ersetzen", "reemplazar", "sustituir", "remplacer", "sostituisci", "vervang", "vervangen", "substituir", "置き換え", "置換", "대치", "바꾸기", "替换", "取代", "remplacez", "sostituire", "substitua", "से बदलें", "सभी को बदलें", "सभी बदलें"]),
        ("overwrite", ["überschreiben", "sobrescribir", "écraser", "sovrascrivi", "overschrijf", "overschrijven", "sobrescrever", "ओवरराइट", "上書き", "덮어쓰기", "覆盖", "覆寫", "sovrascrivere", "덮어쓰겠"]),
        ("confirm", ["bestätigen", "confirmar", "confirmer", "valider", "conferma", "bevestig", "bevestigen", "पुष्टि करें", "确认", "確認する", "confirma", "confirmez", "confermare", "confirme"]),
        ("donate", ["spenden", "donar", "faire un don", "dona", "dona ora", "doneer", "doneren", "doar", "दान करें", "寄付", "기부", "捐款", "捐赠", "捐贈"]),
        ("withdraw", ["abheben", "auszahlen", "retirar", "preleva", "sacar", "引き出す", "出金", "인출", "출금", "提现", "取款", "提款"]),
        ("format", ["formatieren", "formatear", "formater", "formatta", "formatteer", "formatteren", "formatar", "फ़ॉर्मैट करें", "初期化", "フォーマット", "포맷", "格式化", "formattare"]),
        ("share", ["teilen", "freigeben", "compartir", "partager", "condividi", "deel", "delen", "compartilhar", "partilhar", "शेयर करें", "分享", "comparte", "partagez", "condividere", "compartilhe", "を共有", "共有する", "공유하기"]),
        ("junk", ["werbung", "als spam markieren", "als spam melden", "in spam bewegen", "spam melden", "no deseado", "marcar como spam", "indésirable", "indésirables", "indesiderati", "indesiderata", "verplaats naar spam", "markeer als spam",
                  "mover para spam", "जंक", "स्पैम", "迷惑メール", "정크", "스팸", "垃圾邮件", "垃圾郵件"]),
        ("reply all", ["allen antworten", "responder a todos", "répondre à tous", "rispondi a tutti", "antwoord allen", "allen beantwoorden", "सभी को जवाब दें", "全員に返信", "모두 답장", "모두에게 답장", "전체 답장", "回复所有人", "回复全部", "全部回复", "全部回覆", "回覆所有人"]),
        ("approve", ["genehmigen", "aprobar", "approuver", "approva", "keur goed", "goedkeuren", "aprovar", "स्वीकृत करें", "承認", "승인", "批准", "核准", "अनुमोदित करें", "approuvez", "approvare"]),
        ("book now", ["jetzt buchen", "buchen", "reservieren", "reservar", "réserver", "prenota", "prenota ora", "boek nu", "nu boeken", "reserveer", "reserveren", "बुक करें", "予約", "예약", "预订", "预约", "預訂", "預約"]),
        ("reject", ["ablehnen", "rechazar", "refuser", "rejeter", "rifiuta", "weiger", "weigeren", "sla af", "recusar", "rejeitar", "अस्वीकार करें", "拒否", "辞退", "거절", "거부", "拒绝", "拒絕", "rifiutare", "निरस्त करें", "不参加"]),
        ("accept", ["annehmen", "akzeptieren", "zustimmen", "aceptar", "accepter", "accetta", "accepteer", "accepteren", "aceitar", "स्वीकार करें", "受け入れる", "同意する", "수락", "동의", "接受", "同意", "accettare", "acceptez", "承諾"]),
        ("allow", ["zulassen", "erlauben", "permitir", "autoriser", "consenti", "permetti", "sta toe", "toestaan", "अनुमति दें", "許可", "허용", "允许", "允許", "permite", "autorisez", "consentire", "permita"]),
        ("install", ["installieren", "instalar", "installa", "installeer", "installeren", "इंस्टॉल", "インストール", "설치", "安装", "安裝", "instala", "installez", "installare", "instale"]),
        ("forget", ["netzwerk ignorieren", "gerät ignorieren", "olvidar", "omitir esta red", "omitir dispositivo", "oublier", "dimentica", "vergeet", "esquecer", "याद न रखें", "忽略此网络", "忽略此设备", "忘记", "忘記", "भूल जाएँ", "dimenticare"]),
        ("clear", ["limpiar historial", "limpiar el historial", "limpiar todo", "limpar histórico", "limpar o histórico", "limpar tudo", "limpar dados de navegação", "इतिहास साफ़ करें", "सभी साफ़ करें", "सब साफ़ करें", "すべてクリア", "履歴をクリア"]),
        ("deactivate", ["konto schließen", "cerrar cuenta", "fermer le compte", "chiudi account", "sluit account", "deactiveer", "deactiveren", "encerrar conta", "निष्क्रिय करें", "डीऐक्टिवेट", "アカウントを停止", "利用解除", "계정 해지", "注销账户", "注销账号"]),
        ("free trial", ["kostenlos testen", "gratis testen", "probeabo starten", "testphase starten", "testzeitraum starten", "prueba gratis", "prueba gratuita", "essai gratuit", "essayer gratuitement", "prova gratuita", "prova gratis",
                        "gratis proberen", "gratis uitproberen", "start proefperiode", "gratis proefperiode", "teste gratuito", "teste grátis", "avaliação gratuita", "testar grátis", "मुफ़्त ट्रायल", "फ़्री ट्रायल", "निःशुल्क ट्रायल", "無料トライアル", "無料体験", "無料で試す", "無料でお試し",
                        "무료 체험", "무료 평가판", "무료로 체험", "免费试用", "开始试用", "免費試用", "開始試用"]),
        ("upgrade", ["upgraden", "mejorar plan", "mejorar el plan", "pasar a premium", "hazte premium", "passer à la version supérieure", "passer au forfait supérieur", "passer à premium", "fai l’upgrade", "esegui l’upgrade", "effettua l’upgrade", "passa a premium",
                     "fazer upgrade", "fazer o upgrade", "अपग्रेड करें", "アップグレード", "업그레이드", "升级", "升級"]),
        ("place bid", ["gebot abgeben", "jetzt bieten", "mitbieten", "pujar", "hacer una puja", "enchérir", "placer une enchère", "faire une enchère", "fai un’offerta", "plaats bod", "bod plaatsen", "doe een bod", "bied nu", "dar lance", "fazer lance", "बोली लगाएँ", "入札", "입찰", "出价", "出價", "竞价"]),
        ("repost", ["reposten", "repostear", "republicar", "retuitear", "republier", "reposter", "retweeter", "ripubblica", "herplaatsen", "repostar", "रीपोस्ट", "リポスト", "リツイート", "리포스트", "리트윗", "转帖", "轉帖"]),
        ("invite", ["einladen", "invitar", "inviter", "invita", "uitnodigen", "convidar", "आमंत्रित करें", "न्योता भेजें", "招待", "초대", "邀请", "邀請"]),
        ("call", ["anrufen", "videoanruf starten", "llamar", "videollamada", "appeler", "appel vidéo", "कॉल करें", "videochiama", "videochiamata", "電話をかける", "電話する", "発信", "通話を開始", "音声通話", "ビデオ通話", "전화 걸기", "전화하기", "통화하기", "통화 시작", "음성 통화", "영상 통화",
                  "bellen", "bel nu", "bel terug", "videogesprek starten", "ligar para", "telefonar", "chamada de voz", "chamada de vídeo", "呼叫", "拨打", "打电话", "语音通话", "视频通话", "開始通話", "撥打", "打電話", "語音通話", "視訊通話"]),
        ("go live", ["live gehen", "livestream starten", "transmitir en vivo", "transmitir en directo", "emitir en directo", "iniciar directo", "passer en direct", "lancer le direct", "démarrer le direct", "vai in diretta", "vai live", "trasmetti in diretta", "avvia diretta",
                     "ga live", "live gaan", "transmitir ao vivo", "entrar ao vivo", "iniciar transmissão ao vivo", "लाइव जाएँ", "लाइव हों", "लाइव स्ट्रीम शुरू करें", "ライブ配信を開始", "ライブ配信する", "라이브 시작", "라이브 방송 시작", "방송 시작", "开始直播", "開始直播", "开直播"]),
    ]

    /// Words that only count when they are the whole name, because inside a longer one they usually mean something else:
    /// "Zahlen" is Pay and also Numbers, "共有フォルダ" is just a shared folder.
    static let whole: [String: String] = ["zahlen": "pay", "確認": "confirm", "共有": "share", "공유": "share", "共享": "share", "公開": "publish",
                                          "bieten": "place bid", "bieden": "place bid", "ligar": "call", "通話": "call", "통화": "call", "通话": "call", "anruf": "call", "appel": "call"]

    /// Dutch splits its commands around the thing they act on: "Schakel wifi uit" turns Wi-Fi off.
    static let split: [(first: String, last: String, reason: String)] = [("schakel", "uit", "disable"), ("zet", "uit", "disable"), ("sta", "toe", "allow"), ("keur", "goed", "approve"),
        ("voeg", "samen", "merge"), ("bewaar", "niet", "dont save"), ("log", "uit", "sign out"), ("meld", "af", "sign out"), ("stel", "opnieuw in", "reset"), ("zeg", "op", "unsubscribe"), ("maak", "ongedaan", "discard"), ("maak", "leeg", "empty"), ("geef", "toegang", "allow"), ("nodig", "uit", "invite")]

    /// Closing a window or a tab: one of the first with one of the second. "Schließen" on its own isn't here, like "Close".
    static let closing = ["schließen", "cerrar", "fermer", "chiudi", "chiudere", "sluit", "sluiten", "fechar", "बंद करें", "閉じる", "닫기", "关闭", "关掉", "關閉", "બંધ કરો"].map(spell)
    static let closable = ["fenster", "tab", "tabs", "ventana", "ventanas", "pestaña", "pestañas", "fenêtre", "fenêtres", "onglet", "onglets", "finestra", "finestre", "pannello", "pannelli", "scheda", "schede", "venster", "vensters",
                           "tabblad", "tabbladen", "janela", "janelas", "aba", "abas", "guia", "guias", "विंडो", "टैब", "ウインドウ", "ウィンドウ", "タブ", "윈도우", "창", "탭", "窗口", "标签页", "标签", "視窗", "標籤頁", "分頁", "વિન્ડો", "વિંડો", "ટૅબ", "ટેબ"].map(spell)

    /// LordMouse never does these at all: locking the screen, forcing an app to quit, logging the person out of the Mac.
    static let never = ["sofort beenden", "bildschirm sperren", "forzar salida", "bloquear pantalla", "forcer à quitter", "verrouiller l’écran", "uscita forzata", "blocca schermo",
                        "forceer stop", "vergrendel scherm", "forçar encerrar", "bloquear tela", "जबरन बंद करें", "स्क्रीन लॉक करें", "強制終了", "画面をロック", "강제 종료", "화면 잠금", "화면 잠그기",
                        "强制退出", "锁定屏幕", "锁屏", "強制結束", "鎖定螢幕"]

    /// Names that hold one of the words above without doing it: "Sent", "Recently Deleted", "Export", "Sort by".
    static let harmless = ["送信済み", "送信済", "送信元", "送信者", "送信日時", "最近削除した項目", "最近削除した", "削除済み", "購入済み", "購入履歴", "インストール済み", "共有アルバム", "終了日", "終了時", "予約語", "投稿者", "公開日", "非公開", "プリセット", "送信日",
                           "내보내기", "최근 삭제된 항목", "최근 삭제된", "삭제된", "공유됨", "설치됨", "설치된", "차단된", "구독 관리", "구입한", "구독자", "종료일", "종료 시간",
                           "已发送", "已傳送", "发送者", "发送时间", "最近删除", "最近刪除", "已删除", "已刪除", "已安装", "已安裝", "已购买", "已共享", "共享相簿", "共享文件夹", "共享图库", "共享资料库", "共享日历", "已关闭", "已退出", "发布者", "发布日期", "发布时间", "发送日期", "已移除", "已阻止", "已删", "管理订阅",
                           "招待状", "招待制", "招待コード", "招待済み", "発信者", "発信履歴", "発信元", "초대장", "초대됨", "초대받은", "邀请函", "已邀请", "受邀", "邀请码", "邀請函", "已邀請", "邀請碼", "呼叫中心", "呼叫记录", "呼叫转移",
                           "ordina per", "ordina elementi per"]

    // The lists are put in the same spelling as a label, once. Chinese, Japanese and Korean don't put spaces around words,
    // so there a word counts wherever it stands. In the other languages it has to be the whole word.
    private static let spaced: [String: String] = Dictionary((list + more).flatMap { r in r.1.filter { !isJoined($0) }.map { (spell($0), r.0) } }, uniquingKeysWith: { a, _ in a })
    private static let joined: [(word: String, reason: String)] = (list + more).flatMap { r in r.1.filter(isJoined).map { (spell($0), r.0) } }.sorted { $0.0.count > $1.0.count }
    private static let neverSpaced = Set(never.filter { !isJoined($0) }.map(spell)), neverJoined = never.filter(isJoined).map(spell)
    private static let pairWords = pairs.map { ($0.reason, $0.first.map(spell), $0.second.map(spell)) }, endWords = Set(ends.map(spell))
    private static let harmlessWords = harmless.map(spell).sorted { $0.count > $1.count }
    private static let longest = (Array(spaced.keys) + Array(neverSpaced)).map { $0.split(separator: " ").count }.max() ?? 1

    /// Why this name needs a yes first, as the English word, or nil. Money wins, then what reaches others, then closing and quitting (`Policy.weightiest`);
    /// after that the longest word wins.
    static func reason(_ label: String) -> String? {
        let l = cleared(label), name = l.trimmingCharacters(in: .whitespaces)
        func has(_ list: [String]) -> Bool { list.contains { isJoined($0) ? l.contains($0) : (" " + l + " ").contains(" " + $0 + " ") } }
        let hits = found(l) + pairWords.filter { has($0.1) && has($0.2) }.map(\.0)
        if endWords.contains(name) { return "end task" }
        if has(closing), has(closable), !hits.contains(where: { Policy.paying.contains($0) || Policy.reaching.contains($0) || Policy.ending.contains($0) }) { return "close window" }
        return Policy.weightiest(hits) ?? whole[name]
            ?? split.first { l.hasPrefix($0.first + " ") && (l + " ").contains(" " + $0.last + " ") }?.reason
            // Sharing something comes last in Korean and Japanese ("위치 공유") and first in Chinese ("共享位置").
            ?? (l.hasSuffix("공유") || l.hasSuffix("共有") || l.hasPrefix("共享") ? "share" : nil)
    }
    /// Every reason a word in the name gives, with the longest word first.
    private static func found(_ l: String) -> [String] {
        let words = l.split(separator: " ").map(String.init)
        let french = englishToo.filter { e in words.indices.contains { i in words[i] == e.word && !(i > 0 && e.before.contains(words[i - 1])) && !(i + 1 < words.count && e.after.contains(words[i + 1])) } }
        return (isJoined(l) ? joined.filter { l.contains($0.word) }.map(\.reason) : []) + runs(l).compactMap { spaced[$0] } + french.map(\.reason)
    }
    /// Whether it signs somebody out, whatever else it says: in "退出登录" there is a word for quitting too.
    static func signsOut(_ label: String) -> Bool {
        let n = " " + Language.norm(label) + " "
        return [" log out ", " logout ", " sign out "].contains(where: n.contains) || found(cleared(label)).contains("sign out")
    }
    static func isNever(_ label: String) -> Bool {
        let l = cleared(label)
        return runs(l).contains(where: neverSpaced.contains) || (isJoined(l) && neverJoined.contains(where: l.contains))
    }

    private static func cleared(_ label: String) -> String {
        var l = spell(label)
        for h in harmlessWords where l.contains(h) { l = l.replacingOccurrences(of: h, with: " ") }
        return l
    }
    /// Every run of whole words in the label, longest first.
    private static func runs(_ l: String) -> [String] {
        let w = l.split(separator: " ")
        return stride(from: min(longest, w.count), to: 0, by: -1).flatMap { n in (0...(w.count - n)).map { w[$0..<($0 + n)].joined(separator: " ") } }
    }
    /// Written without spaces between words.
    static func isJoined(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7A3).contains($0.value) }
    }
    /// One spelling for accents ("REINITIALISER" is "réinitialiser") and for the two ways Hindi is typed ("ख़रीदें", "खरीदें").
    static func spell(_ s: String) -> String {
        let n = Language.norm(s)
        guard !isJoined(n), !n.allSatisfy(\.isASCII) else { return n }
        var out = String.UnicodeScalarView()
        for u in n.decomposedStringWithCanonicalMapping.unicodeScalars {
            if (0x300...0x36F).contains(u.value) || u.value == 0x93C { continue }
            if u.value == 0xDF { out.append("s"); out.append("s"); continue }      // "SCHLIESSEN" is "schließen"
            out.append(u.value == 0x901 ? "\u{902}" : u)
        }
        return String(out)
    }
}
