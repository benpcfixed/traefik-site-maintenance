#!/bin/bash
# shellcheck disable=SC2034
# traefik-site-maintenance - textes francais. WEB[] : vus par les visiteurs (entites
# HTML). MSG[] : ligne de commande (formats printf). Fichier en ASCII.

WEB[DATE_FORMAT]="%d/%m %H:%M"
WEB[BANNER]="Maintenance pr&eacute;vue &agrave;"
WEB[IN]="dans"
WEB[CLOSE]="Masquer le bandeau"
WEB[POPUP_TITLE]="Maintenance programm&eacute;e"
WEB[POPUP_TEXT]="Ce site sera indisponible &agrave; partir de"
WEB[POPUP_ADVICE]="Enregistrez votre travail en cours et reconnectez-vous plus tard."
WEB[BUTTON]="J&#39;ai compris"
WEB[APPS]="Concern&eacute; :"
WEB[RETURN]="Retour pr&eacute;vu :"
WEB[TITLE]="Maintenance en cours"
WEB[TEXT]="Ce site est momentan&eacute;ment indisponible pendant une op&eacute;ration de maintenance. Il sera bient&ocirc;t de retour."
WEB[AUTO_TITLE]="Service momentan&eacute;ment indisponible"
WEB[AUTO_TEXT]="Ce site ne r&eacute;pond pas pour le moment. Merci de r&eacute;essayer dans quelques minutes."
WEB[REFRESH]="Cette page se rafra&icirc;chit automatiquement toutes les minutes."
WEB[SUPPORT]="En cas d&#39;urgence, contactez le support :"

