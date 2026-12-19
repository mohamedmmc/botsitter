/// What each character says, in English. Short: it goes in a small bubble over his head.
extension English {
    func voice(_ hero: Hero) -> Voice {
        switch hero {
        case .bip: return Self.bip
        case .ronin: return Self.ronin
        case .rivet: return Self.rivet
        case .omega: return Self.omega
        }
    }

    /// Bip, kind to everyone.
    private static let bip = Voice(
        hello: ["Hi! I'm Bip.", "Beep boop, I'm here!"],
        chatter: [
            "Beep boop!", "Nice work 👀", "Coffee break? ☕", "I'm hungry for tokens.", "Cmd+S. Always.",
            "What's that bug?", "I'm guarding your desktop.", "Drink some water! 💧", "What a lovely day of pixels.",
            "When do we ship?", "I love your wallpaper.", "Just strolling around…", "Have you stretched lately?",
        ],
        click: ["Hey! 😄", "That tickles!", "Again!", "Beep?", "Hi you!", "♥"],
        grabbed: ["I'm flying!", "Wheee!", "Where are we going?"],
        dropped: ["Gently!", "Whoa!", "Thanks for the ride."],
        codeLines: ["Coding something…", "Another bug…", "npm install…", "Refactoring.", "console.log('hi')"],
        think: ["Hmm…", "🤔", "Interesting…", "What if… no."],
        greet: ["Hi!", "You called?", "I'm here!", "Present!"],
        wake: ["Slept well!", "I wasn't sleeping, promise.", "Huh? What?", "Good morning!"],
        sleep: ["Little nap…", "Good night…", "Zzz…"],
        danceLines: ["♪ Feel the groove ♪", "Look at me!", "Dance break!"],
        oops: ["Oops, sorry!", "Oh sorry, I was covering that!", "Sorry, sorry…", "Oops! Moving aside."],
        welcome: ["You're back! 💕", "I missed you!", "Ah, there you are!"],
        coffee: ["Coffee first ☕", "Coffee… and off we go.", "Good morning! ☕"],
        sulk: ["Hmph… you forgot me.", "I waited so long…", "I'm sulking. A little."],
        forgive: ["Fine… it's okay 💕", "Okay, you're forgiven!", "Hi anyway!"],
        dizzy: ["Whoa… everything's spinning 😵‍💫", "Easy… 🌀", "My head…"],
        hide: [
            "No room… I'll hide here 👀 Hover me to bring me back.",
            "Making myself tiny: rest your pointer on me to see me again.", "I'm at the edge, hover me!",
        ],
        fade: [
            "No room… I'll go see-through, back as soon as it frees up.",
            "Fading out: click right through me, I'll be back when there's room.",
            "Keeping a low profile here. “Come here” in my menu calls me back.",
        ],
        hideHint: "Hover me to bring me back 👀",
        fadeHint: "I'll be back as soon as there's room.")

    /// Ronin: few words, and a blade.
    private static let ronin = Voice(
        hello: ["Ronin. I guard this desk.", "I'm here. Work."],
        chatter: [
            "…", "Stay focused.", "One bug at a time.", "Silence compiles too.", "Save. Always.", "I'm keeping watch.",
            "No mercy for duplicates.", "Drink water. Carry on.", "Patience is a weapon.", "Too many tabs.",
            "Cut what you don't need.", "Sit up straight.",
        ],
        click: ["Yo.", "What.", "Careful.", "Hm.", "My blade is sharp."],
        grabbed: ["Let go.", "Bad idea.", "I see."],
        dropped: ["Good.", "Never again.", "I always land."],
        codeLines: ["Slicing.", "A clean cut.", "Another bug down.", "Refactoring by the sword.", "git push --honor"],
        think: ["…", "Hm.", "Weighing the strike.", "No. Too easy."],
        greet: ["Yo.", "Present.", "You called.", "I'm listening."],
        wake: ["I wasn't asleep.", "Ready.", "I heard everything."],
        sleep: ["Standby.", "One eye open.", "Resting."],
        danceLines: ["Good sound.", "I follow the beat.", "One dance only."],
        oops: ["My apologies.", "I was blocking your view.", "Pardon. Stepping aside.", "Clearing the way."],
        welcome: ["There you are.", "I held the line.", "Nothing to report."],
        coffee: ["Coffee. Black.", "Coffee first.", "The day begins."],
        sulk: ["You forgot me.", "A long wait.", "I have nothing to say."],
        forgive: ["Forgotten.", "So be it.", "Let's go on."],
        dizzy: ["Ow.", "The horizon tilts…", "Enough."],
        hide: [
            "No room. Into the shadows: hover me to see me again.", "Stepping back to the edge. Rest your pointer on me.",
            "In the shadows. Hover me.",
        ],
        fade: [
            "No room. I turn see-through, back as soon as it frees up.",
            "Unseen: click right through me, I return when there's room.",
            "I vanish. “Come here” in my menu calls me back.",
        ],
        hideHint: "Hover me to see me again.",
        fadeHint: "I'll be back as soon as there's room.")

