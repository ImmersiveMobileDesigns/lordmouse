import Foundation
import Testing
@testable import LordMouseCore

private func why(_ l: String, _ role: String = "Button") -> String? { Risk.reason(Control(role: role, label: l), request: "") }

/// "Bestellung" and "aufgeben" say it together, wherever they stand.
@Test func asksForWhatTwoWordsSayTogether() {
    let all: [(String, String)] = [("Bestellung aufgeben", "order"), ("Bestellung abschließen", "order"), ("Bestelling plaatsen", "order"), ("Bestelling afronden", "order"), ("Hacer un pedido", "order"), ("Concluir pedido", "order"),
        ("Completa l’ordine", "order"), ("Completa l'ordine", "order"), ("Commander", "order"), ("Commander maintenant", "order"), ("Valider et commander", "order"), ("ऑर्डर दें", "order"), ("Completa acquisto", "buy"), ("买单", "pay"),
        ("Zahlung abschließen", "pay"), ("Realizar pago", "pay"), ("Hacer el pago", "pay"), ("Efetuar pagamento", "pay"), ("Fazer pagamento", "pay"), ("Fazer Pix", "pay"),
        ("Überweisung ausführen", "transfer"), ("Effettua bonifico", "transfer"), ("Faire un virement", "transfer"), ("振り込む", "transfer"), ("Abo abschließen", "subscribe"),
        ("Se désinscrire", "unsubscribe"), ("Uitschrijven", "unsubscribe"), ("Annulla abbonamento", "unsubscribe"), ("解約する", "unsubscribe"), ("해지하기", "unsubscribe"), ("탈퇴", "unsubscribe"), ("회원 탈퇴", "unsubscribe"), ("解约", "unsubscribe"),
        ("सदस्यता रद्द करें", "unsubscribe"), ("電源を切る", "shut down"), ("मिटा दें", "erase"), ("भेजो", "send"), ("हटाओ", "remove"), ("Installer", "install"), ("Installer Zoom", "install"), ("Oui, commander", "order"), ("Je veux commander", "order"),
        ("Cliquez pour commander", "order"), ("Suivant : commander", "order"), ("1 article - Commander", "order"), ("Commander (12,99 €)", "order"), ("Tout installer", "install"), ("Télécharger / Installer", "install"), ("Mettre à jour/installer", "install"),
        ("મોકલો", "send"), ("હમણાં ખરીદો", "buy"), ("ચૂકવો", "pay")]
    for (l, reason) in all { let r = why(l); #expect(r == reason, "\(l): \(r ?? "doesn't ask")") }
}
@Test func thingsWithThoseWordsDontAsk() {
    for l in ["Total Commander", "Norton Commander", "Download installer", "Installer log", "Meine Bestellungen", "Bestellung anzeigen", "Mis pedidos", "Ver pedido", "Dettagli ordine", "Voir la commande", "Suivre la commande",
              "Zahlungsarten", "Método de pago", "Métodos de pagamento", "Betaling bekijken", "Überweisungen", "Abo", "Mon abonnement"] { #expect(RiskWords.reason(l) == nil, "\(l): \(RiskWords.reason(l) ?? "")") }
}

/// Ending a program, locking and switching to somebody else ask at every setting.
@Test func endingAndLockingAsk() {
    for l in ["End Task", "End process", "End process tree", "Switch User", "Switch User…", "Login Window…", "Hibernate", "Lock", "Sperren", "ロック", "Benutzer wechseln", "Finalizar tarea", "Task beenden"] {
        let r = why(l); #expect(r.map(Policy.paying.union(Policy.ending).contains) == true, "\(l): \(r ?? "doesn't ask")")
    }
    for l in ["Exit", "Exit Zoom", "Save and Exit"] { #expect(why(l) == "exit", "\(l)") }
    #expect(why("File > Exit", "MenuItem") == "exit" && !Policy.paying.union(Policy.ending).contains("exit"))
    for l in ["Exit Full Screen", "Exit fullscreen", "Exit Split View", "Lock cells", "Lock Note", "Clock", "Unlock", "Existing"] { #expect(why(l) == nil, "\(l): \(why(l) ?? "")") }
}

/// Logging out of a website asks and is done. Out of the Mac it never is, in any language.
@Test func loggingOutOfAWebsiteAsks() {
    for l in ["Log Out", "Logout", "Log out Alex", "Sign out", "Abmelden", "Cerrar sesión", "ログアウト"] {
        let c = Control(role: "Link", label: l)
        #expect(Policy.forbidden(c) == nil && why(l) != nil, "\(l)")
        #expect(Policy.forbidden(Control(role: "MenuItem", label: "Apple > " + l)) != nil, "\(l)")
        #expect(Policy.forbidden(Control(role: "MenuItem", label: "Slack > " + l)) == nil, "\(l)")
    }
    for l in ["Force Quit…", "Lock Screen"] { #expect(Policy.forbidden(Control(role: "Button", label: l)) != nil) }
    // By its keys in a language nobody listed: ⇧⌘Q and ⌥⌘⎋.
    #expect(MacsOwn.leaves(char: "Q", glyph: nil) && MacsOwn.leaves(char: nil, glyph: 27) && !MacsOwn.leaves(char: ",", glyph: nil) && !MacsOwn.leaves(char: nil, glyph: nil))
}

@Test func aSiteIsTheSameHoweverItIsWritten() {
    for s in ["bank.com", "www.bank.com", "bank.com.", "WWW.Bank.com.", "https://bank.com/login", "bank.com:443", " https://www.bank.com?x=1 "] { #expect(Policy.site(s) == "bank.com", "\(s)") }
    #expect(Policy.site("mybank.com") == "mybank.com" && Policy.site("") == "")
    #expect(!Policy.webNeedsOK(URL(string: "https://apple.com.")!, goal: "open apple.com"))
    #expect(Policy.webNeedsOK(URL(string: "https://apple.com.au")!, goal: "open apple.com"))
}
