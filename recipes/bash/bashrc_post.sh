# bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)"
source $SCRIPT_DIR/bashrc_common.sh

# Set up environment variables
export PATH="$HOME/bin:$PATH"
export RIPGREP_CONFIG_PATH=$HOME"/.rgrc"
export LESSOPEN="| /usr/share/source-highlight/src-hilite-lesspipe.sh %s"
export LESS=' -R '

# Set up PS colors
function prompt_func {
    local ps1="${cGrey}${debian_chroot:+($debian_chroot)}${cGreen}\u${cGrey}:"

    if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        local baseDirRelative=$(git rev-parse  --show-cdup)
        if [ -z ${baseDirRelative} ]; then
            local baseDir=$(dirname $(pwd))
        else
            local baseDir=$(dirname $(cd ${baseDirRelative} && pwd))
        fi
        local repoDir=$(realpath -s --relative-base=${baseDir} $(pwd))
        local baseDir=$(realpath -s --relative-base=${HOME} ${baseDir})
        if [[ ${baseDir} == "." ]]; then
            local baseDir="~"
        elif [[ ${baseDir:0:1} != "/" ]]; then
            local baseDir="~/${baseDir}"
        fi

        # Verify the result
        local reference=$(dirs +0)
        if [[ "${baseDir}/${repoDir}" != "${reference}" ]]; then
            ps1+="${cRed}\w"
        else
            local dirLength=$(echo "${baseDir}/${repoDir}" | wc -c)
            if [[ ${dirLength} -gt 48 ]]; then
                local baseDir=$(echo "${baseDir}" | sed -r 's|/([^/]{,2})[^/]*|/\1..|g')
            fi

            ps1+="${cBlue}${baseDir}/${cCyan}${repoDir}"

            local gitBranch=$(git branch --show-current)
            if [[ ${#gitBranch} -gt 24 ]]; then
                local gitBranch="~${gitBranch:(-24)}"
            fi
            ps1+="${cGrey}:${gitBranch}"
        fi
    else
        ps1+="${cBlue}\w"
    fi

    jobs > /dev/null 2>&1
    local jobCount="$(jobs | wc -l)"
    if [[ $jobCount != 0 ]]; then
        ps1+="${cGrey}:${cPurple}${jobCount}"
    fi

    export PS1="${ps1}${cGrey}\$${cNone} "
}

export PROMPT_COMMAND=prompt_func

# Functions
r.view() {
    if [ "$#" -ne 1 ]; then
        echo "view error: provide 1 argument"
        return;
    fi

    /bin/bash ~/.config/lf/preview.sh "$1"
}

r.gdb() {
    local id="$(tmux split-window -p 60 -hPF "#D" "tail -f /dev/null")"
    tmux last-pane
    local tty="$(tmux display-message -p -t "$id" '#{pane_tty}')"
    gdb -ex "dashboard -output $tty" "$@"
    tmux kill-pane -t "$id"
}

r.storage_open() {
    if [ "$#" -ne 1 ]; then
        printf "${cRed}specify the device${cNone}\n"
        return;
    fi

    if [ ! -z "$(mount | grep " on /storage ")" ]; then
        printf "${cRed}/storage is busy${cNone}\n"
        return;
    fi

    if [ ! -d "/storage" ]; then
        sudo mkdir -p /storage
        sudo chmod u+rw /storage
    fi

    sudo cryptsetup luksOpen ${1} usb_storage
    sudo mount /dev/mapper/usb_storage /storage
}

r.storage_close() {
    if [ -z "$(mount | grep "/dev/mapper/usb_storage on /storage type ext4")" ]; then
        printf "${cRed}/storage is not mount${cNone}\n"
        return;
    fi

    sudo umount -l /storage
    sudo cryptsetup close usb_storage
}

r.storage_sync() {
    if [ -z ${REG_CONFIG_DIR} ] || [ -z ${REG_STORAGE_DIR} ]; then
        echo "required variables are not set"
        return;
    fi

    if [ -z "$(mount | grep "/dev/mapper/usb_storage on /storage type ext4")" ]; then
        printf "${cRed}/storage is not mount${cNone}\n"
        return;
    fi

    DEVICE=$(findmnt -n -o SOURCE --target "/storage")
    DEVICE_SIZE_GIB=$(lsblk -b -dn -o SIZE "${DEVICE}")
    DEVICE_SIZE_GIB=$((DEVICE_SIZE_GIB / 1024 / 1024 / 1024))

    CONTENT_SIZE_GIB=$(du -sb "$REG_CONFIG_DIR" | awk '{printf "%d\n", ($1 + 1073741823) / 1073741824}')
    CONTENT_SIZE_GIB=$((CONTENT_SIZE_GIB + $(du -sb "$REG_STORAGE_DIR" | awk '{printf "%d\n", ($1 + 1073741823) / 1073741824}')))

    if [ "$CONTENT_SIZE_GIB" -gt "$DEVICE_SIZE_GIB" ]; then
        echo "Storage size is not sufficient"
        return;
    fi

    unison storage ${REG_CONFIG_DIR} /storage/regconfig
    unison storage ${REG_STORAGE_DIR} /storage/storage
}

r.gpg_encrypt() {
    if [ "$#" -ne 1 ]; then
        printf "${cRed}specify the file/directory${cNone}\n"
        return;
    fi

    local input="${1}"
    if [ ! -e "${input}" ]; then
        printf "${cRed}${input} not found${cNone}\n"
        return;
    fi

    if [ "$(pwd)" != "$(dirname $(realpath "${input}"))" ]; then
        printf "${cRed}${input} is located outside this directory${cNone}\n"
        return;
    fi

    local input="$(basename ${input})"
    local cleanup=""
    if [ -d "${input}" ]; then
        local archive="${input}.tar"
        if [ -e "${archive}" ]; then
            printf "${cRed}can't create ${archive}. file already exists${cNone}\n"
            return;
        fi

        tar cvf "${archive}" "${input}"
        local input="${archive}"
        local cleanup="${archive}"
    elif [ ! -f "${input}" ]; then
        printf "${cRed}${input} is neither file nor directory${cNone}\n"
        return;
    fi

    local output="${input}.gpg"
    if [ -e "${output}" ]; then
        printf "${cRed}${output} already exists${cNone}\n"
    else
        gpg --symmetric --cipher-algo AES256 --no-symkey-cache --output "${output}" "${input}"
        if [ -e "${output}" ]; then
            echo "${output} created"
        else
            printf "${cRed}${output} hasn't been created. something went wrong${cNone}\n"
        fi
    fi

    if [ ! -z "${cleanup}" ]; then
        rm "${cleanup}"
    fi
}

r.gpg_decrypt() {
    if [ "$#" -ne 1 ]; then
        printf "${cRed}specify the encrypted file${cNone}\n"
        return;
    fi

    local input="${1}"
    if [ ! -f "${input}" ]; then
        printf "${cRed}${input} is not a file${cNone}\n"
        return;
    fi

    if [ "$(pwd)" != "$(dirname $(realpath "${input}"))" ]; then
        printf "${cRed}${input} is located outside this directory${cNone}\n"
        return;
    fi

    local input="$(basename ${input})"
    if [ "${input##*.}" != "gpg" ]; then
        printf "${cRed}${input} is not gpg signed file${cNone}\n"
        return;
    fi

    local output="${input%.*}"
    if [ -e "${output}" ]; then
        printf "${cRed}${output} already exists${cNone}\n"
        return;
    fi

    gpg --decrypt --cipher-algo AES256 --no-symkey-cache --output "${output}" "${input}"
    if [ ! -e "${output}" ]; then
        printf "${cRed}${output} hasn't been created. something went wrong${cNone}\n"
        return;
    fi

    if [ "${output##*.}" != "tar" ]; then
        echo "${output} created"
        return;
    fi

    local directory="${output%.*}"
    if [ -e "${directory}" ]; then
        printf "${cRed}${directory} already exists${cNone}\n"
    else
        tar xvf "${output}"
        if [ -e "${output}" ]; then
            echo "${directory} created"
        else
            printf "${cRed}${directory} hasn't been created. something went wrong${cNone}\n"
        fi
    fi

    rm "${output}"
}

r.docker_agentic_attach() {
    if ! command -v docker &> /dev/null; then
        printf "${cRed}docker is not installed${cNone}\n"
        return
    fi

    if ! docker info &> /dev/null; then
        printf "${cRed}docker daemon is not running${cNone}\n"
        return
    fi

    local CONTAINER_NAME="agentic-session"
    local IMAGE_NAME="agentic"

    if [ ! "$(docker ps -aq -f name=^/${CONTAINER_NAME}$)" ]; then
        if ! docker image inspect "$IMAGE_NAME" &> /dev/null; then
            echo "docker image '$IMAGE_NAME' does not exist locally"
            return
        fi

        docker run \
            --rm \
            -dit \
            --init \
            --network host \
            --pids-limit=512 \
            --cap-drop=ALL \
            --security-opt=no-new-privileges \
            --name "${CONTAINER_NAME}" \
            --detach-keys="ctrl-^" \
            -u "${IMAGE_NAME}" \
            -v /home/${USER}/.config/opencode:/home/agentic/.config/opencode:rw \
            -v /home/${USER}/.config/opencode/share:/home/agentic/.local/share/opencode:rw \
            -v /home/${USER}/.config/regconfig/recipes/opencode/opencode.json:/home/${USER}/.config/regconfig/recipes/opencode/opencode.json:rw \
            -v /home/${USER}/.kimi-code:/home/agentic/.kimi-code:rw \
	    -v /home/${USER}/dev:/home/${USER}/dev:rw \
	    -w /home/${USER}/dev \
            "${IMAGE_NAME}" \
            /bin/sh -c 'trap "exit 0" TERM INT; while true; do sleep 86400 & wait $!; done'
    fi

    docker exec -it -u "${IMAGE_NAME}" "${CONTAINER_NAME}" /bin/bash
}

r.docker_agentic_stop() {
    if ! command -v docker &> /dev/null; then
        printf "${cRed}docker is not installed${cNone}\n"
        return
    fi

    if ! docker info &> /dev/null; then
        printf "${cRed}docker daemon is not running${cNone}\n"
        return
    fi

    local CONTAINER_NAME="agentic-session"

    if [ -z "$(docker ps -q -f name=^/${CONTAINER_NAME}$)" ]; then
        echo "container '$CONTAINER_NAME' is not currently running"
        return
    fi

    docker stop "$CONTAINER_NAME"
    echo "container '$CONTAINER_NAME' stopped"
}

r.git_activity() {
    commitCountLine="   commit  |  "
    addedLine="    added  |  "
    removedLine="  removed  |  "
    fileCountLine="     file  |  "
    dateLine="           |  "
    dayOfTheWeekLine="           |  "
    lineLength=14

    day=$(date -I --date='-27 day')
    last=$(date -I --date='+1 day')
    dayCount=$(date +%u -d "$day")
    while [ "$day" != "$last" ]; do
        if [[ ${dayCount} == 8 ]]; then
            dayCount=1
            dateLine="${dateLine}|  "
            dayOfTheWeekLine="${dayOfTheWeekLine}|  "
            commitCountLine="${commitCountLine}|  "
            addedLine="${addedLine}|  "
            removedLine="${removedLine}|  "
            fileCountLine="${fileCountLine}|  "
            lineLength=$((lineLength + 3))
            continue;
        fi

        if [[ ${dayCount} > 5 ]]; then
            dateLine="${dateLine}${cGrey}"
            dayOfTheWeekLine="${dayOfTheWeekLine}${cGrey}"
        fi

        # day of the week
        dayOfTheWeek=$(date +%a -d "$day")
        maxFieldLength=${#dayOfTheWeek}

        # date
        date=$(date +%e -d "$day" | sed 's/^ *//g')
        if [[ ${#date} > ${maxFieldLength} ]]; then
            maxFieldLength=${#date}
        fi

        # git stats
        added=0
        removed=0
        fileCount=0
        commitCount=0
        targetDate=$(date -I -d "$day")
        nextDate=$(date -I -d "$day + 1 day")
        lastCommit=$(git log --since="$targetDate" --until="$nextDate" --pretty=format:"%h" --no-patch -1)
        if [ ! -z "$lastCommit" ]; then
            previousCommit=$(git log --until="$targetDate" --pretty=format:"%h" --no-patch -1)
            while read line; do
                newAdded="$(echo "$line" | cut -f 1)"
                if [ "$newAdded" != "-" ]; then
                    added=$((added + newAdded))
                fi

                newRemoved="$(echo "$line" | cut -f 2)"
                if [ "$newRemoved" != "-" ]; then
                    removed=$((removed + newRemoved))
                fi

                ((fileCount++))
            done <<<$(git diff --numstat "$previousCommit" "$lastCommit")

            commitCount=$(git rev-list --count "$previousCommit".."$lastCommit")

            if [[ ${#commitCount} > ${maxFieldLength} ]]; then
                maxFieldLength=${#commitCount}
            fi
            if [[ ${#added} > ${maxFieldLength} ]]; then
                maxFieldLength=${#added}
            fi
            if [[ ${#removed} > ${maxFieldLength} ]]; then
                maxFieldLength=${#removed}
            fi
            if [[ ${#fileCount} > ${maxFieldLength} ]]; then
                maxFieldLength=${#fileCount}
            fi
        fi

        if [ "$added" == "0" ]; then
            added=" "
        fi
        if [ "$removed" == "0" ]; then
            removed=" "
        fi
        if [ "$fileCount" == "0" ]; then
            fileCount=" "
        fi
        if [ "$commitCount" == "0" ]; then
            commitCount=" "
        fi

        ((maxFieldLength+=2))

        commitCountLine="${commitCountLine}${cYellow}${commitCount}${cNone}"
        length=${#commitCount}
        while [ "$length" != "$maxFieldLength" ]; do
            commitCountLine="${commitCountLine} "
            ((length++))
        done

        addedLine="${addedLine}${cGreen}${added}${cNone}"
        length=${#added}
        while [ "$length" != "$maxFieldLength" ]; do
            addedLine="${addedLine} "
            ((length++))
        done

        removedLine="${removedLine}${cRed}${removed}${cNone}"
        length=${#removed}
        while [ "$length" != "$maxFieldLength" ]; do
            removedLine="${removedLine} "
            ((length++))
        done

        fileCountLine="${fileCountLine}${fileCount}"
        length=${#fileCount}
        while [ "$length" != "$maxFieldLength" ]; do
            fileCountLine="${fileCountLine} "
            ((length++))
        done

        dateLine="${dateLine}${date}"
        length=${#date}
        while [ "$length" != "$maxFieldLength" ]; do
            dateLine="${dateLine} "
            ((length++))
        done

        dayOfTheWeekLine="${dayOfTheWeekLine}${dayOfTheWeek}"
        length=${#dayOfTheWeek}
        while [ "$length" != "$maxFieldLength" ]; do
            dayOfTheWeekLine="${dayOfTheWeekLine} "
            ((length++))
        done


        if [ ${dayCount} > 5 ]; then
            dateLine="${dateLine}${cNone}"
            dayOfTheWeekLine="${dayOfTheWeekLine}${cNone}"
        fi

        day=$(date -I -d "$day + 1 day")
        ((dayCount++))
        lineLength=$((lineLength + maxFieldLength))
    done

    separatorLine=$(printf '%*s' "$lineLength" | tr ' ' "-")

    echo "$separatorLine"
    printf "$commitCountLine\n"
    printf "$addedLine\n"
    printf "$removedLine\n"
    printf "$fileCountLine\n"
    echo "$separatorLine"
    printf "$dateLine\n"
    printf "$dayOfTheWeekLine\n"
}

r.help() {
    LF_OPEN_MODE="bnote" lf ${REG_CONFIG_DIR}/recipes/bash/notes
}

r.print_alphabet() {
    i=1; for c in {A..Z}; do ((i > 1 && i % 10 == 1)) && printf "\n"; printf "%s:%-2d  " "$c" "$i"; ((i++)); done; echo ""
}

# Add fzf key-bindings
source "$HOME/.local/share/nvim/site/plugged/fzf/shell/key-bindings.bash" &> /dev/null

# Launch tmux session
if $(command -v awesome &> /dev/null) && ! $(pgrep awesome &> /dev/null) && [ "$(tty)" == "/dev/tty1" ]; then
    startx
elif $(command -v tmux &> /dev/null) && ! [ -n "$TMUX" ] && [ -z "$(tmux lsc)" ]; then
    if tmux ls &> /dev/null; then
        tmux attach
    else
        cd ~/
        FILE=$HOME/tmux_main.sh
        if [ -f "$FILE" ]; then
            $FILE
        else
            tmux new -s main
        fi
    fi
fi

bind '"\C-xn":"lfcd\C-m"'
bind '"\C-xb":"nvim\C-m"'
bind '"\C-xp":"fzf\C-m"'
bind '"\C-xh":"r.help\C-m"'
