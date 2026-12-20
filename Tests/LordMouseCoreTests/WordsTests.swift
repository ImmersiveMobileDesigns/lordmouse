import Testing
import Foundation
@testable import LordMouseCore

// Requests in the 10 languages besides English. No native speaker has checked these sentences yet.

/// What each language's requests should come to. The person's Mac is in that language.
private struct Speaks {
    let code: String
    let open: [String: String]                       // request: the app, folder or site
    let press: [String: String]                      // request: the button's name
    let keys: [String: String]
    let commands: [String: Language.Instant]
    let steps: [String: [String]]
    /// Ordinary sentences. None may turn into a command, and none may be split.
    let ordinary: [String]
    var latin: Bool { !["hi", "ja", "ko", "zh"].contains(code) }
}

private let languages: [Speaks] = [
    Speaks(code: "de",
        open: ["Öffne Notizen": "Notizen", "öffne die App Notizen": "Notizen", "Öffne die Notizen-App.": "Notizen", "Mach mal Safari auf": "Safari", "Kannst du bitte Notizen öffnen?": "Notizen", "geh auf YouTube": "YouTube",
               "starte den Rechner": "Rechner", "Öffne den Ordner Downloads": "Downloads", "wechsle zu Mail": "Mail", "Öffne App Store": "App Store", "oeffne Safari bitte": "Safari"],
        press: ["Drücke auf Senden": "Senden", "klick auf den Knopf Sichern": "Sichern", "Drück 7": "7", "drücke sieben": "7", "Wähle Fett aus": "Fett", "auf Weiter klicken": "Weiter", "Klick auf die OK-Taste": "OK"],
        keys: ["Drücke Befehl Umschalt T": "cmd+shift+t", "drück die Eingabetaste": "return", "drücke Escape": "esc", "drücke Command-C": "cmd+c"],
        commands: ["Scroll nach unten": .scroll(.down), "scroll weiter runter": .scroll(.down), "scrolle nach oben": .scroll(.up), "ganz nach oben": .scroll(.top), "scroll ganz nach unten": .scroll(.bottom),
                   "Schreib Hallo zusammen": .type(text: "Hallo zusammen", field: nil), "Gib Müllerstraße 12 in das Feld Adresse ein": .type(text: "Müllerstraße 12", field: "Adresse"), "schreib danke": .type(text: "danke", field: nil),
                   "Suche nach roten Schuhen": .search("roten Schuhen"), "Such auf YouTube nach ruhiger Musik": .open("https://www.youtube.com/results?search_query=ruhiger+Musik"), "suche Katzen auf Wikipedia": .open("https://de.wikipedia.org/w/index.php?search=Katzen"),
                   "mach das rückgängig": .undo(that: true), "Rückgängig": .undo(that: false), "wiederholen": .key("cmd+shift+z"), "kopier das": .key("cmd+c"), "kopieren": .key("cmd+c"), "füg das hier ein": .key("cmd+v"), "schneide das aus": .key("cmd+x"), "wähle alles aus": .key("cmd+a"),
                   "zeig mir die Nummern": .showNumbers, "Nummern ausblenden": .hideNumbers, "Nummer 5": .number(5), "klick auf Nummer fünf": .number(5),
                   "Merk dir, dass ich das Arbeitsprofil nutze": .remember("ich das Arbeitsprofil nutze", here: false), "Merk dir für diese App, dass ich kurze Antworten mag": .remember("ich kurze Antworten mag", here: true), "vergiss alles": .forgetAll,
                   "Mach einen Screenshot": .screenshot, "Doppelklick auf Bericht": .click(target: "Bericht", how: "double"), "Rechtsklick auf Bericht": .click(target: "Bericht", how: "right"), "Sag mir Bescheid, wenn der Download fertig ist": .watch("der Download fertig ist"),
                   "Setze den Betreff auf Reisepläne": .set(field: "Betreff", text: "Reisepläne")],
        steps: ["Öffne Notizen und drücke auf Neue Notiz": ["Öffne Notizen", "drücke auf Neue Notiz"], "öffne den Rechner, dann drücke sieben": ["öffne den Rechner", "drücke sieben"],
                "Öffne Notizen, klick auf Neue Notiz und dann schreib Milch und Eier": ["Öffne Notizen", "klick auf Neue Notiz", "schreib Milch und Eier"], "schreib Milch und öffne Käse": ["schreib Milch und öffne Käse"], "Mach Safari auf und geh auf github.com": ["Mach Safari auf", "geh auf github.com"],
                "Scroll nach unten und dann öffne Mail": ["Scroll nach unten", "öffne Mail"], "Schließ das Fenster und öffne Notizen": ["Schließ das Fenster", "öffne Notizen"]],
        ordinary: ["Salz und Pfeffer", "die Tür ist offen", "Safari nicht öffnen", "ich habe gestern Notizen gemacht", "wie wird das Wetter morgen", "der Zug fährt um sieben", "Machst du das Licht an?", "das suche ich schon lange"]),
    Speaks(code: "es",
        open: ["Abre Notas": "Notas", "abre la app Notas": "Notas", "¿Puedes abrir Notas?": "Notas", "abre la carpeta Descargas": "Descargas", "ve a YouTube": "YouTube", "Ábreme Safari, por favor": "Safari", "cambia a Mail": "Mail", "inicia la Calculadora": "Calculadora"],
        press: ["Pulsa Enviar": "Enviar", "haz clic en el botón Guardar": "Guardar", "pulsa siete": "7", "presiona 7": "7", "selecciona Negrita": "Negrita", "toca en Siguiente": "Siguiente"],
        keys: ["pulsa comando mayúsculas T": "cmd+shift+t", "pulsa la tecla intro": "return", "presiona escape": "esc"],
        commands: ["Desplázate hacia abajo": .scroll(.down), "baja": .scroll(.down), "baja un poco más": .scroll(.down), "sube": .scroll(.up), "ve al principio de la página": .scroll(.top), "ve hasta el final": .scroll(.bottom), "arriba del todo": .scroll(.top),
                   "Escribe hola a todos": .type(text: "hola a todos", field: nil), "escribe Calle Mayor 12 en el campo dirección": .type(text: "Calle Mayor 12", field: "dirección"),
                   "Busca zapatos rojos": .search("zapatos rojos"), "busca en YouTube música tranquila": .open("https://www.youtube.com/results?search_query=m%C3%BAsica+tranquila"), "busca gatos en Wikipedia": .open("https://es.wikipedia.org/w/index.php?search=gatos"),
                   "deshacer": .undo(that: false), "deshaz eso": .undo(that: true), "rehacer": .key("cmd+shift+z"), "copia esto": .key("cmd+c"), "pega aquí": .key("cmd+v"), "córtalo": .key("cmd+x"), "selecciona todo": .key("cmd+a"),
                   "muestra los números": .showNumbers, "oculta los números": .hideNumbers, "número 5": .number(5), "pulsa el número cinco": .number(5),
                   "Recuerda que uso el perfil de trabajo": .remember("uso el perfil de trabajo", here: false), "En esta app, recuerda que prefiero respuestas cortas": .remember("prefiero respuestas cortas", here: true), "olvida todo": .forgetAll,
                   "haz una captura de pantalla": .screenshot, "haz doble clic en Informe": .click(target: "Informe", how: "double"), "clic derecho en Informe": .click(target: "Informe", how: "right"), "avísame cuando termine la descarga": .watch("termine la descarga"),
                   "cambia el asunto a Planes de viaje": .set(field: "asunto", text: "Planes de viaje")],
        steps: ["Abre Notas y pulsa Nueva nota": ["Abre Notas", "pulsa Nueva nota"], "abre la Calculadora, luego pulsa siete": ["abre la Calculadora", "pulsa siete"],
                "Abre Notas, pulsa Nueva nota y después escribe leche y huevos": ["Abre Notas", "pulsa Nueva nota", "escribe leche y huevos"], "escribe leche y abre queso": ["escribe leche y abre queso"], "baja y luego abre Mail": ["baja", "abre Mail"]],
        ordinary: ["sal y pimienta", "no abras Safari", "la puerta está abierta", "ayer escribí una nota", "el tren sale a las siete", "me gusta el café con leche", "¿Abre los domingos?"]),
    Speaks(code: "fr",
        open: ["Ouvre Notes": "Notes", "ouvre l’app Notes": "Notes", "Peux-tu ouvrir Notes ?": "Notes", "Ouvrez le dossier Téléchargements": "Téléchargements", "va sur YouTube": "YouTube", "lance la Calculatrice": "Calculatrice", "Ouvre Safari s’il te plaît": "Safari", "passe à Mail": "Mail"],
        press: ["Clique sur Envoyer": "Envoyer", "appuie sur le bouton Enregistrer": "Enregistrer", "appuie sur sept": "7", "tape sur 7": "7", "sélectionne Gras": "Gras", "Cliquez sur Suivant": "Suivant"],
        keys: ["appuie sur commande majuscule T": "cmd+shift+t", "appuie sur la touche entrée": "return", "appuie sur échap": "esc"],
        commands: ["Fais défiler vers le bas": .scroll(.down), "descends": .scroll(.down), "descends un peu": .scroll(.down), "remonte": .scroll(.up), "fais défiler vers le haut": .scroll(.up), "va tout en haut": .scroll(.top), "va en bas de la page": .scroll(.bottom),
                   "Écris bonjour à tous": .type(text: "bonjour à tous", field: nil), "tape 12 rue de la Paix dans le champ adresse": .type(text: "12 rue de la Paix", field: "adresse"),
                   "Cherche des chaussures rouges": .search("des chaussures rouges"), "cherche sur YouTube musique calme": .open("https://www.youtube.com/results?search_query=musique+calme"), "cherche chats sur Wikipédia": .open("https://fr.wikipedia.org/w/index.php?search=chats"),
                   "annule la dernière action": .undo(that: true), "rétablir": .key("cmd+shift+z"), "copie ça": .key("cmd+c"), "copier": .key("cmd+c"), "colle ici": .key("cmd+v"), "coupe ça": .key("cmd+x"), "sélectionne tout": .key("cmd+a"), "tout sélectionner": .key("cmd+a"),
                   "affiche les numéros": .showNumbers, "masque les numéros": .hideNumbers, "numéro 5": .number(5), "clique sur le numéro cinq": .number(5),
                   "Souviens-toi que j’utilise le profil Travail": .remember("j’utilise le profil Travail", here: false), "Dans cette app, retiens que je préfère les réponses courtes": .remember("je préfère les réponses courtes", here: true), "oublie tout": .forgetAll,
                   "fais une capture d’écran": .screenshot, "double-clique sur Rapport": .click(target: "Rapport", how: "double"), "fais un clic droit sur Rapport": .click(target: "Rapport", how: "right"), "préviens-moi quand le téléchargement est fini": .watch("le téléchargement est fini"),
                   "mets l’objet à Projets de voyage": .set(field: "objet", text: "Projets de voyage")],
        steps: ["Ouvre Notes et clique sur Nouvelle note": ["Ouvre Notes", "clique sur Nouvelle note"], "ouvre la Calculatrice, puis appuie sur sept": ["ouvre la Calculatrice", "appuie sur sept"],
                "Ouvre Notes, clique sur Nouvelle note et ensuite écris du lait et des œufs": ["Ouvre Notes", "clique sur Nouvelle note", "écris du lait et des œufs"], "écris du lait et ouvre le fromage": ["écris du lait et ouvre le fromage"], "descends puis ouvre Mail": ["descends", "ouvre Mail"]],
        ordinary: ["sel et poivre", "n’ouvre pas Safari", "la porte est ouverte", "j’ai écrit une note hier", "le train part à sept heures", "Ouvre-t-il le dimanche ?", "il fait beau et chaud"]),
    Speaks(code: "it",
        open: ["Apri Note": "Note", "apri l’app Note": "Note", "Puoi aprire Note?": "Note", "apri la cartella Download": "Download", "vai su YouTube": "YouTube", "avvia la Calcolatrice": "Calcolatrice", "Apri Safari per favore": "Safari", "passa a Mail": "Mail"],
        press: ["Premi Invia": "Invia", "fai clic sul pulsante Salva": "Salva", "premi sette": "7", "clicca su 7": "7", "seleziona Grassetto": "Grassetto", "tocca Avanti": "Avanti"],
        keys: ["premi comando maiuscole T": "cmd+shift+t", "premi il tasto invio": "return", "premi esc": "esc"],
        commands: ["Scorri verso il basso": .scroll(.down), "scorri": .scroll(.down), "scendi ancora": .scroll(.down), "vai su": .scroll(.up), "scorri in alto": .scroll(.up), "torna all’inizio della pagina": .scroll(.top), "vai in fondo": .scroll(.bottom),
                   "Scrivi ciao a tutti": .type(text: "ciao a tutti", field: nil), "scrivi Via Roma 12 nel campo indirizzo": .type(text: "Via Roma 12", field: "indirizzo"),
                   "Cerca scarpe rosse": .search("scarpe rosse"), "cerca su YouTube musica rilassante": .open("https://www.youtube.com/results?search_query=musica+rilassante"), "cerca gatti su Wikipedia": .open("https://it.wikipedia.org/w/index.php?search=gatti"),
                   "annulla l’ultima azione": .undo(that: true), "rifai": .key("cmd+shift+z"), "copia": .key("cmd+c"), "copia questo": .key("cmd+c"), "incolla qui": .key("cmd+v"), "taglia": .key("cmd+x"), "seleziona tutto": .key("cmd+a"),
                   "mostra i numeri": .showNumbers, "nascondi i numeri": .hideNumbers, "numero 5": .number(5), "premi il numero cinque": .number(5),
                   "Ricorda che uso il profilo di lavoro": .remember("uso il profilo di lavoro", here: false), "In questa app, ricorda che preferisco risposte brevi": .remember("preferisco risposte brevi", here: true), "dimentica tutto": .forgetAll,
                   "fai uno screenshot": .screenshot, "fai doppio clic su Rapporto": .click(target: "Rapporto", how: "double"), "clic destro su Rapporto": .click(target: "Rapporto", how: "right"), "avvisami quando il download è finito": .watch("il download è finito"),
                   "imposta l’oggetto su Piani di viaggio": .set(field: "oggetto", text: "Piani di viaggio")],
        steps: ["Apri Note e premi Nuova nota": ["Apri Note", "premi Nuova nota"], "apri la Calcolatrice, poi premi sette": ["apri la Calcolatrice", "premi sette"],
                "Apri Note, premi Nuova nota e poi scrivi latte e uova": ["Apri Note", "premi Nuova nota", "scrivi latte e uova"], "scrivi latte e apri formaggio": ["scrivi latte e apri formaggio"], "scendi e poi apri Mail": ["scendi", "apri Mail"]],
        ordinary: ["sale e pepe", "non aprire Safari", "la porta è aperta", "ieri ho scritto una nota", "il treno parte alle sette", "Apri la domenica?", "mi piace il caffè"]),
    Speaks(code: "nl",
        open: ["Open Notities": "Notities", "Kun je Notities openen?": "Notities", "ga naar YouTube": "YouTube", "start de Rekenmachine": "Rekenmachine", "schakel over naar Mail": "Mail", "doe Safari open": "Safari", "wil je even Safari openen alsjeblieft": "Safari"],
        press: ["Klik op Verstuur": "Verstuur", "druk op de knop Bewaar": "Bewaar", "druk op zeven": "7", "tik op 7": "7", "kies Vet": "Vet", "op Volgende klikken": "Volgende"],
        keys: ["druk op command shift T": "cmd+shift+t", "druk op de entertoets": "return", "druk op escape": "esc"],
        commands: ["Scroll naar beneden": .scroll(.down), "scroll verder naar beneden": .scroll(.down), "omlaag": .scroll(.down), "scroll omhoog": .scroll(.up), "helemaal naar boven": .scroll(.top), "ga naar het einde van de pagina": .scroll(.bottom),
                   "Typ hallo allemaal": .type(text: "hallo allemaal", field: nil), "voer Kerkstraat 12 in bij het veld adres": .type(text: "Kerkstraat 12", field: "adres"), "typ Kerkstraat 12 in het adresveld": .type(text: "Kerkstraat 12", field: "adresveld"),
                   "Zoek naar rode schoenen": .search("rode schoenen"), "zoek op YouTube naar rustige muziek": .open("https://www.youtube.com/results?search_query=rustige+muziek"), "zoek katten op Wikipedia": .open("https://nl.wikipedia.org/w/index.php?search=katten"),
                   "maak dat ongedaan": .undo(that: true), "herstel": .undo(that: false), "opnieuw uitvoeren": .key("cmd+shift+z"), "kopieer dit": .key("cmd+c"), "plak hier": .key("cmd+v"), "knip": .key("cmd+x"), "selecteer alles": .key("cmd+a"),
                   "toon de nummers": .showNumbers, "laat de nummers zien": .showNumbers, "verberg de nummers": .hideNumbers, "nummer 5": .number(5), "klik op nummer vijf": .number(5),
                   "Onthoud dat ik het werkprofiel gebruik": .remember("ik het werkprofiel gebruik", here: false), "In deze app, onthoud dat ik korte antwoorden wil": .remember("ik korte antwoorden wil", here: true), "vergeet alles": .forgetAll,
                   "maak een schermafbeelding": .screenshot, "dubbelklik op Rapport": .click(target: "Rapport", how: "double"), "klik met de rechtermuisknop op Rapport": .click(target: "Rapport", how: "right"), "laat me weten wanneer de download klaar is": .watch("de download klaar is"),
                   "zet het onderwerp op Reisplannen": .set(field: "onderwerp", text: "Reisplannen")],
        steps: ["Open Notities en klik op Nieuwe notitie": ["Open Notities", "klik op Nieuwe notitie"], "open de Rekenmachine, daarna druk op zeven": ["open de Rekenmachine", "druk op zeven"],
                "Open Notities, klik op Nieuwe notitie en dan typ melk en eieren": ["Open Notities", "klik op Nieuwe notitie", "typ melk en eieren"], "typ melk en open kaas": ["typ melk en open kaas"], "scroll omlaag en dan open Mail": ["scroll omlaag", "open Mail"]],
        ordinary: ["peper en zout", "Safari niet openen", "de deur is dicht", "ik heb gisteren een notitie gemaakt", "de trein vertrekt om zeven uur", "ik hou van koffie", "dat zoek ik al lang"]),
    Speaks(code: "pt",
        open: ["Abra o Notas": "Notas", "abre o app Notas": "Notas", "Você pode abrir o Notas?": "Notas", "abra a pasta Downloads": "Downloads", "vá para o YouTube": "YouTube", "inicie a Calculadora": "Calculadora", "Abra o Safari por favor": "Safari", "acesse o Mail": "Mail"],
        press: ["Clique em Enviar": "Enviar", "clique no botão Salvar": "Salvar", "aperte sete": "7", "clique no 7": "7", "selecione Negrito": "Negrito", "toque em Avançar": "Avançar"],
        keys: ["pressione comando shift T": "cmd+shift+t", "aperte a tecla enter": "return", "pressione esc": "esc"],
        commands: ["Role para baixo": .scroll(.down), "desça": .scroll(.down), "desça um pouco": .scroll(.down), "role pra cima": .scroll(.up), "suba": .scroll(.up), "volte ao topo": .scroll(.top), "vá até o fim da página": .scroll(.bottom),
                   "Digite olá a todos": .type(text: "olá a todos", field: nil), "digite Rua Augusta 12 no campo endereço": .type(text: "Rua Augusta 12", field: "endereço"),
                   "Pesquise sapatos vermelhos": .search("sapatos vermelhos"), "pesquise no YouTube por música calma": .open("https://www.youtube.com/results?search_query=m%C3%BAsica+calma"), "busque gatos na Wikipédia": .open("https://pt.wikipedia.org/w/index.php?search=gatos"),
                   "desfazer": .undo(that: false), "desfaça isso": .undo(that: true), "refazer": .key("cmd+shift+z"), "copie isso": .key("cmd+c"), "cole aqui": .key("cmd+v"), "recortar": .key("cmd+x"), "selecione tudo": .key("cmd+a"),
                   "mostre os números": .showNumbers, "oculte os números": .hideNumbers, "número 5": .number(5), "clique no número cinco": .number(5),
                   "Lembre-se de que uso o perfil de trabalho": .remember("uso o perfil de trabalho", here: false), "Neste app, lembre que prefiro respostas curtas": .remember("prefiro respostas curtas", here: true), "esqueça tudo": .forgetAll,
                   "tire uma captura de tela": .screenshot, "clique duas vezes em Relatório": .click(target: "Relatório", how: "double"), "clique com o botão direito em Relatório": .click(target: "Relatório", how: "right"), "me avise quando o download terminar": .watch("o download terminar"),
                   "mude o assunto para Planos de viagem": .set(field: "assunto", text: "Planos de viagem")],
        steps: ["Abra o Notas e clique em Nova nota": ["Abra o Notas", "clique em Nova nota"], "abra a Calculadora, depois aperte sete": ["abra a Calculadora", "aperte sete"],
                "Abra o Notas, clique em Nova nota e depois digite leite e ovos": ["Abra o Notas", "clique em Nova nota", "digite leite e ovos"], "digite leite e abra queijo": ["digite leite e abra queijo"], "desça e depois abra o Mail": ["desça", "abra o Mail"]],
        ordinary: ["sal e pimenta", "não abra o Safari", "a porta está aberta", "ontem escrevi uma nota", "o trem sai às sete", "eu gosto de café", "Abre aos domingos?"]),
    Speaks(code: "hi",
        open: ["नोट्स खोलो": "नोट्स", "नोट्स ऐप खोलो": "नोट्स", "क्या आप नोट्स खोल सकते हैं?": "नोट्स", "कृपया Safari खोलिए": "Safari", "डाउनलोड फ़ोल्डर खोलें": "डाउनलोड", "यूट्यूब पर जाओ": "यूट्यूब", "कैल्क्यूलेटर को खोल दो": "कैल्क्यूलेटर", "मेल चालू करो": "मेल"],
        press: ["भेजें दबाओ": "भेजें", "सेव बटन दबाओ": "सेव", "भेजें पर क्लिक करो": "भेजें", "सात दबाओ": "7", "7 दबाएँ": "7", "७ दबाओ": "7", "बोल्ड चुनो": "बोल्ड"],
        keys: ["कमांड शिफ़्ट T दबाओ": "cmd+shift+t", "एंटर दबाओ": "return", "एस्केप दबाएँ": "esc"],
        commands: ["नीचे स्क्रॉल करो": .scroll(.down), "नीचे जाओ": .scroll(.down), "थोड़ा नीचे स्क्रॉल करें": .scroll(.down), "ऊपर स्क्रॉल करो": .scroll(.up), "सबसे ऊपर जाओ": .scroll(.top), "सबसे नीचे जाओ": .scroll(.bottom),
                   "सबको नमस्ते लिखो": .type(text: "सबको नमस्ते", field: nil), "दूध और अंडे टाइप करो": .type(text: "दूध और अंडे", field: nil), "पता में गांधी रोड 12 लिखो": .type(text: "गांधी रोड 12", field: "पता"),
                   "लाल जूते खोजो": .search("लाल जूते"), "यूट्यूब पर शांत गाने खोजो": .open("https://www.youtube.com/results?search_query=" + Finder_.siteSearch("youtube", "शांत गाने")!.components(separatedBy: "=")[1]),
                   "पूर्ववत करें": .undo(that: false), "रीडू करो": .key("cmd+shift+z"), "कॉपी करो": .key("cmd+c"), "इसे यहाँ पेस्ट करो": .key("cmd+v"), "कट करो": .key("cmd+x"), "सब चुनो": .key("cmd+a"), "सब सिलेक्ट करो": .key("cmd+a"),
                   "नंबर दिखाओ": .showNumbers, "नंबर छिपाओ": .hideNumbers, "नंबर 5": .number(5), "नंबर पाँच दबाओ": .number(5), "5 नंबर दबाओ": .number(5),
                   "याद रखो कि मैं वर्क प्रोफ़ाइल इस्तेमाल करता हूँ": .remember("मैं वर्क प्रोफ़ाइल इस्तेमाल करता हूँ", here: false), "इस ऐप में याद रखो कि मुझे छोटे जवाब पसंद हैं": .remember("मुझे छोटे जवाब पसंद हैं", here: true), "सब कुछ भूल जाओ": .forgetAll,
                   "स्क्रीनशॉट लो": .screenshot, "रिपोर्ट पर डबल क्लिक करो": .click(target: "रिपोर्ट", how: "double"), "रिपोर्ट पर राइट क्लिक करो": .click(target: "रिपोर्ट", how: "right"), "जब डाउनलोड पूरा हो जाए तो मुझे बताओ": .watch("डाउनलोड पूरा हो जाए")],
        steps: ["नोट्स खोलो और नया नोट दबाओ": ["नोट्स खोलो", "नया नोट दबाओ"], "कैल्क्यूलेटर खोलो फिर सात दबाओ": ["कैल्क्यूलेटर खोलो", "सात दबाओ"], "नोट्स खोलकर नया नोट दबाओ": ["नोट्स खोलकर", "नया नोट दबाओ"],
                "नोट्स खोलो, नया नोट दबाओ और दूध और अंडे टाइप करो": ["नोट्स खोलो", "नया नोट दबाओ", "दूध और अंडे टाइप करो"], "नीचे स्क्रॉल करो और उसके बाद मेल खोलो": ["नीचे स्क्रॉल करो", "मेल खोलो"]],
        ordinary: ["नमक और मिर्च", "सफ़ारी मत खोलो", "दरवाज़ा खुला है", "कल मैंने एक नोट लिखा था", "ट्रेन सात बजे जाती है", "मुझे चाय पसंद है", "कुछ मत लिखो"]),
    Speaks(code: "ja",
        open: ["メモを開いて": "メモ", "メモアプリを開いてください": "メモ", "Safari を開いて": "Safari", "メモを開いてくれますか？": "メモ", "ダウンロードフォルダを開いて。": "ダウンロード", "YouTubeに行って": "YouTube", "計算機を起動して": "計算機", "サファリ開いて": "サファリ", "メールに切り替えて": "メール"],
        press: ["送信を押して": "送信", "保存ボタンを押してください": "保存", "7を押して": "7", "七を押して": "7", "次へをクリックして": "次へ", "太字を選んで": "太字", "「OK」を押して": "OK"],
        keys: ["コマンドシフトTを押して": "cmd+shift+t", "エンターキーを押して": "return", "エスケープを押して": "esc", "command+Cを押して": "cmd+c"],
        commands: ["下にスクロールして": .scroll(.down), "スクロールして": .scroll(.down), "もっと下": .scroll(.down), "上にスクロール": .scroll(.up), "一番上に戻って": .scroll(.top), "ページの一番下までスクロールして": .scroll(.bottom),
                   "こんにちはと入力して": .type(text: "こんにちは", field: nil), "「牛乳と卵」と入力してください": .type(text: "牛乳と卵", field: nil), "住所欄に渋谷1-2-3と入力して": .type(text: "渋谷1-2-3", field: "住所"),
                   "赤い靴を検索して": .search("赤い靴"), "YouTubeで静かな音楽を検索して": .open(Finder_.siteSearch("youtube", "静かな音楽")!), "ウィキペディアで猫を調べて": .open(Finder_.siteSearch("wikipedia", "猫", language: "ja")!),
                   "取り消して": .undo(that: false), "元に戻して": .undo(that: false), "やり直して": .key("cmd+shift+z"), "これをコピーして": .key("cmd+c"), "コピー": .key("cmd+c"), "ここに貼り付けて": .key("cmd+v"), "切り取って": .key("cmd+x"), "すべて選択": .key("cmd+a"), "全部選んで": .key("cmd+a"),
                   "番号を表示して": .showNumbers, "番号を隠して": .hideNumbers, "5番": .number(5), "5番を押して": .number(5), "番号５": .number(5),
                   "仕事用プロファイルを使うことを覚えておいて": .remember("仕事用プロファイルを使う", here: false), "このアプリでは短い返事がいいと覚えて": .remember("短い返事がいい", here: true), "全部忘れて": .forgetAll,
                   "スクリーンショットを撮って": .screenshot, "レポートをダブルクリックして": .click(target: "レポート", how: "double"), "レポートを右クリックして": .click(target: "レポート", how: "right"), "ダウンロードが終わったら教えて": .watch("ダウンロードが終わったら"),
                   "件名を旅行の計画にして": .set(field: "件名", text: "旅行の計画")],
        steps: ["メモを開いて、新規メモを押して": ["メモを開いて", "新規メモを押して"], "計算機を開いて7を押して": ["計算機を開いて", "7を押して"], "計算機を開いてから7を押してください": ["計算機を開いて", "7を押してください"],
                "メモを開いて、新規メモを押して、牛乳と卵と入力して": ["メモを開いて", "新規メモを押して", "牛乳と卵と入力して"], "メモを開いたら新規メモを押して": ["メモを開いたら", "新規メモを押して"], "下にスクロールしてください。それからメールを開いて": ["下にスクロールしてください", "メールを開いて"]],
        ordinary: ["塩と胡椒", "サファリを開かないで", "ドアが開いています", "昨日メモを書きました", "電車は七時に出ます", "コーヒーが好きです", "覚えてる？", "日曜日は開いていますか"]),
    Speaks(code: "ko",
        open: ["메모 열어줘": "메모", "메모 앱을 열어 주세요": "메모", "메모 좀 열어줄래?": "메모", "사파리 열어": "사파리", "다운로드 폴더 열어줘": "다운로드", "유튜브로 가줘": "유튜브", "계산기 켜줘": "계산기", "메일로 전환해줘": "메일", "Safari 열어 줘": "Safari"],
        press: ["보내기 눌러줘": "보내기", "저장 버튼을 눌러 주세요": "저장", "7 눌러줘": "7", "칠을 눌러줘": "7", "다음을 클릭해줘": "다음", "볼드체 선택해줘": "볼드체"],
        keys: ["커맨드 시프트 T 눌러줘": "cmd+shift+t", "엔터 키를 눌러줘": "return", "이스케이프 눌러줘": "esc"],
        commands: ["아래로 스크롤해줘": .scroll(.down), "스크롤 내려줘": .scroll(.down), "조금 더 내려줘": .scroll(.down), "위로 스크롤해줘": .scroll(.up), "맨 위로 가줘": .scroll(.top), "맨 아래로 스크롤해줘": .scroll(.bottom),
                   "안녕하세요라고 입력해줘": .type(text: "안녕하세요", field: nil), "우유와 달걀 입력해줘": .type(text: "우유와 달걀", field: nil), "주소 칸에 세종로 12를 입력해줘": .type(text: "세종로 12", field: "주소"),
                   "빨간 신발 검색해줘": .search("빨간 신발"), "유튜브에서 조용한 음악 찾아줘": .open(Finder_.siteSearch("youtube", "조용한 음악")!), "위키백과에서 고양이를 검색해줘": .open(Finder_.siteSearch("wikipedia", "고양이", language: "ko")!),
                   "실행 취소": .undo(that: false), "되돌려줘": .undo(that: false), "다시 실행": .key("cmd+shift+z"), "이거 복사해줘": .key("cmd+c"), "복사": .key("cmd+c"), "여기에 붙여넣어줘": .key("cmd+v"), "잘라내기": .key("cmd+x"), "전체 선택": .key("cmd+a"), "모두 선택해줘": .key("cmd+a"),
                   "번호 보여줘": .showNumbers, "번호 숨겨줘": .hideNumbers, "5번": .number(5), "오번 눌러줘": .number(5), "5번 눌러줘": .number(5),
                   "업무용 프로필을 쓴다고 기억해줘": .remember("업무용 프로필을 쓴다", here: false), "이 앱에서는 짧은 답이 좋다고 기억해줘": .remember("짧은 답이 좋다", here: true), "전부 잊어줘": .forgetAll,
                   "스크린샷 찍어줘": .screenshot, "보고서를 더블클릭해줘": .click(target: "보고서", how: "double"), "보고서를 우클릭해줘": .click(target: "보고서", how: "right"), "다운로드 끝나면 알려줘": .watch("다운로드 끝나면"),
                   "제목을 여행 계획으로 바꿔줘": .set(field: "제목", text: "여행 계획")],
        steps: ["메모 열고 새로운 메모 눌러줘": ["메모 열고", "새로운 메모 눌러줘"], "계산기 열어줘. 그리고 7 눌러줘": ["계산기 열어줘", "7 눌러줘"], "계산기를 연 다음에 7을 눌러줘": ["계산기를 연", "7을 눌러줘"],
                "메모 열고 새로운 메모 누르고 우유와 달걀 입력해줘": ["메모 열고", "새로운 메모 누르고", "우유와 달걀 입력해줘"], "아래로 스크롤하고 메일 열어줘": ["아래로 스크롤하고", "메일 열어줘"]],
        ordinary: ["소금과 후추", "사파리 열지 마", "문이 열려 있어요", "어제 메모를 썼어요", "기차는 일곱 시에 출발해요", "커피를 좋아해요", "기억해?"]),
    Speaks(code: "zh",
        open: ["打开备忘录": "备忘录", "请打开备忘录应用": "备忘录", "可以打开Safari吗？": "Safari", "帮我打开下载文件夹": "下载", "打开 YouTube": "YouTube", "启动计算器": "计算器", "切换到邮件": "邮件", "把Safari打开": "Safari"],
        press: ["点击发送": "发送", "按一下保存按钮": "保存", "按7": "7", "按七": "7", "点击下一步": "下一步", "选择粗体": "粗体"],
        keys: ["按command shift T": "cmd+shift+t", "按回车键": "return", "按空格": "space", "按command加C": "cmd+c"],
        commands: ["向下滚动": .scroll(.down), "往下滑一点": .scroll(.down), "向上滚动": .scroll(.up), "回到顶部": .scroll(.top), "滚动到最下面": .scroll(.bottom),
                   "输入大家好": .type(text: "大家好", field: nil), "输入牛奶和鸡蛋": .type(text: "牛奶和鸡蛋", field: nil), "在地址栏里输入南京路12号": .type(text: "南京路12号", field: "地址"),
                   "搜索红色鞋子": .search("红色鞋子"), "在YouTube上搜索安静的音乐": .open(Finder_.siteSearch("youtube", "安静的音乐")!), "用谷歌搜一下天气": .open(Finder_.siteSearch("google", "天气")!), "在维基百科搜索猫": .open(Finder_.siteSearch("wikipedia", "猫", language: "zh")!),
                   "撤销": .undo(that: false), "重做": .key("cmd+shift+z"), "复制这个": .key("cmd+c"), "复制": .key("cmd+c"), "粘贴到这里": .key("cmd+v"), "剪切": .key("cmd+x"), "全选": .key("cmd+a"),
                   "显示数字": .showNumbers, "隐藏数字": .hideNumbers, "5号": .number(5), "点击五号": .number(5), "编号5": .number(5),
                   "记住我用工作资料": .remember("我用工作资料", here: false), "在这个应用里，记住我喜欢简短的回答": .remember("我喜欢简短的回答", here: true), "忘记一切": .forgetAll,
                   "截个图": .screenshot, "双击报告": .click(target: "报告", how: "double"), "右键点击报告": .click(target: "报告", how: "right"), "下载完成后告诉我": .watch("下载完成后"),
                   "把主题改成旅行计划": .set(field: "主题", text: "旅行计划")],
        steps: ["打开备忘录，然后点击新建备忘录": ["打开备忘录", "点击新建备忘录"], "先打开计算器再按7": ["先打开计算器", "按7"], "打开备忘录，点击新建备忘录，然后输入牛奶和鸡蛋": ["打开备忘录", "点击新建备忘录", "输入牛奶和鸡蛋"],
                "输入牛奶然后按回车": ["输入牛奶", "按回车"], "向下滚动，然后打开邮件": ["向下滚动", "打开邮件"]],
        ordinary: ["盐和胡椒", "不要打开Safari", "门开着", "昨天我写了一条备忘录", "火车七点出发", "我喜欢咖啡", "别打开邮件"]),
]


