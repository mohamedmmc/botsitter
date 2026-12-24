import Foundation

struct French: Texts {
    // MARK: Menu
    let comeHere = "Viens ici"
    let notch = "Encoche"
    let corner = "Son coin"
    let clickMe = "Clique, et je file dans le coin !"
    let dance = "Danse"
    let code = "Code"
    let nap = "Dodo"
    let wakeUp = "Réveil"
    let talk = "Parle"
    let claudeSessions = "Sessions Claude"
    let openSession = "Ouvrir la fenêtre de cette session"
    func context(_ tokens: String) -> String { "Contexte : \(tokens) tokens" }
    let usageLimits = "Limites d'usage"
    let limitSession = "Session de 5 heures"
    let limitWeek = "Semaine"
    func limitWeek(_ model: String) -> String { "Semaine · \(model)" }
    func limitResets(_ time: String, day: String?) -> String { "Repart à zéro " + (day.map { "le \($0) " } ?? "") + "à \(time)" }
    let limitHint = "Voir le détail sur claude.ai"
    let limitsSignedOutHint = "Bip les demande à Claude Code (/usage), sans jamais voir ta connexion. L'app Claude garde la sienne pour elle : pour les voir ici, connecte Claude Code une fois dans un terminal (claude auth login), puis rouvre ce menu."
    func cost(_ amount: String) -> String { "Coût noté par Claude Code : \(amount) (au prix de l'API : avec un abonnement, rien de plus à payer)" }
    let size = "Taille"
    let sizes = ["Petit", "Moyen", "Grand", "Énorme"]
    let style = "Style"
    func styleHint(_ name: String) -> String { "Le style Pixel n'existe que pour Bip : \(name) est toujours en 3D." }
    let wander = "Se balade sur l'écran"
    let onTop = "Au-dessus des fenêtres"
    let dodge = "Se pousse s'il cache quelque chose"
    func talks(_ name: String) -> String { "\(name) parle" }
    let sound = "Son quand Claude a besoin de toi"
    let quietInFocus = "Silencieux en mode Concentration"
    let focusNotAllowed = "Autorise-moi dans Réglages › Confidentialité et sécurité › Concentration"
    let permissions = "Autorisations"
    let settings = "Réglages"
    let language = "Langue"
    let launchAtLogin = "Lancer à l'ouverture de session"
    let settingsPages = ["Personnage", "Sa place", "Alertes", "Claude", "Général"]
    let corners = ["En haut à gauche", "En haut à droite", "En bas à gauche", "En bas à droite"]
    let mapHint = "Clique sur un coin : il y file, et c'est le sien."
    let mapHintNotch = "Clique sur un coin, ou sur l'encoche : il y file, et c'est chez lui."
    let notchSide = "Côté de l'encoche"
    let notchSideNote = "Auto : sans couvrir tes menus."
    let notchSides = ["Auto", "Gauche", "Droite"]
    let mapRoaming = "Il se balade. Clique sur un coin pour qu'il s'y installe."
    let dodgeBlind = "Il lui faut une autorisation : Général › Autorisations."
    let onTopNote = "Sinon il vit sur le bureau, derrière tes fenêtres."
    let wanderNote = "Sinon il reste dans son coin."
    let lockScreen = "Sur l'écran verrouillé"
    let lockScreenNote = "Avec le nombre de sessions, jamais leur nom."
    let lockInNotch = "Verrouillé, toujours dans l'encoche"
    let lockInNotchNote = "Sinon il reste là où il était."
    func lockSessions(_ n: Int) -> String { n > 1 ? "\(n) sessions" : "1 session" }
    func lockWaiting(_ n: Int) -> String { n > 1 ? "t'attendent" : "t'attend" }
    func lockWorking(_ n: Int) -> String { "au travail" }
    func lockDone(_ n: Int) -> String { n > 1 ? "terminées" : "terminée" }
    func lockFailed(_ n: Int) -> String { "en erreur" }
    let soundNote = "Une permission, une question, un plan à valider."
    let quietNote = "Sa carte s'ouvre quand même, sans bruit."
    let limitAlert = "Prévenir avant la limite"
    let limitAlertNote = "Sous l'encoche, à 90 % de ton forfait Claude, puis à 100 %."
    func limitNear(_ name: String, _ share: String) -> String { "\(name) : \(share)" }
    func limitReached(_ name: String) -> String { "\(name) : limite atteinte" }
    func limitBack(_ time: String?, day: String?) -> String { (["reprend"] + [day.map { "le \($0)" }, time.map { "à \($0)" }].compactMap { $0 }).joined(separator: " ") }
    let talksNote = "Ses petits mots. Les cartes de Claude restent."
    let automaticShort = "Automatique"
    let limitSessionShort = "5 h"
    let limitWeekShort = "Sem."
    let limitWeekRing = "Semaine"
    func askHim(_ name: String) -> String { "Demande à \(name)" }
    let updateNow = "Mettre à jour Botsitter"
    let updating = "Mise à jour…"
    func updateHint(_ version: String, _ current: String) -> String { "Botsitter \(version) est sorti (tu as la \(current)). Il se télécharge, se vérifie, s'installe et revient tout seul : tes réglages et tes autorisations sont gardés." }
    func updatingSaid(_ version: String) -> String { "Je passe en \(version), je reviens tout de suite !" }
    func updateFailed(_ version: String) -> String { "Je n'ai pas pu me mettre à jour : rien n'a changé. Clic droit sur moi › Télécharger Botsitter \(version)." }
    func updated(_ version: String) -> String { "Me revoilà, en \(version) ! 🎉" }
    func newBip(_ version: String) -> String { "Télécharger Botsitter \(version)…" }
    func newBipHint(_ current: String) -> String { "Une nouvelle version est sortie (tu as la \(current)). Ouvre sa page sur GitHub : télécharge Botsitter.dmg, puis ouvre « Install Botsitter ». Tes réglages sont gardés." }
    let checkUpdates = "Vérifier les mises à jour"
    let checkUpdatesHint = "Une fois par jour, Botsitter demande à GitHub le numéro de la dernière version. Rien sur toi ni sur tes sessions n'est envoyé."
    let reportBug = "Signaler un problème…"
    let reportBugHint = "Ouvre un formulaire sur GitHub, avec ta version de Botsitter et de macOS déjà remplies. Il est public : relis-le avant de l'envoyer."
    let quit = "Quitter Botsitter"
    let loginError = "Impossible de modifier le lancement automatique"

