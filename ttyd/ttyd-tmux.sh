#!/bin/sh
name=$(printf '%s' "${1:-main}" | tr -cd 'A-Za-z0-9_-')

# systemdのユーザーサービスはXのログイン前に起動するため、DISPLAYを持っていない。
# xselやxdg-openが使えるよう、接続のたびに現在のデスクトップの値を取得する。
# (tmuxはアタッチ時にDISPLAYとXAUTHORITYをセッションへ取り込む)
if [ -z "$DISPLAY" ]; then
	user_env=$(systemctl --user show-environment 2>/dev/null)
	DISPLAY=$(printf '%s\n' "$user_env" | sed -n 's/^DISPLAY=//p')
	if [ -z "$XAUTHORITY" ]; then
		XAUTHORITY=$(printf '%s\n' "$user_env" | sed -n 's/^XAUTHORITY=//p')
	fi

	# systemdに登録されていなければ、動いているXのソケットから探す
	if [ -z "$DISPLAY" ]; then
		for sock in /tmp/.X11-unix/X*; do
			[ -S "$sock" ] || continue
			DISPLAY=":${sock##*/X}"
			break
		done
	fi

	if [ -n "$DISPLAY" ]; then export DISPLAY; else unset DISPLAY; fi
	if [ -n "$XAUTHORITY" ]; then export XAUTHORITY; else unset XAUTHORITY; fi
fi

exec tmux new -A -s "${name:-main}"