MSG[yes_no]="[o/N]"
MSG[err_no_envs]="Aucun environnement defini dans %s"
MSG[err_env_required]="Plusieurs environnements sont definis : utilisez -e <env>"
MSG[err_bad_env]="Environnement inconnu : %s"
MSG[err_write]="Ecriture impossible : %s"
MSG[err_not_generated]="Rien n'est encore genere : lancez d'abord \"maintenance.sh reload\""
MSG[err_container]="Le conteneur %s ne repond pas (docker logs)"
MSG[err_unknown_app]="Application '%s' inconnue dans l'environnement '%s'"
MSG[err_bad_time]="Heure invalide '%s' : minutes (15) ou heure (22:30)"
MSG[err_bad_ip]="Adresse invalide : %s"
MSG[err_value]="Valeur manquante apres %s"
MSG[err_no_apps]="Aucune application definie dans %s"
MSG[err_bad_name]="Nom invalide '%s' (minuscules, chiffres, - et _)"
MSG[err_config_dir]="Dossier Traefik absent ou non modifiable : %s"
MSG[err_check]="Configuration invalide : rien n'a ete modifie"
MSG[err_compose]="Echec de docker compose"
MSG[err_not_applied]="Traefik n'applique pas le changement sur '%s' (attendu : %s, reponse : %s)"
MSG[err_unknown_command]="Commande inconnue : %s"
MSG[err_unknown_option]="Option inconnue : %s"
MSG[err_python]="python3 est necessaire pour detect"
MSG[starting_container]="Demarrage de %s"
MSG[stopped]="arrete"
MSG[title_generate]="Generation"
MSG[title_warning]="Warning - %s"
MSG[title_final]="Maintenance - %s"
MSG[title_emergency]="Urgence"
MSG[title_auto]="Warning, puis maintenance a %2\$s - %1\$s"
MSG[title_all_off]="Retour a la normale - %s"
MSG[title_status]="Etat - %s"
MSG[title_test]="Reponse de chaque site a travers Traefik"
MSG[title_check]="Controle de la configuration"
MSG[generated]="Fichiers generes, etat en cours conserve"
MSG[reload_done]="Conteneurs redemarres"
MSG[stale_file]="Application retiree d'apps.conf, fichier supprime : %s"
MSG[already_final]="%s : deja en maintenance"
MSG[already_warning]="%s : warning deja en cours jusqu'a %s, decompte conserve"
MSG[warning_on]="%s : warning affiche, maintenance annoncee a %s"
MSG[warning_off]="%s : warning retire"
MSG[warning_only]="Simple annonce : lancez vous-meme maintenance-on, ou utilisez auto"
MSG[final_on]="%s : page de maintenance"
MSG[final_off]="%s : site rouvert"
MSG[all_off_done]="Retour a la normale termine - %s"
MSG[grace_info]="Delai de grace : %s min avant la bascule de %s"
MSG[countdown_warning]="Maintenance dans %02d:%02d (Ctrl+C : arreter ici, le warning reste)"
MSG[countdown_grace]="Delai de grace : %02d:%02d"
MSG[cancelled_meanwhile]="L'etat a ete modifie entre-temps : plus rien a faire"
MSG[emergency_on_all]="Tout ce qui passe par ce Traefik est ferme"
MSG[emergency_active]="URGENCE : tout est ferme (emergency-off pour rouvrir)"
MSG[emergency_still]="Urgence toujours active : tout reste ferme (emergency-off pour rouvrir)"
MSG[emergency_off]="Urgence levee"
MSG[emergency_check]="Fichiers d'urgence ecrits, mais resultat non confirme : verifiez tout de suite"
MSG[closed]="%s : ferme, verifie"
MSG[bg_started]="Lance en arriere-plan, journal : %s"
MSG[bg_cancel]="Annuler : %s -e %s all-off"
MSG[pending]="Delai de grace jusqu'a %2\$s : %1\$s"
MSG[status_until]="jusqu'a %s"
MSG[status_return]="retour prevu %s"
MSG[varnish_restart]="Redemarrage de %s"
MSG[varnish_ok]="Varnish est stable"
MSG[varnish_failed]="Varnish n'a pas redemarre correctement"
MSG[varnish_abort]="Varnish n'est pas stable : la maintenance n'est PAS levee"
MSG[varnish_disabled]="Varnish est desactive (TM_VARNISH_ENABLED)"
MSG[chk_value]="%s : valeur invalide '%s'"
MSG[chk_digest]="TM_NGINX_IMAGE n'est pas figee par empreinte (@sha256:...)"
MSG[chk_env]="envs.conf : ligne '%s' invalide (domaine ou variable obligatoire)"
MSG[chk_dup]="apps.conf : '%s' defini deux fois"
MSG[chk_target]="apps.conf, %s : cible invalide '%s'"
MSG[chk_option]="apps.conf, %s : option invalide '%s'"
MSG[chk_apps]="%s application(s)"
MSG[chk_group]="Groupe inconnu : %s"
MSG[chk_static_unknown]="TM_TRAEFIK_STATIC_FILE est vide : verifiez vous-meme que Traefik fait confiance a %s (voir README)"
MSG[chk_static_missing]="Lecture impossible : %s"
MSG[chk_trusted]="Traefik ne fait pas confiance au relais : ajoutez %s/32 a forwardedHeaders.trustedIPs"
MSG[chk_append]="Pendant un avertissement, l'adresse du relais s'ajoute a la fin de X-Forwarded-For. Traefik derriere un proxy (tunnel, CDN) : mettez notAppendXForwardedFor: true. Traefik expose directement : ne le mettez PAS (README)"
MSG[chk_auto_missing]="Traefik utilise maintenance-auto@file mais TM_AUTO_PAGE vaut \"no\" : tous les sites seraient en panne"
MSG[chk_auto_unused]="TM_AUTO_PAGE : ajoutez maintenance-auto@file aux middlewares de l'entry point, apres reload"
MSG[chk_docker]="Docker ne repond pas"
MSG[chk_network]="Reseau Docker introuvable : %s"
MSG[chk_summary]="%s erreur(s)"
MSG[detect_failed]="Echec de la detection"
MSG[detect_done]="Proposition ecrite dans %s : relisez-la, puis copiez-la vers apps.conf"
MSG[usage_logs]="Usage : logs relay|page|auto"
MSG[cancelled]="Annule"

