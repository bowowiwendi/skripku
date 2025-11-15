#!/usr/bin/env bash
#
# setup-main.sh — WendyVpn installer (cleaned, consistent, safer)
# Added: Telegram notification function (send_telegram_notification)
#
# NOTE: Test in VM before production.

set -o pipefail
# set -e   # optional strict mode

# -------------------------
# Warna / output
# -------------------------
COLOR_OK="\e[92;1m"
COLOR_ERR="\e[1;31m"
COLOR_WARN="\e[33m"
COLOR_INFO="\e[36m"
COLOR_RESET="\033[0m"
COLOR_BG_GREEN="\033[42;37m"
COLOR_BG_RED="\033[41;37m"
PREFIX_OK="${COLOR_OK}--->${COLOR_RESET}"
PREFIX_ERR="${COLOR_ERR}[EROR]${COLOR_RESET}"

print_ok()    { echo -e "${PREFIX_OK} ${COLOR_INFO} $* ${COLOR_RESET}"; }
print_warn()  { echo -e "${PREFIX_OK} ${COLOR_WARN} $* ${COLOR_RESET}"; }
print_error() { echo -e "${PREFIX_ERR} ${COLOR_BG_RED} $* ${COLOR_RESET}"; }
print_step()  { echo -e "${COLOR_OK} =============================== ${COLOR_RESET}\n${COLOR_WARN} # $* ${COLOR_RESET}\n${COLOR_OK} =============================== ${COLOR_RESET}"; sleep 1; }

# -------------------------
# Globals
# -------------------------
REPO_RAW="https://raw.githubusercontent.com/bowowiwendi/WendyVpn/ABSTRAK/"
DOMAIN=""
ipsaya="$(wget -qO- ipinfo.io/ip || true)"
OS_ID="$(grep -w ID /etc/os-release | cut -d'=' -f2 | tr -d '"' || true)"
OS_NAME="$(grep -w PRETTY_NAME /etc/os-release | cut -d'=' -f2 | tr -d '"' || true)"

# Telegram defaults (can be overridden by env vars or /root/.telegram.conf)
TELEGRAM_CHAT_ID="${TELEGRAM_CHAT_ID:-5162695441}"
TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-7117869623:AAHBmgzOUsmHBjcm5TFir9JmaZ_X7ynMoF4}"
TELEGRAM_TIMEOUT="${TELEGRAM_TIMEOUT:-30}"

# -------------------------
# Helpers
# -------------------------
backup_file() {
    local f="$1"
    if [ -f "$f" ]; then
        cp -a "$f" "${f}.bak_$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
    fi
}

check_port_free() {
    local port="$1"
    if ss -tulpn 2>/dev/null | awk '{print $5 " " $0}' | grep -E "[:.]$port($|:)" >/dev/null 2>&1; then
        return 1
    fi
    return 0
}

find_free_port_excluding() {
    local exclude="$1"
    local candidates=(22 109 143 4443 8443 2022 2222 2200 443 80)
    for p in "${candidates[@]}"; do
        if echo " $exclude " | grep -qw " $p "; then
            continue
        fi
        if check_port_free "$p"; then
            echo "$p"
            return 0
        fi
    done
    return 1
}

restart_service_safe() {
    local svc="$1"
    print_ok "Merestart layanan: $svc"
    if ! systemctl restart "$svc"; then
        print_error "Gagal merestart $svc — menampilkan log terbaru:"
        journalctl -u "$svc" -n 80 --no-pager || true
        return 1
    fi
    return 0
}