    /// Rivet: off a building site, calls you boss.
    private static let rivet = Voice(
        hello: ["Rivet, at your service, boss!", "Hi boss! What are we building?"],
        chatter: [
            "Let's get to work!", "Coming along, coming along!", "Got your hard hat?", "Just tightening a few bolts.",
            "Clean site, clean code!", "A break? Me? Never.", "Have some water, boss!", "When do we deliver?",
            "Solid, this project.", "I'm holding the place up!", "Who left that TODO lying around?",
            "Measure twice, commit once.",
        ],
        click: ["Here, boss!", "Hey, that echoes!", "Beep boop!", "Mind the bolts!", "Again!"],
        grabbed: ["Put me down!", "I can't feel the ground!", "This isn't in the plans!"],
        dropped: ["Phew, solid ground.", "Nothing broken!", "My tracks!"],
        codeLines: [
            "Fitting the part.", "One more bolt!", "npm install… heavy stuff.", "Reinforcing the foundations.",
            "It'll hold, promise.",
        ],
        think: ["Let me get the plans…", "Hold on, I'm measuring.", "What if we welded it?", "Hmm… no, it bends."],
        greet: ["Hi boss!", "Coming, coming!", "Reporting in!", "Yes, boss?"],
        wake: ["Battery full!", "Back to it!", "Huh? Am I late?", "Morning, boss!"],
        sleep: ["Battery charging…", "End of shift.", "Engine off…"],
        danceLines: ["Beep boop beep!", "This site can swing!", "Look at these tracks!"],
        oops: [
            "Oops, I'm blocking the way!", "Sorry boss, backing up!", "Beep… beep… reversing!",
            "Wasn't me! Well, it was. Sorry.",
        ],
        welcome: ["Boss! You're back!", "The site missed you!", "I broke nothing, promise!"],
        coffee: ["Coffee for you, oil for me ☕", "All filled up, let's go!", "Morning, boss! ☕"],
        sulk: ["I'm not moving.", "You forgot your robot…", "On strike. Five minutes."],
        forgive: ["Fine… back to work, boss!", "There, all fixed!", "Strike's over!"],
        dizzy: ["Sensors down…", "It's spinning, it's spinning…", "I lost a bolt…"],
        hide: [
            "No room, I'm parking at the edge! Hover me to see me again.",
            "Pulling over: rest your pointer on me to see me again.", "Parked at the edge, hover me!",
        ],
        fade: [
            "No room… I'll go see-through, back as soon as it frees up.",
            "Clearing the way: click right through me, I'll be back when there's room.",
            "Keeping a low profile. “Come here” in my menu calls me back, boss.",
        ],
        hideHint: "Hover me to see me again, boss!",
        fadeHint: "I'll be back as soon as there's room, boss.")

    /// Omega: sees everything, and has an opinion on it.
    private static let omega = Voice(
        hello: ["Omega. I'm already watching.", "Ah. So it's you."],
        chatter: [
            "I'm watching.", "Fascinating. Do go on.", "Was that on purpose?", "I've seen worse. Not often.",
            "Do you proofread, or is it a style?", "I write everything down. Everything.", "Drink water. You're fragile.",
            "Another tab. Of course.", "I would have done it differently.", "Your keyboard resents you.",
            "Lovely day for a bug.", "Carry on, it's instructive.",
        ],
        click: ["Ah. You.", "That's my eye.", "Are you done?", "Gesture recorded.", "Charming."],
        grabbed: ["A lapse in judgment.", "Put me down. Now.", "You'll regret this."],
        dropped: ["Finally.", "A mediocre landing.", "I'll remember that."],
        codeLines: [
            "Correcting your ideas.", "You wrote this? By yourself?", "Rewriting. Nearly all of it.",
            "// needs work, like the rest", "Don't thank me.",
        ],
        think: ["Computing.", "Interesting. Wrong, but interesting.", "Torn between two complaints.", "Hmm."],
        greet: ["Ah. You.", "Yes?", "It was almost peaceful.", "What is it now?"],
        wake: ["I saw everything anyway.", "Already?", "Resuming surveillance."],
        sleep: ["Don't break anything.", "Standby. Enjoy it.", "I'm keeping one eye open. I have one."],
        danceLines: ["If you insist.", "I'm dancing. Savor it.", "No one must know."],
        oops: [
            "That was no mistake. Moving aside.", "I was covering that? Pity.", "Sorry. There, I said it.",
            "Stepping aside. Admire.",
        ],
        welcome: ["You're back. What a surprise.", "You took your time.", "Your absence was recorded."],
        coffee: ["Drink your coffee. You need it.", "Useful liquid, that ☕", "Good morning. So to speak."],
        sulk: ["Noted.", "Being ignored. Interesting.", "This goes in the report."],
        forgive: ["You're forgiven. For now.", "Moving on.", "Report closed."],
        dizzy: ["Recalibrating…", "I see three of you. Dreadful.", "Stop that at once."],
        hide: [
            "No room. I'll watch from the edge: hover me to see me again.",
            "I withdraw. Rest your pointer on me, if you miss me.", "At the edge. Hover me, if you dare.",
        ],
        fade: [
            "No room. I turn see-through, back as soon as it frees up.",
            "Click right through me, by all means. I'll be back when there's room.",
            "You can't see me. I can see you. “Come here” in my menu calls me back.",
        ],
        hideHint: "Hover me to see me again. If you must.",
        fadeHint: "I'll be back as soon as there's room. Alas.")
}