    // MARK: Status
    func portBusy(_ port: UInt16) -> String { "Claude Code : connexion indisponible (port \(port) occupé ?)" }
    let portBusyNote = "Une autre app s'en sert, peut-être un deuxième Botsitter. Quitte-la, puis rouvre Botsitter."
    let noSession = "Aucune session Claude"
    let waitsForYou = "T'attend"
    let contextShort = "Contexte"
    func sessions(_ n: Int) -> String { "\(n) session\(n > 1 ? "s" : "") Claude" }
    func workingSessions(_ working: Int, of total: Int) -> String {
        working == total ? "\(total) sessions" : "\(working) session\(working > 1 ? "s" : "") sur \(total)"
    }
    let claudeWorking = "Claude travaille"
    let claudeNeedsYou = "Claude a besoin de toi"

    // MARK: Claude Code connection
    let connectClaude = "Connecter à Claude Code"
    let connectClaudeHint = "Installe le hook de Botsitter et l'ajoute à ~/.claude/settings.json (une copie du fichier est gardée à côté)"
    let updateClaude = "Mettre à jour la connexion"
    func updateClaudeHint(events: [String], script: Bool) -> String {
        var parts: [String] = []
        if !events.isEmpty { parts.append("ajoute \(events.joined(separator: ", ")) à ~/.claude/settings.json") }
        if script { parts.append("met à jour ~/.bip/bip-hook.sh") }
        let s = parts.joined(separator: " et ")
        guard !s.isEmpty else { return "Met à jour les entrées de Botsitter dans ~/.claude/settings.json (une copie du fichier est gardée à côté)" }
        return s.prefix(1).uppercased() + s.dropFirst() + (events.isEmpty ? "" : " (une copie de settings.json est gardée à côté)")
    }
    let updateFailed = "Botsitter n'a pas pu mettre à jour sa connexion à Claude Code"
    let disconnectClaude = "Déconnecter de Claude Code"
    let disconnectClaudeHint = "Retire seulement les hooks de Botsitter de ~/.claude/settings.json (une copie du fichier est gardée à côté)"
    let claudeNotConnected = "Claude Code non connecté"
    let hooksDisabled = "Hooks coupés dans Claude Code"
    let hooksDisabledHint = "~/.claude/settings.json contient « disableAllHooks » : true. Claude Code ne lance alors aucun hook, ceux de Botsitter compris. Retire cette ligne pour que Bip entende tes sessions."
    let nothingHeard = "Branché, rien reçu pour l'instant"
    let nothingHeardHint = "Une session travaille et Bip ne l'entend pas ? Il se branche dans ~/.claude/settings.json : si tes sessions utilisent un autre dossier (CLAUDE_CONFIG_DIR), ajoutes-y ses entrées à la main (voir le README). Un réglage de ton entreprise peut aussi couper les hooks (tape /hooks dans Claude Code pour voir ceux qui sont actifs)."
    func claudeTooOld(_ version: String, _ place: String) -> String { "Claude Code \(version) (\(place)) : version ancienne" }
    func claudeTooOldHint(_ event: String, needed: String) -> String {
        "L'événement \(event) n'existe que depuis Claude Code \(needed). Une version plus ancienne afficherait un avertissement à chaque démarrage : Bip ne l'ajoute donc pas tant qu'elle est installée. Il voit quand même Échap tout de suite, dans l'historique de la session. Pour la mettre à jour : claude update, puis rouvre ce menu."
    }
    let connectFailed = "Botsitter n'a pas pu se connecter à Claude Code"
    let disconnectFailed = "Botsitter n'a pas pu se déconnecter de Claude Code"
    func settingsInvalid(_ file: String, line: Int, column: Int) -> String {
        "\(file) n'est pas un JSON valide (ligne \(line), colonne \(column)). Botsitter n'a rien modifié : corrige le fichier, puis réessaie."
    }
    func settingsUnexpected(_ file: String, key: String?) -> String {
        guard let key else { return "\(file) ne contient pas un objet JSON. Botsitter n'a rien modifié." }
        return "Dans \(file), « \(key) » n'a pas la forme attendue par Claude Code. Botsitter n'a rien modifié."
    }
    func missingInApp(_ file: String) -> String { "Il manque \(file) dans Botsitter.app. Réinstalle Botsitter." }
    func writeFailed(_ file: String, _ reason: String) -> String { "Botsitter n'a pas pu écrire (\(reason)). \(file) n'a pas été modifié." }
    func settingsChanging(_ file: String) -> String { "\(file) change sans arrêt (Claude Code y écrit aussi). Botsitter n'a rien modifié : réessaie dans un instant." }

