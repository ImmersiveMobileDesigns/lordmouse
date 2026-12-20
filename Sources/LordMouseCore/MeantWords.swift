/// The words `Meant` goes by.
enum MeantWords {
    private static func set(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }

    /// Things on a computer, or that people ask one about.
    static let pc = set("""
        app application program software window tab page site website web webpage internet online browser chrome edge firefox brave google youtube gmail
        outlook email mail inbox message chat whatsapp telegram slack teams discord skype facebook instagram twitter linkedin reddit netflix spotify amazon
        excel powerpoint notepad paint pages numbers keynote textedit xcode calculator calendar setting panel file folder document doc pdf spreadsheet sheet slide presentation picture photo image
        video movie film song music playlist album artist audio sound volume brightness screen display monitor keyboard mouse cursor pointer printer camera
        webcam microphone mic speaker headphone bluetooth wifi network vpn password account profile login link url button menu icon toolbar taskbar desktop
        laptop computer mac macbook macos pc windows finder safari dock download upload update notification popup ad cookie comment post reel channel subscription cart checkout form field text
        font paragraph cell column row chart graph code repo repository branch commit terminal error bug server database dashboard admin build deployment
        session claude chatgpt ai prompt weather news map direction translation timer alarm reminder task todo list note screenshot recording subtitle caption
        fullscreen theme mode wallpaper background battery storage disk drive memory usb shortcut clipboard search result history bookmark version feature
        report analysis analytics data invoice meeting event contact attachment draft reply number date word sentence line title heading label dropdown
        checkbox box project ticket issue request request workflow lordmouse article recipe flight hotel price stock score match address keypad emoji sticker
        status story feed platform spelling grammar typo summary synonym joke riddle percent recycle trash episode dictation
        """)
    /// Parts of a page or a window, which a task goes through step by step.
    static let stepsOn = set("""
        popup page link attachment button icon menu tab box form field cell row column checkbox dropdown heading title list result price word line ad cookie
        text font
        """)
    /// What is made as a part of something bigger, most likely of what is being worked on.
    static let parts = set("""
        slide folder photo summary section paragraph chapter sheet table comment sentence chart graph footer header signature subject caption bullet reply
        draft
        """)
    /// When something is, and not where in a page or how often in a list.
    static let days = set("""
        january february march april may june july august september october november december spring summer autumn winter quarter day morning afternoon
        evening night week weekday weekend month year monday tuesday wednesday thursday friday saturday sunday today tomorrow
        """)
    /// Said to a computer, and hardly ever to a person.
    static let pcVerbs = set("""
        click press tap type scroll zoom search google minimize minimise maximize maximise refresh reload undo redo copy paste download upload install
        uninstall reinstall mute unmute rename save print highlight launch restart reboot sort filter export import duplicate archive subscribe unsubscribe
        forward compose skip rewind pause play replay resume enable disable toggle tick untick uncheck select deselect unselect record bookmark pin unpin edit
        delete remove erase create generate convert translate summarize summarise transcribe schedule reschedule insert crop resize rotate expand collapse
        hide unhide unlock publish tweet format navigate browse sync attach snooze draft scan shuffle run execute log sign enter submit quit exit multiply
        subtract divide trim capitalize capitalise dictate audit
        """)
    /// Said to either, and most often about a thing on screen when it is said to LordMouse.
    static let verbs = set("""
        open close show find read write send change move check fix add turn make start stop switch compare count list describe explain clear fill book buy
        order update choose pick cancel continue increase decrease reduce raise lower set give reply answer post share connect disconnect organize organise
        arrange plan calculate define spell correct improve call rewrite shorten replace swap split merge join combine mark draw finish complete track remind
        email message text dial name label enlarge shrink brighten dim darken lock test verify confirm accept reject decline dismiss ignore apply display view
        preview present shut drop drag center align indent underline reserve recommend suggest prepare outline proofread estimate solve empty include exclude
        omit repeat
        """)
    /// The ones among them that people do with their hands, or tell each other to do. Without a thing on a computer they are said to a person as often.
    static let byHand = set("""
        open close shut lock turn give move check fix drop pick answer start finish lower raise set count buy order join stop dim empty call repeat
        """)
    /// Said to either, and more often to a person.
    static let loose = set("""
        pay go look get take put bring keep leave let try use help tell ask say speak talk see watch listen wait hold do have be think remember forget cut hit
        work stay follow pull push know learn hear start begin wake
        """)
    /// Said to people.
    static let human = set("""
        come sit stand relax calm hurry imagine trust believe sleep eat drink wash cook wear feed touch pass ride walk throw catch sing dance smile cry worry
        pray behave hug kiss lie meet clean stir taste smell breathe jump
        """)
    /// What people talk about with each other, and a computer has no part in.
    static let life = set("""
        door lunch dinner breakfast food tea coffee chai water milk sugar salt bread rice egg pizza chair sofa bed kitchen bathroom toilet bedroom car bike
        bus taxi keys bag shoe shirt clothes jacket umbrella kid baby son daughter mom mum mummy dad papa father mother brother sister uncle aunt auntie wife
        husband grandma grandpa grandad granddad granny grandmother grandfather cousin nephew niece friend dog cat house school college market shop gym
        hospital doctor medicine fridge fan ac lamp plate spoon knife glass cup bottle garbage dishes laundry hand head leg eye hair face minute moment break
        hug kiss ride walk sleep bath shower birthday wedding party weekend holiday office boss life love money oven stove kettle heater heating tap light
        candle soup vegetable homework toy tie bucket flower remote cooker microwave dustbin rubbish laundry store candy chocolate biscuit snack seat
        whiteboard
        """)
    /// What people open that isn't on a screen, besides what is in `LIFE`.
    static let opened = set("""
        curtain blind shutter gate garage box jar tin can packet parcel envelope letter present gift suitcase drawer cupboard wardrobe cabinet lid cap cork
        wine beer champagne book mouth arm fist purse wallet tent hatch trunk boot bonnet lock latch safe freezer sunroof valve crisps nuts restaurant bar
        sauce tray package chip juice lift locker
        """)
    /// What is put into a house, besides what is in `LIFE` and `OPENED`.
    static let builtIn = set("""
        washing dishwasher washer dryer geyser boiler chimney purifier elevator tile mirror shelf carpet roof ceiling sink pipe plumbing wiring
        """)
    /// Which of two or more: "a cheaper flight", "an earlier one". "Later" can say when as well.
    static let ofTwo = set("""
        cheaper better nicer faster shorter longer smaller bigger larger earlier newer older closer nearer quicker easier simpler higher lower lighter darker
        brighter louder quieter warmer cooler safer softer stronger cleaner clearer thinner thicker wider narrower deeper taller fewer
        """)
    /// Who a picture is of when it is shown to somebody: "Look at this photo of my son".
    static let kin = set("""
        baby toddler newborn kid son daughter wife husband mom mum mummy dad papa mother father brother sister uncle aunt auntie grandma grandpa grandad
        granddad granny grandmother grandfather cousin nephew niece friend
        """)
    /// What a window has to do with when it isn't on a screen.
    static let room = set("""
        boiling freezing hot cold stuffy chilly warm air fresh breeze rain raining noise smell mosquito outside inside room car
        """)
    /// What people get by asking a computer as well, though they talk about it.
    static let ordered = set("""
        taxi cab pizza grocery groceries medicine shoe shirt clothes jacket umbrella bag gift flower doctor dentist appointment
        """)
    /// What an answer can be.
    static let answers = set("""
        idea list example tip option reason suggestion recommendation plan overview summary explanation name quote answer total detail information info advice
        """)
    /// Someone else than LordMouse and the person speaking.
    static let others = set("""
        he she him her his hers they them their theirs we us our ours everybody everyone somebody nobody guys folks bro dude bhai yaar sir madam honey darling
        """)
    /// "Who is his wife?" can be asked of LordMouse, after it told something about him.
    static let family = set("""
        wife husband son daughter mother father brother sister kid baby dog cat house school
        """)
    /// Somebody they talk about, and not with.
    static let third = set("""
        he she him her his hers they them their theirs
        """)
    static let be = set("""
        is are was were has had will would did does said told went came got am been knew thought heard
        """)
    /// How a sentence about something past begins.
    static let past = set("""
        went told said saw got came took did was were had heard thought knew met bought ate left called been gone done
        """)
    static let asking = set("""
        what who whose whom which when where why how is are was were does do did has have can could should would will shall am may might
        """)
    /// What stands in front and says nothing.
    static let leads = set("""
        ok okay please hey hi hello now just so and then also well actually yeah yes yep yup no nope nah um uh oh ah hmm mm mmm mhm hm huh aha ooh ha haha
        alright cool great fine maybe perhaps kindly but because anyway finally
        """)
    /// A sentence doesn't end in one of these: what was heard is a piece of one, or none at all.
    static let cutOff = set("""
        a an the of to and but or if with into for from at my your our his her their because than very
        """)
    /// Words that ask for nothing by themselves, and what goes with them.
    static let thanks = set("""
        thanks thank great nice perfect awesome cool good wow fine excellent amazing hmm oh right exactly sure yeah yes yep ok okay alright lovely beautiful
        brilliant wonderful see got well congratulations
        """)
    /// Said on the way to something, or after it. With nothing else they ask for nothing: "please", "so, anyway".
    static let fillers = set("""
        please now oh um uh ah hmm well so then just also actually anyway finally already seriously really immediately and but maybe perhaps kindly
        """)
    static let andThanks = set("""
        you so much very a lot i it is that this was job done work one man buddy lordmouse now all really just then super too
        """)
    /// How people talk to each other, from its beginning. Written out, as `words` does.
    static let saidToPeople = [
        "hold the line", "hold the door", "make a wish", "make some noise", "make room", "make up your mind", "make yourself", "explain yourself",
        "help yourself", "behave yourself", "stop by", "start without", "join us", "join the club", "answer me", "pick me up", "drop me off", "wait here",
        "turn around", "move over", "move aside", "count me in", "count on", "watch out", "look out", "hang on", "there you go", "here you go", "there we go",
        "here we go", "you too", "me too", "same here", "same to you", "excuse me", "sorry", "i am sorry", "of course", "no problem", "see you", "take care",
        "take it easy", "take your time", "bless you", "come on", "wait for me", "oh my god", "my god", "what the hell", "no way", "good morning", "good night",
        "good evening", "good afternoon", "good luck", "good idea", "good point", "good question", "good boy", "good girl", "nice to meet", "good to see",
        "how are you", "how have you", "how do you do", "how is it going", "how is everything", "what is up", "my pleasure", "that sounds", "it sounds",
        "sounds like", "sounds great", "sounds fine", "sounds lovely", "is it just me", "not really", "not at all", "i know", "you know", "me neither",
        "for sure", "go to the movies", "let us go to the movies", "go to the cinema", "pay attention", "absolutely", "definitely", "fair enough", "sounds good",
        "happy birthday", "happy new", "make sure", "make sense", "makes sense", "repeat after me", "give me a second", "give me a sec", "give me a minute",
        "give me a moment", "give me a hand", "give me a break", "give me a call", "give me a ring", "call me", "text me", "look at me", "look at him",
        "look at her", "listen to me", "let me know", "let me think", "tell me about it", "guess what", "hold my", "my name is", "do not worry",
        "do not mention", "forget about it", "for god", "have a"
    ]
    /// Before what somebody thinks of something.
    static let opinion = [
        "honestly", "frankly", "apparently", "personally", "luckily", "unfortunately", "to be honest", "to be fair", "in my opinion", "if you ask me",
        "the thing is"
    ]
    /// Only a person has a time of their own to do something in.
    static let inTheirTime = [
        "when you get a chance", "when you have a chance", "when you have time", "when you get time", "when you have a minute", "when you get a minute",
        "when you have a moment", "when you have a second", "when you are free", "if you have time", "before you go", "before you leave", "when you get home",
        "on your way"
    ]
    static let youCan = [
        "i was wondering if you could", "i wonder if you could", "do you think you could", "any chance you could", "can you", "could you", "would you",
        "will you", "would you mind", "do you mind", "i want you to", "i need you to", "i would like you to", "see if you can"
    ]
    static let iWant = [
        "i want to", "i would like to", "i would like", "i need to", "i have to", "i am trying to", "i am going to need to", "i wish to", "help me to",
        "help me with", "help me", "i need", "i want"
    ]
    static let allOfUs = [
        "we need to", "we want to", "we have to", "we should", "you need to", "you should", "you have to", "you can", "you could", "you must", "let us",
        "let me"
    ]
    /// That takes two people, whatever it is about.
    static let together = [
        "talk", "speak", "chat", "discuss", "meet"
    ]
    static let iSaid = [
        "i said", "i meant", "i mean", "i asked for", "i asked you to", "i told you to", "i was saying"
    ]
}