@Test(arguments: languages.map(\.code)) func understandsRequestsIn(_ code: String) {
    let l = languages.first { $0.code == code }!
    Words.$ownCodes.withValue([code]) {
        for (said, name) in l.open { #expect(Language.instant(said) == .open(name), "\(code): \(said) -> \(String(describing: Language.instant(said)))") }
        for (said, name) in l.press {
            #expect(Language.instant(said) == nil, "\(code): \(said) -> \(String(describing: Language.instant(said)))")
            #expect(Language.exact(said, in: [c("Other"), c(name), c("Something else")])?.label == name, "\(code): \(said)")
            #expect(Language.onlyAPress(said), "\(code): \(said)")
        }
        for (said, keys) in l.keys { #expect(Language.instant(said) == .key(keys), "\(code): \(said) -> \(String(describing: Language.instant(said)))") }
        for (said, does) in l.commands { #expect(Language.instant(said) == does, "\(code): \(said) -> \(String(describing: Language.instant(said)))") }
        for (said, steps) in l.steps { #expect(Language.steps(said) == steps, "\(code): \(said) -> \(Language.steps(said))") }
        for said in l.ordinary {
            #expect(Language.instant(said) == nil, "\(code): \(said) -> \(String(describing: Language.instant(said)))")
            #expect(Language.steps(said).count == 1, "\(code): \(said) -> \(Language.steps(said))")
        }
        // English keeps working on a Mac in this language.
        #expect(Language.instant("open Notes") == .open("Notes") && Language.instant("scroll down") == .scroll(.down) && Language.instant("undo") == .undo(that: false) && Language.instant("number 5") == .number(5))
        #expect(Language.steps("open Calculator then press seven") == ["open Calculator", "press seven"])
        #expect(Language.exact("press Send", in: [c("Send"), c("Other")])?.label == "Send")
    }
}

/// On a Mac set to English, people still speak their own language, and English words stay English.
@Test func otherLanguagesOnAnEnglishMac() {
    Words.$ownCodes.withValue(["en"]) {
        for l in languages {
            // "Abra" is Spanish and Portuguese, and "start" is Dutch too, so "o" or "de" may still be there. Looking for the app leaves it out.
            for (said, name) in l.open where said != "passe à Mail" { #expect([said].contains { if case .open(let got)? = Language.instant($0) { return got == name || Words.bare(got).contains(name) } else { return false } }, "\(l.code): \(said) -> \(String(describing: Language.instant(said)))") }
            for (said, steps) in l.steps { #expect(Language.steps(said) == steps, "\(l.code): \(said) -> \(Language.steps(said))") }
            for said in l.ordinary { #expect(Language.instant(said) == nil, "\(l.code): \(said) -> \(String(describing: Language.instant(said)))") }
        }
    }
    // English that looks like a command somewhere else: "tape" is "type" in French, "role" is "scroll" in Portuguese.
    let english = ["tape measure", "active users", "note to self", "role of the manager", "lance armstrong", "cole porter", "corte madera", "change the subject", "copie", "cole", "come back to this later", "hay fever",
                   "Save", "Send", "Bold", "Print", "Reload", "Done", "reply to the last email", "make it bigger", "export this as a pdf", "salt and pepper", "the menu and the bill", "close the window and the tab"]
    for codes in [["en"], ["de"], ["ja"], ["hi"], ["en", "it"], ["en", "ko"]] {
        Words.$ownCodes.withValue(codes) {
            for s in english { #expect(Language.instant(s) == nil && Language.steps(s).count == 1, "\(codes): \(s) -> \(String(describing: Language.instant(s))) \(Language.steps(s))") }
        }
    }
    Words.$ownCodes.withValue(["en"]) {
        #expect(!Language.teaches("come back to this later") && !Language.isQuestion("come back to this later") && !Language.asksToRemember("open the standard edition"))
    }
}

/// Turning on and off goes only to a switch: "关闭窗口" must not open the Window menu.
@Test func switchesInEveryLanguage() {
    let on = ["de": "schalte Bluetooth ein", "es": "activa Bluetooth", "fr": "active Bluetooth", "it": "attiva Bluetooth", "nl": "zet Bluetooth aan", "pt": "ative Bluetooth", "hi": "Bluetooth चालू करो", "ja": "Bluetoothをオンにして", "ko": "Bluetooth 켜줘", "zh": "打开Bluetooth"]
    let off = ["de": "schalte Bluetooth aus", "es": "desactiva Bluetooth", "fr": "désactive Bluetooth", "it": "disattiva Bluetooth", "nl": "zet Bluetooth uit", "pt": "desative Bluetooth", "hi": "Bluetooth बंद करो", "ja": "Bluetoothをオフにして", "ko": "Bluetooth 꺼줘", "zh": "关闭Bluetooth"]
    let tab = c("Bluetooth", "Tab"), box = c("Bluetooth", "Switch", value: "1")
    for (code, said) in on { Words.$ownCodes.withValue([code]) { #expect(Language.turns(said) == true && Language.exact(said, in: [box])?.label == "Bluetooth", "\(said)") } }
    for (code, said) in off {
        Words.$ownCodes.withValue([code]) {
            #expect(Language.turns(said) == false && Language.exact(said, in: [box])?.label == "Bluetooth" && Language.exact(said, in: [tab]) == nil, "\(said)")
            // Something that is on is only turned off after a yes.
            #expect(Risk.reason(box, request: said) == "turn off", "\(said)")
        }
    }
    #expect(Language.turns("turn on Bluetooth") == true && Language.turns("turn off Bluetooth") == false && Language.turns("press Bluetooth") == nil)
}

@Test func namesAndSentencesInEveryLanguage() {
    // The person wants to be shown, asks something, or wants it kept for next time.
    let shown = ["de": "Wie öffne ich Notizen?", "es": "¿Cómo abro Notas?", "fr": "Comment ouvrir Notes ?", "it": "Come apro Note?", "nl": "Hoe open ik Notities?", "pt": "Como abro o Notas?", "hi": "नोट्स कैसे खोलें?", "ja": "メモの開き方を教えて", "ko": "메모 어떻게 열어?", "zh": "怎么打开备忘录？"]
    let asked = ["de": "Was steht hier", "es": "Qué dice aquí", "fr": "Quel est le total", "it": "Quanto costa", "nl": "Wat staat hier", "pt": "Quanto custa", "hi": "यह क्या है", "ja": "合計はいくらですか", "ko": "합계가 얼마예요", "zh": "总共多少钱"]
    let kept = ["de": "Nimm ab jetzt immer das Arbeitsprofil", "es": "usa siempre el perfil de trabajo", "fr": "utilise toujours le profil Travail", "it": "usa sempre il profilo di lavoro", "nl": "gebruik altijd het werkprofiel", "pt": "use sempre o perfil de trabalho", "hi": "हमेशा वर्क प्रोफ़ाइल इस्तेमाल करो", "ja": "いつも仕事用プロファイルを使って", "ko": "항상 업무용 프로필 써줘", "zh": "以后都用工作资料"]
    for l in languages {
        Words.$ownCodes.withValue([l.code]) {
            #expect(Language.teaches(shown[l.code]!) && Language.instant(shown[l.code]!) == nil, "\(shown[l.code]!)")
            #expect(Language.isQuestion(asked[l.code]!) && Language.instant(asked[l.code]!) == nil, "\(asked[l.code]!)")
            #expect(Language.asksToRemember(kept[l.code]!) && Language.instant(kept[l.code]!) == nil, "\(kept[l.code]!)")
            for (said, _) in l.press { #expect(!Language.teaches(said) && !Language.asksToRemember(said), "\(said)") }
        }
    }
    // Typed only when it was said, also where words have no spaces between them.
    #expect(Language.wasSaid("牛乳", in: "牛乳と入力して") && Language.wasSaid("우유", in: "우유를 입력해줘") && Language.wasSaid("牛奶", in: "输入牛奶"))
    #expect(!Language.wasSaid("卵", in: "牛乳と入力して") && !Language.wasSaid("milk", in: "牛乳と入力して") && !Language.wasSaid("乳", in: "牛乳と入力して"))
    // Boxes, by what they are called.
    #expect(Language.isSearch("Suche") && Language.isSearch("検索") && Language.isSearch("Rechercher sur YouTube") && Language.isSearch("搜索邮件") && !Language.isSearch("Nachricht"))
    #expect(Language.isAddress("Adress- und Suchleiste") && Language.isAddress("アドレスと検索バー") && Language.isAddress("主页地址") && Language.isAddress("Address and search bar") && !Language.isAddress("Suche"))
    #expect(Language.isWayOut("Alle ablehnen") && Language.isWayOut("すべて拒否") && Language.isWayOut("Skip Ad") && !Language.isWayOut("Alle akzeptieren"))
    // The way out stays on the short list, and a name in the request comes first.
    let many = (0..<80).map { c("項目\($0)") } + [c("送信"), c("すべて拒否")]
    let short = Language.shortlist(many, for: "送信を押して", limit: 20).map(\.label)
    #expect(short.contains("送信") && short.contains("すべて拒否"))
}

/// Apps, folders and websites by the names they have in each language. Apple's own apps carry theirs, whatever language the Mac is in.
@Test func opensAppsByTheirLocalNames() {
    let apps = Finder_.installed()
    guard apps["calculator"] != nil, apps["notes"] != nil else { return }
    for n in ["Rechner", "Calculadora", "Calculatrice", "Calcolatrice", "Rekenmachine", "計算機", "계산기", "计算器"] { #expect(Finder_.resolve(n, apps: apps)?.name == "Calculator", "\(n)") }
    for n in ["Notizen", "die Notizen-App", "メモ", "メモアプリ", "메모", "备忘录", "नोट्स", "Notes"] { #expect(Finder_.resolve(n, apps: apps)?.name == "Notes", "\(n)") }
    for n in ["Schreibtisch", "Escritorio", "Bureau", "Scrivania", "Bureaublad", "Mesa", "デスクトップ", "데스크탑", "桌面", "डेस्कटॉप"] { #expect(Finder_.resolve(n, apps: apps)?.name == "Desktop", "\(n)") }
    #expect(Finder_.resolve("apple punkt com", apps: apps)?.name == "apple.com" && Finder_.resolve("apple点com", apps: apps)?.name == "apple.com" && Finder_.resolve("Punkt", apps: apps) == nil)
}

/// Saying no to cookies needs no question in any language. Anything that only looks like it still does.
@Test func cookiesCanBeDeclinedInEveryLanguage() {
    let boxes: [(no: String, yes: String, about: String)] = [
        ("Alle ablehnen", "Alle akzeptieren", "Wir verwenden Cookies und Daten"), ("Alle Cookies ablehnen", "Alle Cookies akzeptieren", "Diese Website verwendet Cookies."),
        ("Rechazar todo", "Aceptar todo", "Usamos cookies y datos"), ("Tout refuser", "Tout accepter", "Nous utilisons des cookies"), ("Continuer sans accepter", "Accepter", "Cookies et traceurs"),
        ("Rifiuta tutto", "Accetta tutto", "Utilizziamo i cookie"), ("Alles afwijzen", "Alles accepteren", "We gebruiken cookies"), ("Rejeitar tudo", "Aceitar tudo", "Usamos cookies e dados"),
        ("सभी अस्वीकार करें", "सभी स्वीकार करें", "हम कुकीज़ का इस्तेमाल करते हैं"), ("すべて拒否", "すべて同意する", "Cookieとデータを使用します"), ("모두 거부", "모두 수락", "쿠키를 사용합니다"), ("全部拒绝", "全部接受", "我们使用Cookie")]
    for b in boxes {
        #expect(Policy.declinesConsent(b.no, choices: [b.yes, b.no], words: b.about), "\(b.no)")
        #expect(!Policy.declinesConsent(b.yes, choices: [b.yes, b.no], words: b.about), "\(b.yes) is a yes")
        #expect(!Policy.declinesConsent(b.no, choices: [b.no], words: b.about), "\(b.no) with no yes beside it")
    }
    // Invitations and requests, in words a consent box can have too.
    for (no, yes, about) in [("Ablehnen", "Annehmen", "Schulung Datenschutz, Freitag 13 Uhr Benachrichtigung"), ("Refuser", "Accepter", "Réunion de suivi, vendredi 13 h"), ("Rechazar", "Aceptar", "Reunión de seguimiento, notificaciones"),
                             ("Weiger", "Accepteer", "Sam wil je volgen"), ("거절", "수락", "회의 알림 10분 전"), ("拒否", "承諾", "会議 通知 10分前"), ("拒绝", "接受", "跟踪会议 通知"), ("Rifiuta", "Accetta", "Riunione sulla pubblicità"), ("Recusar", "Aceitar", "Pedido de reembolso")] {
        #expect(!Policy.declinesConsent(no, choices: [no, yes], words: about), "\(about)")
    }
    // The yes and the no have to belong together.
    #expect(!Policy.declinesConsent("Ablehnen", choices: ["Aceptar"], words: "Cookies") && !Policy.declinesConsent("Anfrage ablehnen", choices: ["Annehmen"], words: "Cookies"))
}

/// Saying no to somebody asks first in every language, also with a consent box's words near it: an invitation to talk about
/// privacy or cookies, a friend request, an expense, a tracked change.
@Test func sayingNoToSomebodyAsksInEveryLanguage() {
    let asks: [(no: String, yes: String, about: [String])] = [
        ("Decline", "Accept", ["Privacy training, Friday", "Team sync. Notifications: 10 minutes before", "Newsletter planning, Friday", "Meeting: how our site uses cookies", "Cookie swap, December 12", "We use cookies in class, 1 PM", "Sam sent a request. This site uses cookies"]),
        ("Ablehnen", "Annehmen", ["Schulung Einwilligung, Freitag", "Newsletter-Planung, Freitag", "Tracking der Sendung", "Besprechung: So verwenden wir Cookies", "Plätzchen und Cookies, 12. Dezember", "Wir verwenden Cookies, 13 Uhr"]),
        ("Rechazar", "Aceptar", ["Formación sobre consentimiento, viernes", "Plan de la newsletter", "Reunión: cómo usamos cookies", "Taller de cookies, 12 de diciembre", "Usamos cookies, 13:00"]),
        ("Refuser", "Accepter", ["Formation consentement, vendredi", "Point newsletter", "Réunion : comment nous utilisons les cookies", "Atelier cookies, 12 décembre", "Nous utilisons des cookies, 13 h"]),
        ("Rifiuta", "Accetta", ["Corso sul consenso, venerdì", "Piano newsletter", "Riunione: come usiamo i cookie", "Laboratorio di cookie, 12 dicembre", "Utilizziamo i cookie, 13:00"]),
        ("Weiger", "Accepteer", ["Sam vraagt toestemming", "Nieuwsbrief plannen, vrijdag", "Vergadering: zo gebruiken we cookies", "Cookies bakken, 12 december", "We gebruiken cookies, 13 uur"]),
        ("Recusar", "Aceitar", ["Formação sobre consentimento, sexta", "Plano da newsletter", "Reunião: como usamos cookies", "Oficina de cookies, 12 de dezembro", "Usamos cookies, 13h"]),
        ("अस्वीकार करें", "स्वीकार करें", ["सहमति पर प्रशिक्षण, शुक्रवार", "न्यूज़लेटर योजना", "मीटिंग: हम कुकीज़ का इस्तेमाल कैसे करते हैं", "कुकीज़ बनाना, 12 दिसंबर", "हम कुकीज़ का इस्तेमाल करते हैं, 1 बजे"]),
        ("拒否", "承諾", ["ニュースレターの企画、金曜日", "トラッキングの勉強会", "会議：Cookieの使用について", "クッキー作り、12月12日", "Cookieを使用します 13時"]),
        ("거절", "수락", ["뉴스레터 기획, 금요일", "맞춤형 광고 교육", "회의: 쿠키 사용 방법", "쿠키 만들기, 12월 12일", "쿠키를 사용합니다 13시"]),
        ("拒绝", "接受", ["新闻通讯策划，星期五", "个性化广告培训", "会议：我们如何使用Cookie", "做Cookie，12月12日", "我们使用Cookie 13点"])]
    for a in asks { for about in a.about { #expect(!Policy.declinesConsent(a.no, choices: [a.yes, a.no], words: about), "\(a.no): \(about)") } }
    // A third answer is an invitation's, whatever is near it.
    for (no, yes, maybe) in [("Decline", "Accept", "Maybe"), ("Decline", "Accept", "Propose new time"), ("Ablehnen", "Annehmen", "Vielleicht"), ("Rechazar", "Aceptar", "Quizás"), ("Refuser", "Accepter", "Peut-être"), ("Rifiuta", "Accetta", "Forse"), ("Weiger", "Accepteer", "Misschien"),
                             ("Recusar", "Aceitar", "Talvez"), ("अस्वीकार करें", "स्वीकार करें", "शायद"), ("拒否", "承諾", "仮承諾"), ("거절", "수락", "미정"), ("拒绝", "接受", "待定")] {
        #expect(!Policy.declinesConsent(no, choices: [yes, maybe, no], words: "We use cookies. Wir verwenden Cookies. Usamos cookies. Nous utilisons des cookies. Cookieを使用します。쿠키를 사용합니다. 我们使用Cookie"), "\(maybe)")
    }
    // An answer an invitation can have too needs cookies near it: none of the other words are enough, in any language.
    for w in Words.all {
        for no in w.refuse where !Words.onlyConsent.contains(Words.plain(no)) {
            for about in w.consent where !Words.cookies.contains(about) { #expect(!Policy.declinesConsent(no, choices: w.agree, words: about), "\(w.code): \(no), \(about)") }
        }
    }
    // Blocking a person, a tracked change in a document, and a longer name that says what is turned down.
    #expect(!Policy.declinesConsent("Block Sam", choices: ["Allow notifications", "Block Sam"], words: "Notifications"))
    #expect(!Policy.declinesConsent("Block", choices: ["Accept", "Block"], words: "Sam wants to message you. Privacy"))
    #expect(!Policy.declinesConsent("Reject", choices: ["Accept", "Reject"], words: "Tracking") && !Policy.declinesConsent("Reject All Changes", choices: ["Accept All Changes"], words: "Tracking"))
    #expect(!Policy.declinesConsent("Decline invitation", choices: ["Accept invitation"], words: "We use cookies"))
}
/// The boxes that need no question still have none.
@Test func consentBoxesStillNeedNoQuestion() {
    for (no, yes, about) in [
        ("Decline", "Accept", "This website uses cookies to improve your experience."), ("Reject", "Accept & close", "We and our partners use technologies such as cookies"), ("Reject all", "Accept all", "We value your privacy"),
        ("Reject all", "Accept all", "We use cookies. Upcoming meeting, 10:30"), ("Decline optional cookies", "Allow all cookies", "Allow the use of cookies?"), ("Reject non-essential cookies", "Accept all cookies", "Cookies on this site"), ("Reject all #2", "Accept all #2", "We use cookies"),
        ("Block", "Allow", "example.com wants to Show notifications"), ("Don’t Allow", "Allow", "“Notes” Would Like to Send You Notifications"),
        ("Ablehnen", "Akzeptieren", "Diese Website verwendet Cookies."), ("Nicht erlauben", "Erlauben", "Tracking durch diese App"), ("Rechazar", "Aceptar", "Este sitio utiliza cookies"), ("Refuser", "Accepter", "Ce site utilise des cookies"), ("Rifiuta", "Accetta", "Questo sito utilizza cookie"),
        ("Weigeren", "Accepteren", "Deze site gebruikt cookies"), ("Rejeitar", "Aceitar", "Este site usa cookies"), ("अस्वीकार करें", "स्वीकार करें", "यह साइट कुकीज़ का उपयोग करती है"), ("拒否する", "同意する", "当サイトではクッキーを利用しています"), ("거부", "동의", "이 사이트는 쿠키를 사용합니다"), ("拒绝", "接受", "本网站使用Cookie")] {
        #expect(Policy.declinesConsent(no, choices: [yes, no], words: about), "\(no): \(about)")
    }
    // "No thanks" to a newsletter was never a question: nothing is turned down that somebody waits for.
    for no in ["No thanks", "Not now", "Nein danke", "Nicht jetzt", "No, gracias", "Ahora no", "Non merci", "Pas maintenant", "No grazie", "Non ora", "Nee, bedankt", "Niet nu", "Não, obrigado", "Agora não", "नहीं, धन्यवाद", "अभी नहीं", "いいえ、結構です", "今はしない", "아니요, 괜찮습니다", "나중에", "不用了", "以后再说"] {
        #expect(Risk.reason(Control(role: "Button", label: no), request: "close this") == nil, "\(no)")
    }
}
/// The same through a press by the AI, going by what is around the button. Here because it depends on when LordMouse asks,
/// which the other tests in PolicyTests change for a moment.
extension PolicyTests {
    @Test func theAIAsksBeforeItDeclinesAnInvitation() async {
        func at(_ role: String, _ label: String, _ x: Double, _ y: Double) -> Control { Control(role: role, label: label, frame: CGRect(x: x, y: y, width: 90, height: 30)) }
        for (words, asks) in [("Privacy training, Friday", true), ("Notifications: 10 minutes before", true), ("This site uses cookies.", false)] {
            let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
            nonisolated(unsafe) var asked = 0
            a.confirm = { _ in asked += 1; return false }
            a.hands = { c, _, _ in .worked("Pressed \(c.named)") }
            a.controls = [1: at("Text", words, 100, 100), 2: at("Button", "Accept", 100, 150), 3: at("Button", "Decline", 200, 150)]
            let d = await a.perform(.init(id: "1", name: "press", input: ["id": 3]), pid: -1)
            #expect(asked == (asks ? 1 : 0) && d.text == (asks ? "The user said no." : "Pressed Decline"), "\(words)")
        }
    }
}

@Test func readsScreensInEveryLanguage() {
    // Return only searches here, so it needs no question. A form's address box is not a browser's.
    for y in ["Suche", "Adress- und Suchleiste", "Barra de direcciones y de búsqueda", "Barre d’adresse et de recherche", "Cerca", "Cerca nella posta", "Zoek", "Adres- en zoekbalk", "Barra de endereço e de pesquisa", "पता और सर्च बार", "アドレス検索バー", "주소창 및 검색창", "地址和搜索栏"] {
        #expect(Agent.searchish(Control(role: "TextField", label: y)), "\(y)")
    }
    for n in ["Lieferadresse", "Adresse", "Dirección de envío", "Cerca de ti", "Indirizzo", "Bezorgadres", "Endereço", "お届け先住所", "배송 주소", "收货地址", "Nachricht", "メッセージ", "메시지", "消息"] {
        #expect(!Agent.searchish(Control(role: "TextField", label: n)), "\(n)")
    }
    for y in ["Mehr anzeigen", "Ver más", "Voir plus", "Mostra altro", "Toon meer", "Ver mais", "और दिखाएँ", "もっと見る", "더 보기", "查看更多", "下一页"] { #expect(Agent.leadsOn(y), "\(y)") }
    for n in ["Weiter", "Siguiente", "Suivant", "Avanti", "Volgende", "Mehr", "Más", "次へ", "다음", "更多"] { #expect(!Agent.leadsOn(n), "\(n)") }
    for y in ["Die Notiz ist hier nicht zu sehen.", "No veo esa nota.", "Je ne vois pas cette note.", "Non vedo questa nota.", "Ik zie die notitie niet.", "Não vejo essa nota.", "यह नोट यहाँ नहीं है।", "そのメモは見つかりません。", "그 메모가 없습니다.", "这里没有这条备忘录。"] { #expect(Agent.notFound(y), "\(y)") }
    for n in ["Welche Notiz meinst du?", "¿Qué nota quieres?", "Quelle note voulez-vous ?", "Quale nota intendi?", "Welke notitie bedoel je?", "Qual nota você quer?", "कौन सा नोट?", "どのメモですか？", "어느 메모인가요?", "你指的是哪条备忘录？"] {
        #expect(!Agent.notFound(n) && Agent.asks(n), "\(n)")
    }
    // The Trash asks, whatever it is called.
    for t in ["Papierkorb", "Papelera", "Corbeille", "Cestino", "Prullenmand", "Lixo", "ट्रैश", "ゴミ箱", "휴지통", "废纸篓"] { #expect(Risk.reason(Control(role: "Button", label: t), request: "") == "trash", "\(t)") }
    // A website that was named needs no question, also with no space around it. Part of a name is still not the name.
    #expect(!Policy.webNeedsOK(URL(string: "https://apple.com")!, goal: "apple.comを開いて") && !Policy.webNeedsOK(URL(string: "https://apple.com")!, goal: "打开apple.com") && !Policy.webNeedsOK(URL(string: "https://apple.com")!, goal: "apple.com을 열어줘"))
    #expect(Policy.webNeedsOK(URL(string: "https://le.com")!, goal: "apple.comを開いて") && Policy.webNeedsOK(URL(string: "https://apple.com")!, goal: "notapple.comを開いて"))
}

/// Return in a real search box only searches. In a form, a chat or a box with several lines it can send, so there it asks.
@Test func onlyRealSearchBoxesCount() {
    func box(_ label: String, _ role: String = "TextField") -> Bool { Agent.searchish(Control(role: role, label: label)) }
    let search = ["Search", "Search mail", "Search or enter website name", "Address and search bar", "Smart Search Field", "Search with Google or enter address", "Google search", "Search in #general", "Address bar", "Find in page", "Filter", "Go to folder",
                  "Adress- und Suchleiste", "Intelligentes Suchfeld", "Adressleiste", "Barra de direcciones y de búsqueda", "Buscar en Gmail", "Barre d’adresse et de recherche", "Rechercher sur YouTube", "Barra degli indirizzi e di ricerca", "Cerca nella posta",
                  "Adres- en zoekbalk", "Zoek in e-mail", "Barra de endereço e de pesquisa", "Pesquisar e-mail", "पता और खोज बार", "ईमेल खोजें", "アドレスと検索バー", "メールを検索", "アドレスバー", "주소창 및 검색창", "메일 검색", "地址和搜索栏", "搜索邮件", "地址栏"]
    for s in search { #expect(box(s), "\(s)") }
    let not = ["Email address", "Shipping address", "Billing address", "Message to #research", "Research", "Message #search", "Message search-team", "Image URL", "How did you find us?", "Card number", "Message Sam", "Reply",
               "E-Mail-Adresse", "Lieferadresse", "Nachricht an #suche", "Dirección de envío", "Correo electrónico", "Mensaje para #busqueda", "Adresse e-mail", "Adresse de livraison", "Envoyer un message à #recherche", "Indirizzo e-mail", "Indirizzo di spedizione", "Messaggio a #ricerca",
               "E-mailadres", "Bezorgadres", "Bericht naar #zoek", "Endereço de entrega", "Mensagem para #busca", "ईमेल पता", "#खोज को संदेश भेजें", "メールアドレス", "お届け先の住所", "検索チームへのメッセージ", "이메일 주소", "배송 주소", "검색팀에게 메시지 보내기", "电子邮件地址", "收货地址", "给搜索组发消息"]
    for s in not { #expect(!box(s), "\(s)") }
    #expect(box("Anything", "SearchField") && box("Search", "ComboBox"))
    #expect(!box("Search", "TextArea") && !box("検索", "TextArea") && !box("Suche", "TextArea"))
}
