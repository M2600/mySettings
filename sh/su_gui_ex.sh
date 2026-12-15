#!/bin/bash
# 別ユーザで GUI アプリを自分の X 画面・音声に出す。
#   使い方: su_gui_ex.sh <user> <command...>
#
# 方針:
#   - 画面: xhost で <user> だけを一時的に許可する。
#   - 音声: TCP は使わない（127.0.0.1 からは全ユーザが無認証で入れてしまうため）。
#           自分専用の pipewire-pulse をもう1つ起動し、そのソケットを
#           <user> だけが辿れる一時ディレクトリ（ACL）に置く。
#   - 後片付け: 監視用プロセスが pdeathsig で親の死亡を検知するので、
#           このスクリプトが SIGKILL されても xhost・音声サーバ・一時ファイルが残らない。
#   - ps に内部スクリプト全文が出ないよう、ファイル経由で渡す。

set -u

if [ $# -lt 2 ]; then
    echo "Usage: $0 <user> <command...>" >&2
    exit 1
fi
user=$1
shift

if ! id "$user" >/dev/null 2>&1; then
    echo "ユーザ $user が見つかりません。" >&2
    exit 1
fi
for c in xhost setfacl setpriv pipewire-pulse; do
    command -v "$c" >/dev/null 2>&1 || { echo "$c が必要です。" >&2; exit 1; }
done

display=${DISPLAY:-:0}

# 0700 で作られる。<user> にだけ x(通過) を ACL で与える。他ユーザは入れない。
work=$(mktemp -d /tmp/su-gui.XXXXXXXX)
setfacl -m "u:$user:x" "$work"
mkdir "$work/pulse"
sock="$work/pulse/native"

# 監視プロセス: 親(このスクリプト)が何で死んでも TERM を受けて後片付けする。
setpriv --pdeathsig TERM -- bash -c '
    user=$1 work=$2
    pp=
    cleanup() {
        xhost -si:localuser:"$user" >/dev/null 2>&1
        [ -n "$pp" ] && kill "$pp" 2>/dev/null && wait "$pp" 2>/dev/null
        rm -rf -- "$work"
        exit 0
    }
    trap cleanup TERM INT HUP
    PULSE_RUNTIME_PATH="$work/pulse" setpriv --pdeathsig TERM -- pipewire-pulse >/dev/null 2>&1 &
    pp=$!
    while :; do sleep 86400 & wait $!; done
' su-gui-guard "$user" "$work" &
guard=$!

finish() {
    kill "$guard" 2>/dev/null
    wait "$guard" 2>/dev/null
    echo "done."
}
trap finish EXIT
trap 'exit 130' INT TERM HUP

xhost +si:localuser:"$user" >/dev/null 2>&1

for _ in $(seq 50); do
    [ -S "$sock" ] && break
    sleep 0.1
done
if [ ! -S "$sock" ]; then
    echo "音声サーバを起動できませんでした（音なしで続行します）。" >&2
fi

cat >"$work/run.sh" <<'INNER'
#!/bin/bash
display=$1 sock=$2
shift 2
uid=$(id -u)
runtime_dir="/run/user/$uid"

if [ ! -S "$runtime_dir/bus" ]; then
    echo '警告: セッションD-Busバスが見つかりません。'
    echo "あらかじめ管理者に loginctl enable-linger $(id -un) を依頼してください。"
    exit 1
fi

export DISPLAY="$display"
export PULSE_SERVER="unix:$sock"
export XMODIFIERS=@im=fcitx
export GTK_IM_MODULE=xim
export QT_IM_MODULE=xim
export NO_AT_BRIDGE=1
export XDG_RUNTIME_DIR="$runtime_dir"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime_dir/bus"

if ! busctl --user status >/dev/null 2>&1; then
    echo '警告: D-Busバスに接続できません(ソケットだけ残っている状態です)。'
    echo '管理者に次のコマンドでユーザーサービスの再起動を依頼してください:'
    echo "    sudo systemctl restart user@$uid.service"
    exit 1
fi

dbus-update-activation-environment --systemd DISPLAY PULSE_SERVER XMODIFIERS GTK_IM_MODULE QT_IM_MODULE NO_AT_BRIDGE

# このユーザの残りプロセス(アプリ本体, gvfsd, portal, pipewire 等)を止める。
# systemd --user と D-Bus(dbus-broker / dbus-daemon) は残す。
# (以前は dbus-broker を殺してしまい、次回「ソケットだけ残っている」状態になっていた)
user_procs() {
    for pid in $(pgrep -u "$uid"); do
        [ "$pid" -eq $$ ] && continue
        case $(ps -o comm= -p "$pid" 2>/dev/null) in
            ''|systemd|'(sd-pam)'|dbus-daemon|dbus-broker*) ;;
            *) echo "$pid" ;;
        esac
    done
}
stopped=false
stop_all() {
    $stopped && return
    stopped=true
    trap '' INT TERM HUP
    # まずアプリ本体に終了を頼み、最大5秒待つ
    [ -n "${app:-}" ] && kill -TERM "$app" 2>/dev/null
    for _ in $(seq 50); do
        [ -n "${app:-}" ] && kill -0 "$app" 2>/dev/null || break
        sleep 0.1
    done
    # 残りを TERM、2秒後にまだいれば KILL
    pids=$(user_procs)
    [ -n "$pids" ] && kill -TERM $pids 2>/dev/null
    sleep 2
    pids=$(user_procs)
    [ -n "$pids" ] && kill -KILL $pids 2>/dev/null
}
# Ctrl+C・端末を閉じた・親スクリプトの死亡、のどれでも片付ける。
# Ctrl+C は su が受け取り、こちらには SIGTERM → 2秒後 SIGKILL が来る。
# KILL で片付けが途中で止まらないよう、片付けは別プロセスで走らせてすぐ抜ける。
trap 'stop_all </dev/null >/dev/null 2>&1 & disown; exit 130' INT TERM HUP

# アプリはバックグラウンドで動かし、シグナルをすぐ受け取れるようにする
"$@" >/dev/null 2>&1 &
app=$!

# 親スクリプトが kill -9 等で死ぬと監視プロセスが一時ディレクトリを消す。
# それ(=このファイルが消えたこと)を検知したら、こちらも終了する。
while kill -0 "$app" 2>/dev/null; do
    [ -e "$0" ] || break
    sleep 1
done

stop_all
INNER
setfacl -m "u:$user:r" "$work/run.sh"

su - "$user" -c "bash $(printf '%q' "$work/run.sh") $(printf '%q' "$display") $(printf '%q' "$sock") $(printf '%q ' "$@")"