MSG[inst_title]="Installation"
MSG[inst_need_docker]="docker et docker compose sont necessaires"
MSG[inst_need_root]="--group demande les droits root"
MSG[inst_ask_target]="Dossier d'installation"
MSG[inst_ask_config_dir]="Dossier dynamique de Traefik (file provider)"
MSG[inst_ask_network]="Reseau Docker partage avec Traefik"
MSG[inst_ask_relay_ip]="Adresse fixe libre sur ce reseau, pour le relais"
MSG[inst_ask_relay_url]="Adresse de Traefik sur ce reseau"
MSG[inst_bad_example]="Exemple inconnu : %s"
MSG[inst_confirm]="Installer dans %s ?"
MSG[inst_kept]="%s conserve"
MSG[inst_created]="%s cree"
MSG[inst_done]="Installe dans %s"
MSG[unin_title]="Desinstallation"
MSG[unin_confirm]="Rouvrir les sites et supprimer les conteneurs et les fichiers generes ?"
MSG[unin_auto]="Traefik utilise encore maintenance-auto@file (%s). Retirez-le et redemarrez Traefik d'abord, sinon tous les sites seraient en panne. --force pour ignorer."
MSG[unin_auto_unknown]="TM_AUTO_PAGE est actif : retirez maintenance-auto@file de Traefik et redemarrez-le d'abord, puis utilisez --force."
MSG[unin_removed]="Supprime : %s"
MSG[unin_failed]="Echec : %s"
MSG[unin_done]="Desinstalle. Retirez %s de forwardedHeaders.trustedIPs de Traefik."

tm_help() {
    cat << HELPEOF
traefik-site-maintenance $TM_VERSION

  ./maintenance.sh [-e <env>] <commande> [app] [options]

  Sans [app], ou avec "all" : toutes les applications de l'environnement.
  QUAND : minutes (15) ou heure (22:30). Defaut : ${TM_WARNING_MINUTES} min.

  auto [app] [QUAND]        Warning avec decompte, puis maintenance
  auto-bg [app] [QUAND]     Idem en arriere-plan
  warning-on [app] [QUAND]  Warning seul
  warning-off [app]
  maintenance-on [app]      Page de maintenance
  maintenance-off [app]
  all-off                   Retour a la normale

  emergency-on [app]        Ferme tout de suite, pour tous, sans warning.
                            Sans [app] : tout ce qui passe par ce Traefik
  emergency-off             (urgence-on et urgence-off marchent aussi)

  status | test             Etat, et reponse reelle de chaque site
  check | reload            Apres tout changement de configuration
  generate                  Comme reload, sans toucher aux conteneurs
  detect [--api [URL]]      Propose apps.conf depuis les routes de Traefik
  logs relay|page|auto
  varnish-restart | version | help

OPTIONS
  --return QUAND            Retour prevu, affiche aux visiteurs
  --message "TEXTE"         Texte libre, affiche aux visiteurs
  --ip ADRESSE[,ADRESSE]    Adresses gardant l'acces (defaut : TM_BYPASS_IPS)

ENVIRONNEMENTS
$(list_environments)
HELPEOF
}

tm_install_help() {
    cat << HELPEOF
sudo ./install.sh [options]        (demande ce qui manque)

  --lang en|fr           --target DOSSIER       --traefik-config-dir DOSSIER
  --network NOM          --relay-ip ADRESSE     --relay-url URL
  --example NOM          single-env, multi-env ou path-prefix
  --group NOM            groupe d'administration   --user NOM (repetable)
  --yes                  aucune question, valeurs par defaut
HELPEOF
}

tm_uninstall_help() {
    cat << HELPEOF
sudo ./uninstall.sh [options]

  --purge     supprime aussi ce dossier, les journaux et le groupe cree
  --yes       aucune question
  --force     continue meme si Traefik utilise encore maintenance-auto@file
HELPEOF
}

tm_next_steps() { # $1=dossier
    cat << HELPEOF

  1. Configuration statique de Traefik (voir README) : faire confiance a
     l'adresse du relais, puis redemarrer Traefik.
  2. cd $1
  3. Adapter maintenance.conf et envs.conf
  4. ./maintenance.sh detect, puis cp apps.conf.detected apps.conf
  5. ./maintenance.sh check && ./maintenance.sh reload && ./maintenance.sh test
HELPEOF
}