    // MARK: Claude sessions
    let thinking = "Réfléchit"
    let waitingForAnswer = "Attend ta réponse"
    let finished = "Terminé"
    let needsPermission = "Claude a besoin de ton autorisation"
    let watchDuet = "Suivre Claude Duet"
    let watchDuetNote = "Lit sa fenêtre (Accessibilité). Garde-la ouverte."
    let watchDuetBlind = "Autorise Botsitter dans Confidentialité › Accessibilité."
    let openSessionLink = "Ouvrir la session ›"
    let allowButton = "Autoriser"
    let denyButton = "Refuser"
    let foldCard = "Replier la carte"
    let closeBubble = "Faire disparaître"
    let otherAnswer = "Autre réponse…"
    let typeAnswer = "Écris ta réponse, puis Entrée"
    let sendButton = "Envoyer"
    let nextButton = "Suivant"
    let addButton = "Ajouter"
    let backButton = "Retour"
    func question(_ n: Int, of total: Int) -> String { "\(n) sur \(total)" }
    func always(_ rules: String, session: Bool) -> String { "Toujours \(rules) · \(session ? "cette session" : "ce projet")" }
    func openFolder(_ path: String) -> String { "Ouvrir \(path) · cette session" }
    let deniedFromBip = "L'utilisateur a refusé depuis Botsitter."
    func minutes(_ n: Int) -> String { "\(n) min" }
    func allow(_ what: String) -> String { "Autoriser : \(what)" }
    func allowEdit(_ file: String) -> String { "Autoriser la modification de \(file)" }
    func allowFetch(_ url: String) -> String { "Autoriser la lecture de \(url)" }
    let allowControl = "Autoriser le contrôle de ton Mac"
    func allowControl(_ apps: String) -> String { "Autoriser le contrôle de \(apps)" }
    let allowFullControl = "Autoriser le contrôle de tout l'écran"
    func allowSite(_ url: String) -> String { "Autoriser le site \(url)" }
    func allowFolder(_ path: String) -> String { "Autoriser l'accès au dossier \(path)" }
    let pickFolder = "Choisir un dossier à ouvrir à Claude"
    let planReady = "Un plan est prêt, à toi de le valider"
    let severalAnswers = "plusieurs réponses possibles"
    let aFile = "un fichier"
    let aCommand = "une commande"
    let aWebPage = "une page web"
    func reading(_ file: String) -> String { "Lit \(file)" }
    func editing(_ file: String) -> String { "Modifie \(file)" }
    func writing(_ file: String) -> String { "Écrit \(file)" }
    func running(_ command: String) -> String { "Lance \(command)" }
    func searching(_ pattern: String) -> String { "Cherche « \(pattern) »" }
    let browsingFiles = "Parcourt les fichiers"
    let searchingWeb = "Cherche sur le web"
    let readingWebPage = "Lit une page web"
    let startingAgent = "Lance un sous-agent"
    let updatingTodos = "Met à jour sa liste"
    let hasQuestion = "A une question pour toi"
    let hasPlan = "A un plan à te montrer"
    let openingSkill = "Ouvre une compétence"
    let usingATool = "Utilise un outil"
    func using(_ tool: String) -> String { "Utilise \(tool)" }

