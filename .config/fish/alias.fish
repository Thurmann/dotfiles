# Aliases
alias e='eza --icons --git -la --tree --level=1'
alias ez 'eza -lah'
alias ezt 'eza -laTh --level=2 --git --icons'
alias ezd 'eza -laTh --git --icons'

# PracticeCLI: explain answers, show the answer after the last try, one try per question
alias prl 'practice -xst 1'
# prld: like prl, plus the full report of every question and answer at the end
alias prld 'practice -xsDt 1'

# Maven
alias mvnit="mvn -T 4 clean install -Dintegration-test=true"
alias mvnp="mvn -T 4 clean install -Dpackaging=true"
alias mvnitp="mvn -T 4 clean install -Dpackaging=true -Dintegration-test=true"
alias mvnskp="mvn -T 4 clean install -DskipTests && ./deploy.sh"
alias mvnf='mvn -T 4 install -DskipTests -pl \!(find *schemas -maxdepth 0)'
alias mvnin='mvn -T 4 clean install'

alias mvndit="mvnd clean install -Dintegration-test=true"
alias mvndp="mvnd clean install -Dpackaging=true"
alias mvnditp="mvnd clean install -Dpackaging=true -Dintegration-test=true"
alias mvndskp="mvnd clean install -DskipTests && ./deploy.sh"
alias mvndf='mvnd install -DskipTests -pl \!(find *schemas -maxdepth 0)'
alias mvndin='mvnd -T 4 clean install'

# Java
alias java11 'mise shell java@temurin-11'
alias java17 'mise shell java@temurin-17'
alias java21 'mise shell java@temurin-21'
alias java25 'mise shell java@temurin-25'
alias java27 'mise shell java@temurin-27'

# Docker
alias docker-compose-dev='docker-compose -f ~/workspace/ace-docker-compose-dev/docker-compose.yml'
alias dcd='docker-compose-dev'
alias dcdup='docker compose -f ~/workspace/ace-docker-compose-dev/docker-compose.yml up -d'
alias dcddo='docker compose -f ~/workspace/ace-docker-compose-dev/docker-compose.yml down'