# -------------------------
# Telegram notification
# -------------------------
# send_telegram_notification [password]
# If password omitted, message will show "(Tidak diubah/digunakan saat ini)"
send_telegram_notification() {
    local passwd="$1"
    local CHATID="${TELEGRAM_CHAT_ID}"
    local TOKEN="${TELEGRAM_BOT_TOKEN}"
    local TIMES="${TELEGRAM_TIMEOUT}"

    if [[ -z "$CHATID" || -z "$TOKEN" ]]; then
        print_warn "Telegram CHATID atau TOKEN kosong — notifikasi dilewati."
        return 0
    fi

    local URL="https://api.telegram.org/bot${TOKEN}/sendMessage"
    local ipaddr="${ipsaya:-$(wget -qO- ipinfo.io/ip || echo 'Tidak Diketahui')}"
    local domain_local="${DOMAIN:-$(cat /etc/xray/domain 2>/dev/null || echo 'Tidak Ditemukan')}"
    local DATE_FORMAT
    DATE_FORMAT=$(date '+%d-%m-%Y')
    local TIME_FORMAT
    TIME_FORMAT=$(date '+%H:%M:%S')

    local USRSC
    USRSC=$(wget -qO- https://raw.githubusercontent.com/bowowiwendi/ipvps/main/main/ip 2>/dev/null | grep "$ipaddr" | awk '{print $2}' | head -n1 || echo "N/A")
    local EXPSC
    EXPSC=$(wget -qO- https://raw.githubusercontent.com/bowowiwendi/ipvps/main/main/ip 2>/dev/null | grep "$ipaddr" | awk '{print $3}' | head -n1 || echo "N/A")

    local passwd_display
    if [[ -z "$passwd" ]]; then
        passwd_display="<i>(Tidak diubah/digunakan saat ini)</i>"
    else
        # escape HTML special chars minimally
        local esc_pwd
        esc_pwd=$(echo "$passwd" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
        passwd_display="<code>${esc_pwd}</code>"
    fi

    local TEXT="<b>✅ INSTALASI WENDY VPN SELESAI ✅</b>

🖥️ <b>INFORMASI VPS</b>
🆔 <b>ID :</b> <code>${USRSC}</code>
🌐 <b>Domain :</b> <code>${domain_local}</code>
🌍 <b>Wildcard :</b> <code>*.${domain_local}</code>
📅 <b>Tanggal :</b> <code>${DATE_FORMAT}</code>
🕘 <b>Waktu :</b> <code>${TIME_FORMAT}</code>
📡 <b>IP VPS :</b> <code>${ipaddr}</code>
⏳ <b>Exp Sc :</b> <code>${EXPSC}</code>

🔐 <b>Akun Login</b>
👤 <b>Username :</b> <code>root</code>
🔑 <b>Password :</b> ${passwd_display}

💾 <i>Simpan informasi ini baik-baik!</i>"

    local REPLY_MARKUP='{"inline_keyboard":[[{"text":"🌐 Website","url":"https://t.me/wendivpn"},{"text":"🛠 Kontak","url":"https://wa.me/6283153170199"}]]}'

    print_ok "Mengirim notifikasi ke Telegram (Chat ID: $CHATID)..."
    local CURL_OUTPUT
    CURL_OUTPUT=$(curl -s --max-time "$TIMES" \
        --data-urlencode "chat_id=${CHATID}" \
        -d "disable_web_page_preview=1" \
        --data-urlencode "text=${TEXT}" \
        -d "parse_mode=HTML" \
        --data-urlencode "reply_markup=${REPLY_MARKUP}" \
        "${URL}" 2>&1)
    local CURL_EXIT=$?
    if [ $CURL_EXIT -ne 0 ]; then
        print_error "Gagal mengirim notifikasi (curl exit $CURL_EXIT). Output: $CURL_OUTPUT"
        return 1
    fi

    # crude success check
    if echo "$CURL_OUTPUT" | grep -q '"ok":true'; then
        print_ok "Notifikasi Telegram berhasil dikirim."
        return 0
    else
        print_warn "Respons Telegram tidak pasti: $CURL_OUTPUT"
        return 1
    fi
}

# -------------------------
# Validasi awal
# -------------------------
if [ "$(id -u)" -ne 0 ]; then
    print_error "Script harus dijalankan sebagai root"
    exit 1
fi

if [ -z "$ipsaya" ]; then
    print_error "Gagal mendeteksi IP publik (ipsaya kosong). Pastikan server punya akses keluar."
    exit 1
fi
print_ok "IP publik: $ipsaya"

if [[ "$OS_ID" != "ubuntu" && "$OS_ID" != "debian" ]]; then
    print_error "OS tidak didukung: $OS_NAME ($OS_ID)"
    exit 1
fi
print_ok "OS: $OS_NAME ($OS_ID)"

# -------------------------
# Domain selection
# -------------------------
pasang_domain() {
    print_step "MENJALANKAN pasang_domain"

    if [ -n "$1" ]; then
        DOMAIN="$1"
    fi

    if [ -n "$DOMAIN" ]; then
        print_ok "Menggunakan domain dari argumen: $DOMAIN"
    else
        echo -e "===============================\n  Please select a domain type\n==============================="
        echo "1) Your Domain"
        echo "2) Random Domain (default)"
        read -t 30 -p "Pilihan [1-2] (default 2): " choice || true
        if [[ "$choice" == "1" ]]; then
            read -p "SUBDOMAIN: " DOMAIN
        else
            print_ok "Menjalankan random.sh untuk membuat domain acak..."
            wget -q "${REPO_RAW}files/random.sh" -O /tmp/random.sh && chmod +x /tmp/random.sh && /tmp/random.sh || true
            if [ -f /root/domain ]; then
                DOMAIN="$(< /root/domain)"
            fi
        fi
    fi

    if [ -z "$DOMAIN" ]; then
        print_error "Domain tidak terdefinisi. Keluar."
        exit 1
    fi

    mkdir -p /etc/xray
    echo "$DOMAIN" >/etc/xray/domain
    echo "$DOMAIN" >/root/domain
    echo "$DOMAIN" >/root/scdomain 2>/dev/null || true
    print_ok "Domain diset: $DOMAIN"
}

# -------------------------
# Basic setup / packages
# -------------------------
first_setup() {
    print_step "MENJALANKAN first_setup"
    timedatectl set-timezone Asia/Jakarta || print_warn "Gagal set timezone"
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections

    apt update -y || true
    apt install -y haproxy || print_warn "Gagal menginstal haproxy (cek repositori)"
    print_ok "first_setup selesai"
}

base_package() {
    print_step "MENJALANKAN base_package"
    apt update -y
    apt upgrade -y
    apt install -y zip pwgen openssl netcat-openbsd socat cron bash-completion figlet \
        chrony ntpdate sudo debconf-utils software-properties-common netfilter-persistent \
        speedtest-cli vnstat libnss3-dev libnspr4-dev pkg-config libpam0g-dev libcap-ng-dev \
        libcap-ng-utils libselinux1-dev libcurl4-nss-dev flex bison make libnss3-tools libevent || print_warn "Beberapa paket gagal diinstall"
    systemctl enable chrony 2>/dev/null || true
    systemctl restart chrony 2>/dev/null || true
    ntpdate pool.ntp.org 2>/dev/null || true
    apt remove --purge -y exim4 ufw firewalld 2>/dev/null || true
    print_ok "base_package selesai"
}

# -------------------------
# SSL via acme.sh
# -------------------------
pasang_ssl() {
    print_step "MENJALANKAN pasang_ssl"
    local domain="$DOMAIN"
    mkdir -p /root/.acme.sh
    rm -f /etc/xray/xray.key /etc/xray/xray.crt

    local stop_svc
    stop_svc="$(lsof -i:80 -P -n 2>/dev/null | awk 'NR>1{print $1}' | head -n1 || true)"
    if [ -n "$stop_svc" ]; then
        systemctl stop "$stop_svc" 2>/dev/null || true
    fi
    systemctl stop nginx 2>/dev/null || true

    curl -sS https://acme-install.netlify.app/acme.sh -o /root/.acme.sh/acme.sh || print_error "Gagal download acme.sh"
    chmod +x /root/.acme.sh/acme.sh
    /root/.acme.sh/acme.sh --upgrade --auto-upgrade >/dev/null 2>&1 || true
    /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null 2>&1 || true

    if ! /root/.acme.sh/acme.sh --issue -d "$domain" --standalone -k ec-256; then
        print_error "Gagal issue sertifikat untuk $domain"
    else
        /root/.acme.sh/acme.sh --installcert -d "$domain" --fullchainpath /etc/xray/xray.crt --keypath /etc/xray/xray.key --ecc || print_error "Gagal install cert"
        chmod 644 /etc/xray/xray.key || true
        print_ok "SSL terpasang untuk $domain"
    fi
}

# -------------------------
# Xray / nginx / haproxy config
# -------------------------
make_folder_xray() {
    print_step "MENJALANKAN make_folder_xray"
    mkdir -p /etc/{vmess,vless,trojan,shadowsocks,ssh,bot}
    mkdir -p /usr/bin/xray /var/log/xray /var/www/html /etc/kyt/files/{vmess,vless,trojan,ssh}/ip /etc/files/{vmess,vless,trojan,ssh}
    touch /etc/xray/domain /var/log/xray/{access.log,error.log}
    touch /etc/{vmess/.vmess.db,vless/.vless.db,trojan/.trojan.db,shadowsocks/.shadowsocks.db,ssh/.ssh.db,bot/.bot.db}
    chmod +x /var/log/xray 2>/dev/null || true
    print_ok "Folder Xray dibuat"
}

install_xray() {
    print_step "MENJALANKAN install_xray"
    local XRAY_VERSION="v25.1.30"
    mkdir -p /run/xray
    chown www-data.www-data /run/xray 2>/dev/null || true
    if ! bash -c "$(curl -sL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install -u www-data --version "$XRAY_VERSION"; then
        print_warn "Gagal install Xray via script auto. Lanjutkan konfigurasi manual."
    fi

    wget -q -O /etc/xray/config.json "${REPO_RAW}cfg_conf_js/config.json" || print_warn "Gagal download config.json"
    wget -q -O /etc/systemd/system/runn.service "${REPO_RAW}files/runn.service" || true
    wget -q -O /etc/haproxy/haproxy.cfg "${REPO_RAW}cfg_conf_js/haproxy.cfg" || true
    wget -q -O /etc/nginx/conf.d/xray.conf "${REPO_RAW}cfg_conf_js/xray.conf" || true
    sed -i "s/xxx/${DOMAIN}/g" /etc/haproxy/haproxy.cfg 2>/dev/null || true
    sed -i "s/xxx/${DOMAIN}/g" /etc/nginx/conf.d/xray.conf 2>/dev/null || true
    curl -s "${REPO_RAW}cfg_conf_js/nginx.conf" -o /etc/nginx/nginx.conf 2>/dev/null || true

    if [ -f /etc/xray/xray.crt ] && [ -f /etc/xray/xray.key ]; then
        cat /etc/xray/xray.crt /etc/xray/xray.key | tee /etc/haproxy/hap.pem >/dev/null 2>&1 || true
    fi

    cat >/etc/systemd/system/xray.service <<'EOF'
[Unit]
Description=Xray Service
Documentation=https://github.com
After=network.target nss-lookup.target

[Service]
User=www-data
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload 2>/dev/null || true
    print_ok "install_xray selesai"
}

# -------------------------
# SSH, Dropbear, banners
# -------------------------
setup_ssh() {
    print_step "MENJALANKAN setup_ssh"
    backup_file /etc/pam.d/common-password
    if wget -q -O /etc/pam.d/common-password "${REPO_RAW}files/password"; then
        chmod 644 /etc/pam.d/common-password
    else
        print_warn "Gagal download common-password, menggunakan yang ada"
    fi

    apt install -y openssh-server || print_warn "openssh-server gagal/atau sudah terinstall"

    cat >/etc/systemd/system/rc-local.service <<'END'
[Unit]
Description=/etc/rc.local Compatibility
ConditionPathExists=/etc/rc.local
[Service]
Type=forking
ExecStart=/etc/rc.local start
TimeoutSec=0
StandardOutput=tty
RemainAfterExit=yes
SysVStartPriority=99
[Install]
WantedBy=multi-user.target
END

    cat >/etc/rc.local <<'END'
#!/bin/sh -e
# rc.local (keamanan: jangan taruh konfigurasi kritis di sini)
exit 0
END

    chmod +x /etc/rc.local
    systemctl enable --now rc-local.service 2>/dev/null || true

    cat >/etc/sysctl.d/99-disable-ipv6.conf <<'END'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
END
    sysctl --system >/dev/null 2>&1 || true

    if [ -f /etc/ssh/sshd_config ]; then
        sed -i 's/^[[:space:]]*AcceptEnv/#AcceptEnv/g' /etc/ssh/sshd_config || true
    fi

    print_ok "setup_ssh selesai"
}

ins_SSHD() {
    print_step "MENJALANKAN ins_SSHD"
    backup_file /etc/ssh/sshd_config
    if wget -q -O /etc/ssh/sshd_config "${REPO_RAW}files/sshd"; then
        chmod 644 /etc/ssh/sshd_config
    else
        print_warn "Gagal download sshd_config, cek file local"
    fi

    SSH_PORT="$(awk '/^[[:space:]]*Port[[:space:]]+/{print $2; exit}' /etc/ssh/sshd_config || true)"
    if [ -z "$SSH_PORT" ]; then
        SSH_PORT=22
        echo "Port $SSH_PORT" >>/etc/ssh/sshd_config
    fi
    print_ok "OpenSSH akan menggunakan port: $SSH_PORT"

    restart_service_safe ssh || print_warn "Restart ssh gagal"
}

ins_dropbear() {
    print_step "MENJALANKAN ins_dropbear"
    apt update -y
    apt install -y dropbear || print_warn "dropbear install issue"

    backup_file /etc/default/dropbear
    if wget -q -O /etc/default/dropbear "${REPO_RAW}cfg_conf_js/dropbear.conf"; then
        chmod 644 /etc/default/dropbear
    else
        print_warn "Gagal download dropbear.conf; gunakan default"
    fi

    if ! grep -q '^DROPBEAR_PORT=' /etc/default/dropbear 2>/dev/null; then
        echo "DROPBEAR_PORT=143" >>/etc/default/dropbear
    fi

    SSH_PORT="$(awk '/^[[:space:]]*Port[[:space:]]+/{print $2; exit}' /etc/ssh/sshd_config || true)"
    [ -z "$SSH_PORT" ] && SSH_PORT=22

    CURRENT_DROPBEAR_PORT="$(awk -F= '/^DROPBEAR_PORT=/{print $2; exit}' /etc/default/dropbear | tr -d '"')" || CURRENT_DROPBEAR_PORT=143
    if [ -z "$CURRENT_DROPBEAR_PORT" ]; then CURRENT_DROPBEAR_PORT=143; fi

    if ! check_port_free "$CURRENT_DROPBEAR_PORT" || [ "$CURRENT_DROPBEAR_PORT" = "$SSH_PORT" ]; then
        NEW_PORT="$(find_free_port_excluding "$SSH_PORT")" || true
        if [ -n "$NEW_PORT" ]; then
            sed -i 's/^DROPBEAR_PORT=.*/DROPBEAR_PORT='"$NEW_PORT"'/' /etc/default/dropbear 2>/dev/null || echo "DROPBEAR_PORT=$NEW_PORT" >> /etc/default/dropbear
            CURRENT_DROPBEAR_PORT="$NEW_PORT"
            print_ok "Dropbear diubah ke port bebas: $CURRENT_DROPBEAR_PORT"
        else
            print_warn "Tidak menemukan port bebas, tetap menggunakan $CURRENT_DROPBEAR_PORT"
        fi
    fi

    if ! grep -q '^DROPBEAR_BANNER=' /etc/default/dropbear 2>/dev/null; then
        echo 'DROPBEAR_BANNER="/etc/banner.txt"' >>/etc/default/dropbear
    else
        sed -i 's@^DROPBEAR_BANNER=.*@DROPBEAR_BANNER="/etc/banner.txt"@' /etc/default/dropbear
    fi

    restart_service_safe dropbear || print_warn "Restart dropbear gagal"
    print_ok "ins_dropbear selesai (port: $CURRENT_DROPBEAR_PORT)"
}

ins_Fail2ban() {
    print_step "MENJALANKAN ins_Fail2ban"
    apt install -y fail2ban || print_warn "fail2ban gagal diinstall"
    backup_file /etc/banner.txt
    wget -q -O /etc/banner.txt "${REPO_RAW}banner/issue.net" || print_warn "Gagal download banner"
    if ! grep -q '^Banner /etc/banner.txt' /etc/ssh/sshd_config 2>/dev/null; then
        echo 'Banner /etc/banner.txt' >>/etc/ssh/sshd_config
    fi
    if [ -f /etc/default/dropbear ]; then
        if grep -q '^DROPBEAR_BANNER=' /etc/default/dropbear 2>/dev/null; then
            sed -i 's@^DROPBEAR_BANNER=.*@DROPBEAR_BANNER="/etc/banner.txt"@' /etc/default/dropbear
        else
            echo 'DROPBEAR_BANNER="/etc/banner.txt"' >>/etc/default/dropbear
        fi
    fi
    restart_service_safe ssh || true
    restart_service_safe dropbear || true
    print_ok "ins_Fail2ban selesai"
}

ins_restart() {
    print_step "MENJALANKAN ins_restart"
    systemctl daemon-reload 2>/dev/null || true

    local svcs=(nginx ssh dropbear fail2ban vnstat haproxy cron netfilter-persistent ws xray)
    for svc in "${svcs[@]}"; do
        restart_service_safe "$svc" || print_warn "Restart $svc bermasalah"
    done

    local enable_svcs=(nginx ssh dropbear fail2ban vnstat cron haproxy netfilter-persistent ws xray rc-local)
    for svc in "${enable_svcs[@]}"; do
        systemctl enable "$svc" 2>/dev/null || true
    done

    history -c
    echo "unset HISTFILE" >>/etc/profile || true

    rm -f /root/openvpn /root/openvpn_setup.sh /root/key.pem /root/cert.pem /root/bbr.sh /root/limit.sh || true
    print_ok "ins_restart selesai"
}

enable_services() {
    print_step "MENJALANKAN enable_services"
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable --now cron netfilter-persistent rc-local 2>/dev/null || true
    restart_service_safe nginx || true
    restart_service_safe xray || true
    restart_service_safe haproxy || true
    print_ok "enable_services selesai"
}

# -------------------------
# High-level installer flow
# -------------------------
install() {
    print_step "MULAI PROSES INSTALASI"
    pasang_domain "$DOMAIN"
    first_setup
    base_package
    make_folder_xray
    setup_ssh
    pasang_ssl

    nginx_install() { apt install -y nginx || print_warn "nginx gagal diinstall"; print_ok "nginx_install selesai"; }
    nginx_install

    install_xray
    ins_SSHD
    ins_dropbear

    ins_vnstat() {
        apt install -y vnstat || print_warn "vnstat failed"
        restart_service_safe vnstat || true
    }
    ins_vnstat

    ins_Fail2ban
    ins_restart
    enable_services

    # Send Telegram notification (no reboot by default)
    # If you want to include generated root password, pass it here:
    send_telegram_notification || print_warn "Notifikasi Telegram gagal"

    print_ok "Instalasi selesai. Periksa layanan dan log sebelum reboot."
}

# -------------------------
# Entry point
# -------------------------
install

# End of file