    // MARK: Bip speaks
    let openingClaude = "J'ouvre Claude 👀"
    let swipeThanks = "Merci ! Maintenant je te suis pendant les swipes."
    let swipeAsk = "Autorise-moi (Réglages › Confidentialité et sécurité › Surveillance de l'entrée) pour te suivre pendant les swipes."
    let screenAsk = "Autorise-moi (Réglages › Confidentialité et sécurité › Enregistrement de l'écran et de l'audio système) pour voir si je te gêne."
    let connectAsk = "Branche-moi sur Claude Code : clic droit sur moi › Connecter à Claude Code."
    let updateAsk = "Ma connexion à Claude Code date d'un ancien moi : clic droit sur moi › Mettre à jour la connexion à Claude Code."
    func newBipSaid(_ version: String) -> String { "Botsitter \(version) est sorti ! Clic droit sur moi › Mettre à jour Botsitter." }
    func newBipToGet(_ version: String) -> String { "Botsitter \(version) est sorti ! Clic droit sur moi › Télécharger Botsitter \(version)." }
    let connectedToClaude = "Branché ! Tes sessions Claude me parlent dès leur prochain message, même celles déjà ouvertes."
    let claudeUpdated = "À jour ! Tes sessions Claude en profitent dès leur prochain message."
    let disconnectedFromClaude = "Débranché. Tes sessions Claude ne me parlent plus."

