import Foundation
import Testing
@testable import LordMouseCore

private let safari = "com.apple.Safari", firefox = "org.mozilla.firefox", chrome = "com.google.Chrome", brave = "com.brave.Browser", edge = "com.microsoft.edgemac"
private func saved(_ title: String, _ app: String) -> Bool { PrivateWindows.maySave(title, app: app, browser: true) }

/// LordMouse's 11 languages, with both kinds of Spanish and Portuguese. The words are the browsers' own.
@Test func privateWindowsAreNeverSavedInAnyOfOurLanguages() {
    for w in ["Private Browsing", "Privates Surfen", "Navegación privada", "Navigation privée", "गोपनीय ब्राउज़िंग", "Navigazione privata", "プライベートブラウズ",
              "개인정보 보호 브라우징", "Privémodus", "Navegação Privada", "无痕浏览"] {
        #expect(!saved("Google — \(w)", safari), "\(w)"); #expect(!saved(w, safari), "\(w)")
        #expect(!saved("Google — \(w.decomposedStringWithCanonicalMapping)", safari), "\(w)")
    }
    for w in ["Private Browsing", "Privater Modus", "Navegación privada", "Navigation privée", "Navigazione anonima", "プライベートブラウジング", "사생활 보호 모드",
              "Privénavigatie", "Navegação privativa", "Navegação privada", "隐私浏览"] { #expect(!saved("Google — \(w)", firefox), "\(w)") }
    for w in [" (Incognito)", " (anonym)", " (incógnito)", " (Incógnito)", " (Navigation privée)", " (गुप्त)", " (In incognito)", "（シークレット モード）", " (시크릿 모드)",
              " (Modo anônimo)", " (Navegação anónima)", "（无痕）", " (Guest)"] { #expect(!saved("Google - Google Chrome\(w)", chrome), "\(w)") }
    for w in [" (Private)", " (Privat)", " (Privado)", " (Navigation privée)", " (प्राइवेट)", " (Privato)", " (プライベート)", " (시크릿)", " (Privé)", " (Navegação privada)", "（无痕）"] {
        #expect(!saved("Google - Brave\(w)", brave), "\(w)")
    }
    #expect(!saved("New tab - [InPrivate] - Microsoft\u{200B} Edge", edge) && !saved("Google - Microsoft Edge (InPrivate)", edge))
}

@Test func ordinaryWindowsAreSaved() {
    #expect(saved("Privacy policy", safari) && saved("Solar guide", firefox))
    for t in ["Google - Google Chrome", "Google - Google Chrome - Sam (Work)", "Google - Google Chrome – Sam", "Google - Google Chrome: Sam", "Download Google Chrome (free) - Google Chrome", "„Google - Google Chrome“"] {
        #expect(saved(t, chrome), "\(t)")
    }
    #expect(saved("Google - Brave", brave) && saved("Google - Microsoft\u{200B} Edge", edge) && saved("Google - Brave - Sam", brave))
    #expect(PrivateWindows.maySave("Notes", app: "com.apple.Notes", browser: false) && PrivateWindows.maySave("", app: "com.apple.Notes", browser: false))
    #expect(PrivateWindows.maySave("Inbox (3)", app: "com.google.Chrome.app.abc", browser: false))      // a website kept as an app is never private
}

@Test func aBrowserThatCannotBeToldApartIsNotSaved() {
    #expect(!saved("Google", "company.thebrowser.Browser") && !saved("Google - Vivaldi", "com.vivaldi.Vivaldi"))
    #expect(!saved("", safari) && !saved("", firefox) && !saved("", chrome))
    #expect(!saved("Google", chrome))                             // without its own name last, there's no telling
    #expect(!saved("Google - Google Chrome (новое слово)", chrome))    // a word nobody knows yet
}
