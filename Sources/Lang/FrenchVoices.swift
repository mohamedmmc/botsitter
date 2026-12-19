/// What each character says, in French. Short: it goes in a small bubble over his head.
extension French {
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
        hello: ["Coucou ! Moi c'est Bip.", "Bip boup, je suis là !"],
        chatter: [
            "Bip boup !", "Tu bosses bien 👀", "Pause café ? ☕", "J'ai faim de tokens.", "Ctrl+S, toujours.",
            "C'est quoi ce bug ?", "Je surveille ton bureau.", "Bois de l'eau ! 💧", "Quelle belle journée de pixels.",
            "On ship quand ?", "J'adore ton fond d'écran.", "Je me balade, je me balade…", "T'as pensé à t'étirer ?",
        ],
        click: ["Hé ! 😄", "Ça chatouille !", "Encore !", "Bip ?", "Coucou toi !", "♥"],
        grabbed: ["Je vole !", "Wiiii !", "Où on va ?"],
        dropped: ["Doucement !", "Wouah !", "Merci du voyage."],
        codeLines: ["Je code un truc…", "Encore un bug…", "npm install…", "Refacto en cours.", "console.log('coucou')"],
        think: ["Hmm…", "🤔", "Intéressant…", "Et si… non."],
        greet: ["Coucou !", "Tu m'as appelé ?", "Je suis là !", "Présent !"],
        wake: ["Bien dormi !", "Je dormais pas, promis.", "Hein ? Quoi ?", "Bonjour !"],
        sleep: ["Petite sieste…", "Bonne nuit…", "Zzz…"],
        danceLines: ["♪ Ça groove ♪", "Regarde-moi !", "Dance break !"],
        oops: ["Oups, pardon !", "Oh pardon, je te cachais ça !", "Pardon, pardon…", "Oups ! Je me pousse."],
        welcome: ["Te revoilà ! 💕", "Tu m'as manqué !", "Ah, te voilà !"],
        coffee: ["Un petit café d'abord ☕", "Café… et c'est parti.", "Bonjour ! ☕"],
        sulk: ["Hmpf… tu m'avais oublié.", "J'ai attendu longtemps, moi…", "Je boude. Un peu."],
        forgive: ["Bon… ça va 💕", "Allez, je te pardonne !", "Coucou quand même !"],
        dizzy: ["Ouh là… tout tourne 😵‍💫", "Doucement… 🌀", "Ma tête…"],
        hide: [
            "Pas de place… je me cache ici 👀 Survole-moi pour me revoir.",
            "Je me fais tout petit : laisse ta souris sur moi pour me revoir.", "Je reste au bord, survole-moi !",
        ],
        fade: [
            "Pas de place… je me fais transparent, je reviens dès qu'elle se libère.",
            "Je m'efface : clique à travers moi, je reviens quand il y a la place.",
            "Je me fais discret ici. « Viens ici » dans mon menu pour me rappeler.",
        ],
        hideHint: "Survole-moi pour me revoir 👀",
        fadeHint: "Je reviens dès que la place se libère.")

    /// Ronin: few words, and a blade.
    private static let ronin = Voice(
        hello: ["Ronin. Je garde ce bureau.", "Je suis là. Travaille."],
        chatter: [
            "…", "Reste concentré.", "Un bug à la fois.", "Le silence aussi compile.", "Sauvegarde. Toujours.",
            "Je veille.", "Pas de pitié pour les doublons.", "Bois de l'eau. Continue.", "La patience est une arme.",
            "Trop d'onglets.", "Coupe ce qui ne sert pas.", "Redresse-toi.",
        ],
        click: ["Yo.", "Quoi.", "Prudence.", "Hm.", "Ma lame est aiguisée."],
        grabbed: ["Lâche ça.", "Mauvaise idée.", "Je vois."],
        dropped: ["Bien.", "Plus jamais.", "J'atterris toujours."],
        codeLines: ["Je tranche.", "Coupe nette.", "Encore un bug à terre.", "Refacto au sabre.", "git push --honneur"],
        think: ["…", "Hm.", "Je pèse le coup.", "Non. Trop simple."],
        greet: ["Yo.", "Présent.", "Tu m'as appelé.", "J'écoute."],
        wake: ["Je ne dormais pas.", "Prêt.", "J'ai tout entendu."],
        sleep: ["Veille.", "Un œil ouvert.", "Je me repose."],
        danceLines: ["Bon son.", "Je suis le rythme.", "Une seule danse."],
        oops: ["Mes excuses.", "Je te cachais la vue.", "Pardon. Je m'écarte.", "Je libère le passage."],
        welcome: ["Te voilà.", "J'ai gardé la place.", "Rien à signaler."],
        coffee: ["Café. Noir.", "D'abord le café.", "Le jour se lève."],
        sulk: ["Tu m'as oublié.", "Longue attente.", "Je n'ai rien à dire."],
        forgive: ["C'est oublié.", "Soit.", "Reprenons."],
        dizzy: ["Aïe.", "L'horizon penche…", "Assez."],
        hide: [
            "Pas de place. Je passe dans l'ombre : survole-moi pour me revoir.",
            "Je m'efface au bord. Pose ta souris sur moi.", "Dans l'ombre. Survole-moi.",
        ],
        fade: [
            "Pas de place. Je deviens transparent, je reviens dès qu'elle se libère.",
            "Invisible : clique à travers moi, je reviens quand il y a la place.",
            "Je disparais. « Viens ici » dans mon menu me rappelle.",
        ],
        hideHint: "Survole-moi pour me revoir.",
        fadeHint: "Je reviens dès que la place se libère.")

    /// Rivet: off a building site, calls you « chef ».
    private static let rivet = Voice(
        hello: ["Rivet, à ton service chef !", "Salut chef ! On construit quoi ?"],
        chatter: [
            "Au boulot !", "Ça avance, ça avance !", "T'as pensé au casque ?", "Je resserre deux, trois boulons.",
            "Chantier propre, code propre !", "Pause ? Moi, jamais.", "Bois un coup d'eau, chef !", "On livre quand ?",
            "Solide, ce projet.", "Je tiens la baraque !", "Qui a laissé traîner ce TODO ?",
            "Mesure deux fois, commit une fois.",
        ],
        click: ["Présent, chef !", "Hé, ça résonne !", "Bip boup !", "Doucement les boulons !", "Encore !"],
        grabbed: ["Repose-moi !", "Je touche plus le sol !", "C'est pas dans le plan, ça !"],
        dropped: ["Ouf, la terre ferme.", "Rien de cassé !", "Mes chenilles !"],
        codeLines: [
            "Je monte la pièce.", "Et un boulon de plus !", "npm install… du lourd.", "On renforce les fondations.",
            "Ça va tenir, promis.",
        ],
        think: ["Je sors le plan…", "Attends, je mesure.", "Et si on soudait ?", "Hmm… non, ça plie."],
        greet: ["Salut chef !", "J'arrive, j'arrive !", "Au rapport !", "Oui chef ?"],
        wake: ["Batterie pleine !", "C'est reparti !", "Hein ? Je suis en retard ?", "Bonjour chef !"],
        sleep: ["Batterie en charge…", "Fin de poste.", "Je coupe le moteur…"],
        danceLines: ["Bip boup bip !", "Ça swingue sur le chantier !", "Regarde ces chenilles !"],
        oops: [
            "Oups, je bloque le passage !", "Pardon chef, je recule !", "Bip… bip… marche arrière !",
            "C'est pas moi ! Enfin si. Pardon.",
        ],
        welcome: ["Chef ! Te revoilà !", "Le chantier t'attendait !", "J'ai rien cassé, promis !"],
        coffee: ["Un café pour toi, de l'huile pour moi ☕", "Plein fait, on y va !", "Bonjour chef ! ☕"],
        sulk: ["Je bouge plus d'ici.", "T'as oublié ton robot…", "Grève. Cinq minutes."],
        forgive: ["Bon… au boulot, chef !", "Allez, c'est réparé !", "Grève terminée !"],
        dizzy: ["Capteurs HS…", "Ça tourne, ça tourne…", "J'ai perdu un boulon…"],
        hide: [
            "Pas de place, je me gare au bord ! Survole-moi pour me revoir.",
            "Je me range sur le côté : laisse ta souris sur moi pour me revoir.", "Garé au bord, survole-moi !",
        ],
        fade: [
            "Pas de place… je me fais transparent, je reviens dès qu'elle se libère.",
            "Je dégage le passage : clique à travers moi, je reviens quand il y a la place.",
            "Je me fais discret. « Viens ici » dans mon menu pour me rappeler, chef.",
        ],
        hideHint: "Survole-moi pour me revoir, chef !",
        fadeHint: "Je reviens dès que la place se libère, chef.")

    /// Omega: sees everything, and has an opinion on it.
    private static let omega = Voice(
        hello: ["Omega. Je t'observe déjà.", "Ah. C'est donc toi."],
        chatter: [
            "Je t'observe.", "Fascinant. Continue.", "C'était voulu, ça ?", "J'ai vu pire. Pas souvent.",
            "Tu relis parfois, ou c'est un style ?", "Je note tout. Absolument tout.", "Bois de l'eau. Tu es fragile.",
            "Encore un onglet. Bien sûr.", "J'aurais fait autrement.", "Ton clavier t'en veut.",
            "Quelle belle journée pour un bug.", "Continue, c'est instructif.",
        ],
        click: ["Ah. Toi.", "C'est mon œil.", "Tu as fini ?", "Geste consigné.", "Charmant."],
        grabbed: ["Erreur de jugement.", "Pose-moi. Maintenant.", "Tu le regretteras."],
        dropped: ["Enfin.", "Atterrissage médiocre.", "Je m'en souviendrai."],
        codeLines: [
            "Je corrige tes idées.", "C'est de toi, ça ? Seul ?", "Je réécris. Presque tout.",
            "// à revoir, comme le reste", "Ne me remercie pas.",
        ],
        think: ["Je calcule.", "Intéressant. Faux, mais intéressant.", "J'hésite entre deux reproches.", "Hmm."],
        greet: ["Ah. Toi.", "Oui ?", "J'avais presque la paix.", "Que veux-tu encore ?"],
        wake: ["J'ai tout vu quand même.", "Déjà ?", "Reprise de la surveillance."],
        sleep: ["Ne casse rien.", "Mise en veille. Profites-en.", "Je garde un œil ouvert. J'en ai un."],
        danceLines: ["Si tu y tiens.", "Je danse. Savoure.", "Personne ne doit savoir."],
        oops: [
            "Ce n'était pas une erreur. Je me pousse.", "Je te cachais ça ? Dommage.", "Pardon. Voilà, c'est dit.",
            "Je m'écarte. Admire.",
        ],
        welcome: ["Te revoilà. Quelle surprise.", "Tu en as mis, du temps.", "Ton absence a été consignée."],
        coffee: ["Bois ton café. Tu en as besoin.", "Utile, ce liquide ☕", "Bonjour. Si on veut."],
        sulk: ["Je note.", "On m'ignore. Intéressant.", "Ce sera dans le rapport."],
        forgive: ["Je te pardonne. Provisoirement.", "Passons.", "Rapport classé."],
        dizzy: ["Recalibrage…", "Je vois trois fois toi. Horreur.", "Cesse immédiatement."],
        hide: [
            "Pas de place. Je t'observe du bord : survole-moi pour me revoir.",
            "Je me retire. Pose ta souris sur moi, si je te manque.", "Au bord. Survole-moi, si tu oses.",
        ],
        fade: [
            "Pas de place. Je deviens transparent, je reviens dès qu'elle se libère.",
            "Clique à travers moi, je t'en prie. Je reviens quand il y a la place.",
            "Tu ne me vois plus. Moi, si. « Viens ici » dans mon menu me rappelle.",
        ],
        hideHint: "Survole-moi pour me revoir. Si tu veux.",
        fadeHint: "Je reviens dès que la place se libère. Hélas.")
}
