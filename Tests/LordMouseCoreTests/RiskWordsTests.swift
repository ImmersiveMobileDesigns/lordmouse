import Testing
@testable import LordMouseCore

private func b(_ l: String, _ role: String = "Button") -> Control { Control(role: role, label: l) }
private func why(_ l: String, _ role: String = "Button") -> String? { Risk.reason(b(l, role), request: "x") }

/// Sending, deleting, paying and quitting ask first in every language LordMouse speaks, not only in English.
@Test func asksInEveryLanguage() {
    let labels: [String: [String]] = [
        "send": ["Senden", "Enviar", "Envoyer", "भेजें", "Invia", "送信", "보내기", "Verstuur", "发送"],
        "delete": ["Löschen", "Eliminar", "Supprimer", "डिलीट करें", "Elimina", "削除", "삭제", "Verwijder", "Apagar", "删除"],
        "pay": ["Jetzt bezahlen", "Pagar ahora", "Payer", "भुगतान करें", "Paga", "支払う", "결제하기", "Betalen", "Pagar", "立即支付"],
        "quit": ["Mail beenden", "Salir de Mail", "Quitter Mail", "मेल बंद करें", "Esci da Mail", "メールを終了", "Mail 종료", "Encerrar Mail", "退出邮件"],
        "empty": ["Papierkorb leeren", "Vaciar papelera", "Vider la corbeille", "Svuota Cestino", "ゴミ箱を空にする", "휴지통 비우기", "Leeg prullenmand", "Esvaziar Lixo", "清倒废纸篓"],
        "dont save": ["Nicht sichern", "No guardar", "Ne pas enregistrer", "न सहेजें", "Non salvare", "保存しない", "저장 안 함", "Bewaar niet", "Não Salvar", "不保存"],
        "buy": ["Jetzt kaufen", "Comprar ahora", "Acheter", "अभी ख़रीदें", "Acquista", "今すぐ購入", "바로 구매", "Koop nu", "Comprar", "立即购买"],
        "restart": ["Neustart …", "再起動…"],
    ]
    for (reason, all) in labels { for l in all { let r = why(l); #expect(r == reason, "\(l): \(r ?? "doesn't ask")") } }
    #expect(why("Abo beenden") == "quit")      // unsubscribe and quit: the one that always asks wins
    #expect(why("Mail > Stop Mail", "MenuItem") == "quit" && why("Stop") == nil)      // Dutch for Quit; Stop on its own is a player button
    #expect(why("Schakel wifi uit") == "disable" && why("Schakel in") == nil)
}
/// Paying and quitting ask even at "Never, except paying, quitting and closing", so their reasons have to be the English ones.
@Test func everyReasonIsKnown() {
    for reason in (RiskWords.list + RiskWords.more).map(\.0) + RiskWords.pairs.map(\.reason) + RiskWords.englishToo.map(\.reason) + RiskWords.whole.values + RiskWords.split.map(\.reason) { #expect(Risk.reasons.contains(reason), "\(reason)") }
    for w in Policy.paying.union(Policy.ending) { #expect(Risk.reasons.contains(w), "\(w)") }
    for w in Risk.reasons where Policy.paying.union(Policy.ending).contains(w) && !["check out", "purchase", "close window", "end task"].contains(w) { #expect(RiskWords.list.contains { $0.0 == w }, "no other language has \(w)") }      // closing has a rule of its own, tested below
}
@Test func accentsAndCapitalsDontMatter() {
    for l in ["LÖSCHEN", "REINITIALISER", "Réinitialiser", "ALLE SCHLIESSEN", "Alle schließen", "S’abonner", "S'abonner", "खरीदें", "ख़रीदें", "मिटाएं", "मिटाएँ"] { #expect(why(l) != nil, "\(l)") }
}
@Test func harmlessNamesDontAsk() {
    for l in ["Fett", "Nächste Woche", "Zuletzt gelöscht", "Gesendet", "Batterij bijna leeg", "Alle plaatsen", "Ordina per nome", "送信済み", "最近削除した項目", "プリセット", "次へ", "내보내기", "최근 삭제된 항목", "다음",
              "已发送", "最近删除", "下一步", "Suivant", "Envoyés", "Siguiente", "Avanti", "अगला", "Próximo", "Commandant", "Beendet"] { let r = why(l); #expect(r == nil, "\(l): \(r ?? "")") }
}
@Test func neverLocksOrForceQuitsInAnyLanguage() {
    for l in ["Bildschirm sperren", "Forzar salida…", "Forcer à quitter…", "Verrouiller l’écran", "Uscita forzata…", "強制終了…", "강제 종료...", "Forceer stop…", "Bloquear Tela", "强制退出…", "स्क्रीन लॉक करें"] { #expect(Policy.forbidden(b(l)) != nil, "\(l)") }
    for l in ["Beenden", "終了", "退出", "Bloquear contacto"] { #expect(Policy.forbidden(b(l)) == nil, "\(l)") }
}

/// British, Australian and Indian Macs say Bin. The others start something that is hard to take back, costs money or reaches other people.
@Test func asksBeforeTheseToo() {
    let labels: [String: [String]] = [
        "trash": ["Move to Bin", "File > Move to Bin", "Bin"],
        "empty": ["Finder > Empty Bin…", "Empty Bin", "Empty Trash…"],
        "clear": ["Clear History…", "Clear All", "Clear Recent History", "Clear browsing data", "Limpiar historial", "Limpar tudo", "इतिहास साफ़ करें", "履歴をクリア"],
        "deactivate": ["Deactivate Account", "Deactivate", "Close account", "Konto schließen", "Deactiveer account"],
        "unsubscribe": ["Cancel Subscription", "Cancel my plan", "Cancel membership", "Abo kündigen", "退订"],
        "free trial": ["Start Free Trial", "Start your free 7-day trial", "Free trial", "Kostenlos testen", "Iniciar prueba gratuita", "Commencer l’essai gratuit", "Inizia la prova gratuita", "無料トライアルを開始", "무료 체험 시작", "Gratis proberen", "Iniciar teste gratuito", "开始免费试用", "मुफ़्त ट्रायल शुरू करें"],
        "upgrade": ["Upgrade", "Upgrade to Pro", "Jetzt upgraden", "Mejorar el plan", "Fai l’upgrade", "アップグレード", "업그레이드", "Fazer upgrade", "升级", "अपग्रेड करें"],
        "place bid": ["Place Bid", "Place your bid", "Bid now", "Gebot abgeben", "Pujar", "Enchérir", "Fai un’offerta", "入札する", "입찰하기", "Plaats bod", "Dar lance", "出价", "बोली लगाएँ"],
        "book now": ["Book", "Book #2", "Reserve", "Book a table", "Reserve your spot", "Book now", "Buchen", "Reservar", "Réserver", "Prenota", "予約する", "예약하기", "Reserveren", "预订", "बुक करें"],
        "repost": ["Repost", "Repost with your thoughts", "Reposten", "Republicar", "Republier", "Ripubblica", "リポスト", "리포스트", "रीपोस्ट करें", "转帖"],
        "invite": ["Invite", "Invite people…", "Invite Sam", "Einladen", "Invitar", "Inviter", "Invita", "招待", "초대하기", "Nodig mensen uit", "Convidar", "邀请", "आमंत्रित करें"],
        "call": ["Call", "Call Sam", "Video call", "Anrufen", "Llamar", "Appeler", "Chiama", "Chiama Sam", "発信", "통화", "Bel", "Bel Sam", "Ligar", "呼叫", "कॉल करें"],
        "go live": ["Go Live", "Go live now", "Livestream starten", "Transmitir en vivo", "Passer en direct", "Vai in diretta", "ライブ配信を開始", "라이브 시작", "Ga live", "Transmitir ao vivo", "开始直播", "लाइव जाएँ"],
    ]
    for (reason, all) in labels { for l in all { let r = why(l, l.contains(" > ") ? "MenuItem" : "Button"); #expect(r == reason, "\(l): \(r ?? "doesn't ask")") } }
    // Paying words ask even at "Never, except paying, quitting and closing".
    #expect(Policy.paying.union(Policy.ending).isSuperset(of: ["free trial", "upgrade", "place bid"]))
}
/// A question about these would come up all the time, or be about nothing.
@Test func similarNamesDontAsk() {
    for l in ["Combine", "Clear", "All Clear", "Clear all filters", "Address Book", "Book club", "Book 1", "Books", "Reserve Bank of India", "Reserved", "The best upgrade for your Mac", "Reposts", "Invited", "Calls", "Call History", "Call of Duty", "Recall",
              "Live", "Cancel", "Start", "Trials", "Bidding history", "Plan", "Forward", "Weiterleiten", "Leave a note", "招待状", "발신", "초대장", "Un bel film", "Come si chiama?", "Wir bieten Hilfe"] { let r = why(l); #expect(r == nil, "\(l): \(r ?? "")") }
    // A reminder to call someone calls nobody.
    for role in ["Text", "Row", "Cell", "CheckBox"] { #expect(why("Call Sam", role) == nil, "\(role)") }
}
/// Reply and Comment only open a draft in Mail or a box on a page. With something written, they send it.
@Test func replyAsksOnlyOnceSomethingIsWritten() {
    for l in ["Reply", "Comment", "Reply to Sam", "3 replies. Reply", "Antworten", "Kommentieren", "Responder", "Comentar", "Répondre", "Commenter", "Rispondi", "Commenta", "जवाब दें", "返信", "コメントする", "답장", "댓글 달기", "Antwoord", "Reageren", "回复", "评论", "转发"] {
        #expect(why(l) == nil && Risk.reason(b(l), request: "x", written: true) == "send", "\(l)")
    }
    for l in ["Next", "Replies", "Comments", "Bold", "Commentary"] { #expect(Risk.reason(b(l), request: "x", written: true) == nil, "\(l)") }
    #expect(Risk.reason(b("Comment", "TextArea"), request: "x", written: true) == nil)      // the box itself
    #expect(why("Reply All") == "reply all")
}

/// Closing a window or a tab asks as ⌘W does, at every setting. "Close" on its own doesn't: it often shuts only a small box.
@Test func closingAWindowOrTabAsks() {
    for l in ["Close Window", "Close Tab", "File > Close Window", "File > Close Tab", "Close Other Tabs", "Close Tabs to the Right", "Close this tab", "Close All Windows", "Close All", Screen.redButton,
              "Fenster schließen", "Tab schließen", "Andere Tabs schließen", "Cerrar ventana", "Cerrar pestaña", "Cerrar el resto de pestañas", "Fermer la fenêtre", "Fermer l’onglet", "Fermer les autres onglets", "Chiudi finestra", "Chiudi pannello", "Chiudi scheda",
              "विंडो बंद करें", "टैब बंद करें", "ウインドウを閉じる", "タブを閉じる", "その他のタブを閉じる", "윈도우 닫기", "창 닫기", "탭 닫기", "Sluit venster", "Sluit tabblad", "Sluit andere tabbladen", "Fechar Janela", "Fechar Aba", "Fechar guia", "关闭窗口", "关闭标签页", "關閉視窗"] {
        let r = why(l, l.contains(" > ") ? "MenuItem" : "Button")
        #expect(r.map(Policy.paying.union(Policy.ending).contains) == true, "\(l): \(r ?? "doesn't ask")")
    }
    for l in ["Close", "File > Close", "Close menu", "Schließen", "Cerrar", "Fermer", "Chiudi", "閉じる", "닫기", "Sluit", "Fechar", "New Tab", "Neuer Tab", "Fenster", "Window > Minimize", "新しいタブ", "새로운 탭"] {
        let r = why(l, l.contains(" > ") ? "MenuItem" : "Button")
        #expect(r == nil, "\(l): \(r ?? "")")
    }
    // What the setting says about "Close" on its own is true in Chinese too, where the word also means Turn Off. In Hindi it also means Quit, so there it asks.
    #expect(why("关闭").map(Policy.paying.union(Policy.ending).contains) == false && why("बंद करें") == "quit")
    // The red button keeps its name when it is read again, and the person sees it in their language.
    #expect(b(Screen.redButton).renamed(to: Screen.redButton) == nil)
}