    func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH'h'mm"
        return "Il est \(f.string(from: date))."
    }

    func hour(_ h: Int) -> [String] {
        ["Il est \(h)h ! 💧 Un verre d'eau ?", "\(h)h pile ! Petite pause ?", "Ding dong, \(h)h !"]
    }

    // MARK: Setup assistant
    func setupStep(_ n: Int, of total: Int) -> String { "ÉTAPE \(n) SUR \(total)" }
    let setupRequiredTag = "OBLIGATOIRE"
    let setupWindowTitle = "Installer Botsitter"
    let setupQuitInstaller = "Quitter l'installation de Botsitter"
    let setupWindowMenu = "Fenêtre"
    let setupCloseWindow = "Fermer"
    let setupNavWelcome = "Bienvenue"
    let setupNavInstall = "Installation"
    let setupNavSwipes = "Swipes"
    let setupNavScreen = "Écran"
    let setupNavPrefs = "À ton goût"
    let setupNavLaunch = "C'est parti"
    let setupWelcomeTitle = "Coucou ! Moi c'est Bip."
    let setupWelcomeBody = "Je vis dans un coin de ton écran et je te tiens compagnie pendant que Claude code pour toi. On m'installe ensemble ? Ça prend une minute, et j'arrive dans mon coin à la toute fin."
    func setupUpdateBody(_ version: String) -> String { "Je suis déjà installé ici. Un clic, et je reviens dans mon coin en version \(version), avec tous tes réglages." }
    let setupStart = "C'est parti !"
    let setupInstallTitle = "Je m'installe"
    let setupInstallBody = "Je me copie tout seul dans ton dossier Applications : rien à glisser."
    let setupInstalling = "Copie en cours…"
    let setupInstallWhere = "Dans Applications, avec tes autres apps."
    func setupInstalledIn(_ folder: String) -> String { "Installé dans \(folder)" }
    let setupInstalledTag = "Installé"
    let setupHandoff = "On continue depuis là, sans bouger."
    let setupInstalledBody = "Je suis à ma place. On passe à la suite."
    let setupInstallFailed = "Je n'ai pas pu me copier dans Applications. Réessaie ; si ça bloque encore, vérifie qu'il reste de la place sur le disque."
    let setupRetry = "Réessayer"
    let setupClaudeTitle = "Branche-moi sur Claude Code"
    let setupClaudeBody = "Je verrai quand Claude travaille ou a besoin de toi, et tu pourras lui répondre depuis mes bulles."
    let setupConnected = "Connecté"
    let setupClaudeOn = "J'écoute tes sessions Claude Code."
    let setupConnect = "Connecter"
    let setupUpdate = "Mettre à jour"
    let setupClaudeOld = "Déjà connecté, mais par une ancienne version de moi."
    let setupClaudeOff = "Pas encore connecté."
    let setupClaudeMissing = "Claude Code n'a pas encore servi sur ce Mac : connecte-moi quand même, je serai prêt."
    let setupClaudeFine = "J'ajoute quelques lignes à ~/.claude/settings.json et j'en garde une copie. Rien ne quitte ton Mac. Même les sessions déjà ouvertes me parlent, dès leur prochain message."
    let setupContinueWithout = "Continuer sans"
    let setupSwipesTitle = "Suivre tes swipes"
    let setupSwipesBody = "Quand tu changes de bureau, je cours avec toi, au rythme de tes doigts. Je n'écoute que ce geste, jamais ce que tu tapes."
    let setupScreenTitle = "Voir si je te gêne"
    let setupScreenBody = "Si je cache du texte ou un bouton, je me pousse. Pour le voir, je regarde juste autour de moi, sans rien garder ni envoyer."
    let setupPrivacy = "Confidentialité et sécurité"
    let setupPaneSwipes = "Surveillance de l'entrée"
    let setupPaneScreen = "Enregistrement de l'écran et de l'audio système"
    let setupAllowed = "Autorisé"
    let setupHow = "Clique sur « Ouvrir Réglages » : cette fenêtre se range à côté et te montre quoi activer. Je vois tout seul quand c'est fait."
    let setupQuitLater = "Si macOS propose « Quitter et rouvrir », choisis « Plus tard » : je démarre de toute façon à la fin."
    let setupPermDone = "C'est tout bon, merci ! Tu pourras changer d'avis à tout moment dans Réglages."
    let setupOpenSettings = "Ouvrir Réglages"
    let setupGuideTitle = "Active Botsitter ici"
    func setupGuideBody(_ pane: String) -> String { "Dans « \(pane) », active l'interrupteur à côté de Botsitter. Je reviens tout seul dès que c'est fait." }
    let setupGuideDrag = "Pas dans la liste ? Glisse mon icône dedans."
    let setupReopenSettings = "Rouvrir Réglages"
    let setupBackToInstaller = "Revenir"
    let setupTasteTitle = "À ton goût"
    let setupTasteBody = "Choisis ma taille et mon style. Tu pourras tout changer plus tard, d'un clic droit sur moi."
    let setupLogin = "Me lancer à l'ouverture de session"
    let setupDoneTitle = "Tout est prêt !"
    let setupDoneBody = "Clique sur « Lancer Botsitter » et j'arrive dans mon coin. Quelques astuces avant :"
    let setupTips = [
        "Clic droit sur moi : mon menu, tes sessions et mes réglages.",
        "Glisse-moi dans le coin que tu préfères.",
        "Survole mes bulles pour voir ce que fait Claude.",
        "Quand Claude te demande la permission, réponds depuis ma carte.",
    ]
    let setupLaunch = "Lancer Botsitter"
    let setupNext = "Continuer"
    let setupLater = "Plus tard"
    let setupBack = "Retour"
    let setupAllSet = "Me voilà ! 🎉"

    // MARK: - Lot Claude
    let interrupted = "Interrompu"
    let compacting = "Compacte le contexte…"
    func failure(_ error: String?) -> String {
        switch error {
        case "rate_limit": return "Arrêté : limite d'usage atteinte"
        case "authentication_failed": return "Arrêté : connexion à Claude refusée, reconnecte-toi"
        case "oauth_org_not_allowed": return "Arrêté : ton organisation n'autorise pas cette connexion (clé API ou admin)"
        case "account_on_hold": return "Arrêté : compte suspendu"
        case "billing_error": return "Arrêté : problème de facturation"
        case "invalid_request": return "Arrêté : requête refusée par l'API"
        case "model_not_found": return "Arrêté : modèle introuvable"
        case "server_error": return "Arrêté : erreur du serveur Claude, réessaie"
        case "max_output_tokens": return "Arrêté : réponse trop longue"
        case "cloud_credential_error": return "Arrêté : identifiants cloud refusés"
        default: return "Arrêté : erreur de l'API"
        }
    }
    func resumesAt(day: String?, time: String) -> String { day.map { " · reprise le \($0) à \(time)" } ?? " · reprise à \(time)" }
    func inBackground(_ tasks: Int) -> String { "\(tasks) tâche\(tasks > 1 ? "s" : "") en fond" }
    func finishedWithBackground(_ tasks: Int) -> String { "Terminé · \(tasks) tâche\(tasks > 1 ? "s" : "") en fond" }
    func subagents(_ n: Int) -> String { "\(n) sous-agent\(n > 1 ? "s" : "")" }
    func lineDelta(added: Int, removed: Int) -> String {
        let unit = max(added, removed) > 1 ? "lignes" : "ligne"
        if removed == 0 { return "+\(added) \(unit)" }
        if added == 0 { return "−\(removed) \(unit)" }
        return "+\(added) −\(removed) \(unit)"
    }
    func rewritten(_ lines: Int) -> String { "réécrit, \(lines) ligne\(lines > 1 ? "s" : "")" }
    func moreLines(_ n: Int) -> String { "… \(n) ligne\(n > 1 ? "s" : "") …" }
    let outsideSandbox = "Hors bac à sable"
    let outsideProject = "hors du projet"
    let everyOccurrence = "Toutes les occurrences :"
    let mcpNeedsInput = "Un outil MCP attend ta réponse"
    let mcpOpensPage = "Un outil MCP te demande d'ouvrir une page"
    func mcpAsks(_ server: String, _ message: String) -> String { "\(server) (MCP) demande : \(message)" }
    func mcpOpensPage(_ server: String, _ message: String) -> String { "\(server) (MCP) veut ouvrir une page : \(message)" }
    let agentNeedsInput = "Attend ta réponse"
    let usageLimitLifted = "Limite d'usage levée : appuie sur Entrée pour reprendre"
    func awayNote(finished: [String], failed: [String], waiting: [String]) -> String {
        func list(_ names: [String]) -> String {
            let shown = names.prefix(2).joined(separator: " et ")
            return names.count > 2 ? "\(shown) +\(names.count - 2)" : shown
        }
        // What waits for you first: if the speech runs out of room, it is the end that goes.
        var parts: [String] = []
        if !waiting.isEmpty { parts.append("\(list(waiting)) t'\(waiting.count > 1 ? "attendent" : "attend")") }
        if !failed.isEmpty { parts.append("\(list(failed)) \(failed.count > 1 ? "se sont arrêtées" : "s'est arrêtée") sur une erreur") }
        if !finished.isEmpty { parts.append("\(list(finished)) \(finished.count > 1 ? "ont" : "a") fini") }
        return "Pendant ton absence : " + parts.joined(separator: ", ") + "."
    }
    func seeYourSession(_ name: String) -> String { "Je vois ta session « \(name) » 👀" }
    let tipHover = "Survole mes bulles : tu vois ce que fait chaque session."
    let tipAnswer = "Réponds ici ou dans Claude, comme tu préfères : la première réponse compte."
    let tipBack = "Clique sur le ✓ pour retourner à la session."
}
